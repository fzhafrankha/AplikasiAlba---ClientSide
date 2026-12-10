import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;

import '../../core/format.dart';
import '../../core/realtime.dart';
import '../../core/upload.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'config.dart';
import 'data.dart';
import 'models.dart';

/// A message the server has not confirmed yet.
class OutgoingMessage {
  OutgoingMessage({required this.type, this.content = '', this.metadata = const {}, String? clientId, this.error})
      : clientId = clientId ?? newIdempotencyKey();

  final String clientId;
  final String type;

  /// Text, or the file key of an attachment.
  final String content;
  final Map<String, Object?> metadata;

  /// Null while sending.
  final String? error;

  bool get failed => error != null;

  Map<String, Object?> get body => {'type': type, 'content': content, 'metadata': metadata};

  OutgoingMessage withError(String? error) =>
      OutgoingMessage(type: type, content: content, metadata: metadata, clientId: clientId, error: error);

  bool matches(ChatMessage m) =>
      m.type == type &&
      switch (type) {
        'text' => m.content == content,
        'image' || 'document' => m.fileUrl.contains(content) || m.fileUrl.contains(Uri.encodeComponent(content)),
        'location' => m.metadata['lat'] == metadata['lat'] && m.metadata['lng'] == metadata['lng'],
        _ => m.metadata['booking_id'] == metadata['booking_id'],
      };
}

class Conversation {
  const Conversation({
    this.messages = const [],
    this.pending = const [],
    this.loaded = false,
    this.error,
    this.hasOlder = false,
    this.loadingOlder = false,
    this.typing = false,
    this.uploading = false,
  });

  /// Stored messages, newest first.
  final List<ChatMessage> messages;

  /// Unconfirmed messages, oldest first.
  final List<OutgoingMessage> pending;
  final bool loaded;

  /// Why the first load failed.
  final Object? error;
  final bool hasOlder;
  final bool loadingOlder;
  final bool typing;
  final bool uploading;

  Conversation copyWith({
    List<ChatMessage>? messages,
    List<OutgoingMessage>? pending,
    bool? loaded,
    Object? Function()? error,
    bool? hasOlder,
    bool? loadingOlder,
    bool? typing,
    bool? uploading,
  }) =>
      Conversation(
        messages: messages ?? this.messages,
        pending: pending ?? this.pending,
        loaded: loaded ?? this.loaded,
        error: error == null ? this.error : error(),
        hasOlder: hasOlder ?? this.hasOlder,
        loadingOlder: loadingOlder ?? this.loadingOlder,
        typing: typing ?? this.typing,
        uploading: uploading ?? this.uploading,
      );
}

final conversationProvider =
    NotifierProvider.autoDispose.family<ConversationController, Conversation, String>(ConversationController.new);

/// One open room: history, live events and the outbox.
///
/// The server keeps no `client_message_id`, so nothing is ever resent on its own:
/// a message whose fate is unknown is looked up in the history first.
class ConversationController extends Notifier<Conversation> {
  ConversationController(this.roomId);

  final String roomId;
  String _me = '';
  final _ackTimers = <String, Timer>{};
  /// One per pending message, so leaving the room cannot drop it unnoticed.
  final _links = <String, KeepAliveLink>{};
  Timer? _typingTimer;
  DateTime? _typingSentAt;

  String get _path => '/chat-rooms/${Uri.encodeComponent(roomId)}/messages';
  RealtimeService get _realtime => ref.read(realtimeProvider);

  @override
  Conversation build() {
    _me = ref.watch(myIdProvider);
    onRealtime(ref, _onEvent);
    pollWhileOffline(ref, () => unawaited(sync()));
    ref.onDispose(() {
      for (final timer in _ackTimers.values) {
        timer.cancel();
      }
      _links.clear();
      _typingTimer?.cancel();
    });
    unawaited(Future.microtask(sync));
    return const Conversation();
  }

  Future<List<ChatMessage>> _fetch({String? before, int limit = ChatConfig.historyPageSize}) async {
    final data = await ref.read(apiClientProvider).get(_path, query: {'before': ?before, 'limit': limit});
    return [for (final json in data as List? ?? const []) ChatMessage.fromJson(json as Map<String, dynamic>)];
  }

