import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../features/auth/auth.dart';
import 'api.dart';
import 'config.dart';

typedef RealtimeEvent = ({String event, Map<String, dynamic> payload});

abstract class Socket {
  Stream<String> get messages;
  void add(String data);
  Future<void> close();
  int? get closeCode;
}

class _ChannelSocket implements Socket {
  _ChannelSocket(this._channel);
  final WebSocketChannel _channel;

  static Future<Socket> connect(Uri uri) async {
    final channel = WebSocketChannel.connect(uri);
    await channel.ready;
    return _ChannelSocket(channel);
  }

  @override
  Stream<String> get messages => _channel.stream.where((m) => m is String).cast<String>();
  @override
  void add(String data) => _channel.sink.add(data);
  @override
  Future<void> close() async => _channel.sink.close();
  @override
  int? get closeCode => _channel.closeCode;
}

/// The one live socket of a signed-in session. Features listen to [events];
/// on every `connected` event they refetch, because events can be lost while away.
class RealtimeService {
  RealtimeService({
    required this.getTicket,
    required this.connect,
    required this.uriFor,
    required this.onRevoked,
  });

  final Future<String> Function() getTicket;
  final Future<Socket> Function(Uri) connect;
  final Uri Function(String ticket) uriFor;
  final void Function() onRevoked;

  static const _policyViolation = 1008;

  final _events = StreamController<RealtimeEvent>.broadcast();
  final _random = Random();
  Socket? _socket;
  Timer? _ping;
  Timer? _retry;
  int _attempt = 0;
  int _run = 0;
  bool _running = false;

  Stream<RealtimeEvent> get events => _events.stream;

  void start() {
    if (_running) return;
    _running = true;
    _attempt = 0;
    unawaited(_open(++_run));
  }

  void stop() {
    _running = false;
    _run++;
    _retry?.cancel();
    _ping?.cancel();
    unawaited(_socket?.close());
    _socket = null;
  }

  /// False when there is no live socket; the caller then uses the REST fallback.
  bool send(String event, Map<String, Object?> payload) {
    final socket = _socket;
    if (socket == null) return false;
    socket.add(jsonEncode({'event': event, 'payload': payload}));
    return true;
  }

  Future<void> _open(int run) async {
    try {
      final socket = await connect(uriFor(await getTicket()));
      if (run != _run) return unawaited(socket.close());
      _socket = socket;
      _ping = Timer.periodic(AppConfig.socketPing, (_) => send('ping', {}));
      socket.messages.listen(
        _receive,
        onError: (_) {},
        onDone: () => _closed(run, socket.closeCode),
      );
    } on Exception {
      _scheduleRetry(run);
    }
  }

  void _receive(String data) {
    try {
      final json = jsonDecode(data) as Map<String, dynamic>;
      final event = json['event'] as String;
      if (event == 'connected') _attempt = 0;
      final payload = json['payload'];
      _events.add((event: event, payload: payload is Map<String, dynamic> ? payload : const {}));
    } on Object {
      // A malformed frame is dropped; history is refetched on reconnect.
    }
  }

  void _closed(int run, int? code) {
    if (run != _run) return;
    _ping?.cancel();
    _socket = null;
    if (code == _policyViolation) {
      _running = false;
      onRevoked();
      return;
    }
    _scheduleRetry(run);
  }

  void _scheduleRetry(int run) {
    if (run != _run || !_running) return;
    final base = AppConfig.socketRetryMin * (1 << min(_attempt++, 10));
    final capped = base > AppConfig.socketRetryMax ? AppConfig.socketRetryMax : base;
    // Jitter keeps clients from reconnecting together after a redeploy.
    _retry = Timer(capped * (0.5 + _random.nextDouble() / 2), () => unawaited(_open(run)));
  }
}

final realtimeProvider = Provider<RealtimeService>((ref) {
  final service = RealtimeService(
    getTicket: () async {
      final data = await ref.read(apiClientProvider).post('/ws/ticket') as Map<String, dynamic>;
      return data['ticket'] as String;
    },
    connect: _ChannelSocket.connect,
    uriFor: appConfig.wsUri,
    onRevoked: () async {
      await ref.read(tokenManagerProvider).clear();
      ref.read(sessionProvider.notifier).sessionLost(const ApiException('TOKEN_REVOKED'));
    },
  );
  ref.onDispose(service.stop);
  return service;
});

/// Every socket event of the signed-in session.
final realtimeEventsProvider = StreamProvider<RealtimeEvent>((ref) => ref.watch(realtimeProvider).events);