  /// Fetches the newest page and merges it. False when the server was not reached.
  Future<bool> sync() async {
    if (!ref.mounted) return false;
    final known = {for (final m in state.messages) m.id};
    final List<ChatMessage> page;
    try {
      page = await _fetch();
    } on Exception catch (e) {
      if (ref.mounted && !state.loaded) state = state.copyWith(error: () => e);
      return false;
    }
    if (!ref.mounted) return false;
    final full = page.length == ChatConfig.historyPageSize;
    // A full page sharing nothing with the list: more was missed than one page
    // holds. Drop the stale part so the cursor walks back over the whole gap.
    final gap = full && known.isNotEmpty && !page.any((m) => known.contains(m.id));
    final first = !state.loaded;
    state = state.copyWith(
      messages: gap ? [for (final m in state.messages) if (!known.contains(m.id)) m] : null,
      loaded: true,
      error: () => null,
      hasOlder: first || gap ? full : null,
    );
    _merge(page);
    return true;
  }

  /// Upserts by server id. With [settle], a new message of mine also clears the
  /// pending message it came from.
  void _merge(List<ChatMessage> incoming, {bool settle = true}) {
    final byId = {for (final m in state.messages) m.id: m};
    final pending = [...state.pending];
    for (final m in [...incoming]..sort((a, b) => ChatMessage.newestFirst(b, a))) {
      final old = byId[m.id];
      if (settle && old == null && m.senderId == _me) {
        final i = pending.indexWhere((p) => p.matches(m));
        if (i >= 0) _release(pending.removeAt(i).clientId);
      }
      // A slow response must not undo a read receipt on my message.
      final readAt = old?.readAt;
      byId[m.id] = readAt != null && m.readAt == null && m.senderId == _me ? m.read(readAt) : m;
    }
    state = state.copyWith(messages: byId.values.toList()..sort(ChatMessage.newestFirst), pending: pending);
  }

  void _onEvent(RealtimeEvent e) {
    final payload = e.payload;
    switch (e.event) {
      case 'connected':
        unawaited(sync());
      case 'message:new' when payload['chat_room_id'] == roomId:
        final message = ChatMessage.fromJson(payload);
        _merge([message]);
        if (message.senderId != _me) _setTyping(false);
      case 'message:ack':
        final stored = payload['message'];
        if (stored is! Map<String, dynamic> || stored['chat_room_id'] != roomId) return;
        _remove('${payload['client_message_id']}');
        _merge([ChatMessage.fromJson(stored)], settle: false);
      case 'error':
        _fail('${payload['ref']}', '${payload['message'] ?? 'Pesan ditolak server.'}');
      case 'typing' when payload['chat_room_id'] == roomId && payload['user_id'] != _me:
        _setTyping(true);
      case 'message:read' when payload['chat_room_id'] == roomId && payload['reader_id'] != _me:
        final at = DateTime.tryParse('${payload['read_at']}') ?? DateTime.now().toUtc();
        state = state.copyWith(messages: [
          for (final m in state.messages)
            m.senderId == _me && m.readAt == null && !m.createdAt.isAfter(at) ? m.read(at) : m,
        ]);
    }
  }

  void _setTyping(bool typing) {
    _typingTimer?.cancel();
    if (typing) _typingTimer = Timer(ChatConfig.typingTimeout, () => _setTyping(false));
    state = state.copyWith(typing: typing);
  }

  /// Tells the other side I am typing, at most once per throttle window.
  void typing() {
    final now = DateTime.now();
    final last = _typingSentAt;
    if (last != null && now.difference(last) < ChatConfig.typingThrottle) return;
    _typingSentAt = now;
    _realtime.send('typing', {'chat_room_id': roomId});
  }

  Future<void> markRead() async {
    bool unread(ChatMessage m) => m.senderId != _me && m.readAt == null;
    if (!ref.mounted || !state.messages.any(unread)) return;
    final now = DateTime.now().toUtc();
    state = state.copyWith(messages: [for (final m in state.messages) unread(m) ? m.read(now) : m]);
    if (!_realtime.send('message:read', {'chat_room_id': roomId})) {
      try {
        await ref.read(apiClientProvider).post('$_path/read');
      } on Exception {
        // The next sync still shows them unread, which marks them again.
      }
    }
    if (ref.mounted) ref.invalidate(roomsProvider);
  }

  Future<void> loadOlder() async {
    if (state.loadingOlder || !state.hasOlder || state.messages.isEmpty) return;
    final cursor = state.messages.last.id;
    state = state.copyWith(loadingOlder: true);
    try {
      final page = await _fetch(before: cursor);
      // A resync may have replaced the list; this page would no longer join up.
      if (!ref.mounted || state.messages.last.id != cursor) return;
      _merge(page, settle: false);
      state = state.copyWith(hasOlder: page.length == ChatConfig.historyPageSize);
    } finally {
      if (ref.mounted) state = state.copyWith(loadingOlder: false);
    }
  }

  void sendText(String text) {
    final content = text.trim();
    if (content.isNotEmpty) _send(OutgoingMessage(type: 'text', content: content));
  }

  void sendLocation(double lat, double lng) =>
      _send(OutgoingMessage(type: 'location', metadata: {'lat': lat, 'lng': lng}));

  void sendBooking(String bookingId) =>
      _send(OutgoingMessage(type: 'booking_reference', metadata: {'booking_id': bookingId}));

  Future<void> sendAttachment(PickedFile file) async {
    final link = ref.keepAlive(); // Leaving the screen must not drop the upload.
    state = state.copyWith(uploading: true);
    try {
      final key = await ref.read(uploaderProvider).upload(UploadPurpose.chatAttachment, file);
      if (ref.mounted) _send(OutgoingMessage(type: file.isImage ? 'image' : 'document', content: key));
    } finally {
      if (ref.mounted) state = state.copyWith(uploading: false);
      link.close();
    }
  }

  void _send(OutgoingMessage message) {
    _links[message.clientId] = ref.keepAlive();
    state = state.copyWith(pending: [...state.pending, message]);
    unawaited(_dispatch(message));
  }

  Future<void> _dispatch(OutgoingMessage message, {bool socket = true}) async {
    final id = message.clientId;
    if (socket && _realtime.send('message:send', {'chat_room_id': roomId, ...message.body, 'client_message_id': id})) {
      _ackTimers[id]?.cancel();
      _ackTimers[id] = Timer(ChatConfig.ackTimeout, () => unawaited(_giveUp(id)));
      return;
    }
    try {
      final stored = await ref.read(apiClientProvider).post(_path, body: message.body);
      if (!ref.mounted) return;
      _remove(id);
      _merge([ChatMessage.fromJson(stored as Map<String, dynamic>)], settle: false);
      ref.invalidate(roomsProvider);
    } on Exception catch (e) {
      if (ref.mounted) _fail(id, errorText(e));
    }
  }

  /// No ack in time: only the history can tell whether it was stored.
  Future<void> _giveUp(String clientId) async {
    await sync();
    if (ref.mounted) _fail(clientId, 'Belum ada balasan dari server.');
  }

  Future<void> retry(String clientId) async {
    _replace(clientId, (m) => m.withError(null));
    final reached = await sync();
    if (!ref.mounted) return;
    final message = state.pending.where((m) => m.clientId == clientId).firstOrNull;
    if (message == null) return; // The first attempt had been stored.
    if (!reached) return _fail(clientId, 'Nggak bisa terhubung. Coba lagi.');
    // Over REST: a half-open socket still accepts frames that go nowhere.
    await _dispatch(message, socket: false);
  }

  void _fail(String clientId, String error) {
    _ackTimers.remove(clientId)?.cancel();
    _replace(clientId, (m) => m.withError(error));
  }

  void _release(String clientId) {
    _ackTimers.remove(clientId)?.cancel();
    _links.remove(clientId)?.close();
  }

  void _remove(String clientId) {
    _release(clientId);
    state = state.copyWith(pending: [for (final m in state.pending) if (m.clientId != clientId) m]);
  }

  void _replace(String clientId, OutgoingMessage Function(OutgoingMessage) change) => state = state
      .copyWith(pending: [for (final m in state.pending) m.clientId == clientId ? change(m) : m]);

  /// A URL that still works: the signed one is refetched when it is old.
  Future<String> freshFileUrl(ChatMessage message, {bool force = false}) async {
    if (!force && DateTime.now().difference(message.fetchedAt) < ChatConfig.fileUrlLifetime) return message.fileUrl;
    final i = state.messages.indexWhere((m) => m.id == message.id);
    if (i < 0) return message.fileUrl;
    // The page of one before the next newer message is exactly this message.
    final page = await _fetch(before: i == 0 ? null : state.messages[i - 1].id, limit: 1);
    // A message not in the list yet can sit between them: never open another one.
    if (!ref.mounted || page.firstOrNull?.id != message.id) return message.fileUrl;
    _merge(page, settle: false);
    return page.first.fileUrl;
  }
}
