import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'config.dart';
import 'conversation.dart';
import 'data.dart';
import 'message_bubble.dart';
import 'models.dart';

/// `/t` or `/g`, from the signed-in role.
String areaOf(WidgetRef ref) =>
    ref.watch(sessionProvider.select((s) => s is SignedIn && s.user.role == UserRole.tourGuide)) ? '/g' : '/t';

/// The body of a page outside the shells.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: Breakpoints.maxContent), child: child),
        ),
      );
}

/// Opens the support room, or the room of a booking, then shows it.
class OpenChatScreen extends ConsumerWidget {
  const OpenChatScreen({super.key, this.bookingId});

  final String? bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(openRoomProvider(bookingId));
    if (value.value case final room?) return ChatRoomScreen(roomId: room.id, room: room);
    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: PageBody(
        child: AsyncView(
          value: value,
          onRetry: () => ref.invalidate(openRoomProvider(bookingId)),
          builder: (_) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({super.key, required this.roomId, this.room});

  final String roomId;

  /// Known when the room was just opened; otherwise it is found in the list,
  /// because the backend has no endpoint for a single room.
  final ChatRoom? room;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen> {
  final _input = TextEditingController();
  bool _locating = false;

  ConversationController get _controller => ref.read(conversationProvider(widget.roomId).notifier);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _sendText() {
    if (_input.text.trim().isEmpty || !ref.read(conversationProvider(widget.roomId)).loaded) return;
    _controller.sendText(_input.text);
    _input.clear();
  }

  Future<void> _attach(String choice) => _guard(() async {
        switch (choice) {
          case 'file':
            final file = await ref.read(chatPickFileProvider)();
            if (file != null && mounted) await _controller.sendAttachment(file);
          case 'location':
            await _sendLocation();
          case 'booking':
            final id = await showModalBottomSheet<String>(context: context, builder: (_) => const _BookingPicker());
            if (id != null && mounted) _controller.sendBooking(id);
        }
      });

  Future<void> _sendLocation() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kirim lokasimu?'),
        content: const Text('Posisimu saat ini dikirim satu kali ke chat ini.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Kirim lokasi')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _locating = true);
    try {
      final position = await ref.read(chatLocationProvider)();
      if (mounted) _controller.sendLocation(position.lat, position.lng);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(conversationProvider(widget.roomId));
    final me = ref.watch(myIdProvider);
    final base = areaOf(ref);
    final room = widget.room ?? ref.watch(roomsProvider).value?.items.where((r) => r.id == widget.roomId).firstOrNull;

    // Only a visible room counts as read; ModalRoute rebuilds this when covered.
    if ((ModalRoute.of(context)?.isCurrent ?? true) && chat.messages.any((m) => m.senderId != me && m.readAt == null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_controller.markRead());
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(room?.title ?? 'Chat'),
        actions: [
          if (room != null && room.bookingId.isNotEmpty)
            IconButton(
              tooltip: 'Lihat booking',
              onPressed: () => context.push('$base/bookings/${Uri.encodeComponent(room.bookingId)}'),
              icon: const Icon(Icons.confirmation_number_rounded),
            ),
        ],
      ),
      body: PageBody(
        child: Column(
          children: [
            Expanded(child: _history(chat, me, base, room)),
            if (chat.typing)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpace.m),
                child: Align(alignment: Alignment.centerLeft, child: Text('Sedang mengetik…')),
              ),
            if (chat.uploading || _locating) const LinearProgressIndicator(),
            _composer(chat),
          ],
        ),
      ),
    );
  }

  Widget _history(Conversation chat, String me, String base, ChatRoom? room) {
    if (!chat.loaded) {
      if (chat.error case final error?) {
        return EmptyState(
          icon: Icons.cloud_off_rounded,
          message: errorText(error),
          action: FilledButton.tonal(
            onPressed: () => ref.invalidate(conversationProvider(widget.roomId)),
            child: const Text('Coba lagi'),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    if (chat.messages.isEmpty && chat.pending.isEmpty) {
      return const EmptyState(icon: Icons.waving_hand_rounded, message: 'Belum ada pesan. Sapa duluan, yuk!');
    }
    final items = <Widget>[
      for (final p in chat.pending.reversed)
        PendingBubble(key: ValueKey(p.clientId), message: p, onRetry: () => unawaited(_controller.retry(p.clientId))),
      for (final m in chat.messages)
        MessageBubble(
          key: ValueKey(m.id),
          message: m,
          mine: m.senderId == me,
          sender: m.senderId != me && (room?.isSupport ?? false) ? 'Tim Trevora' : '',
          base: base,
        ),
      if (chat.hasOlder)
        Center(
          child: TextButton(
            onPressed: chat.loadingOlder ? null : () => _guard(_controller.loadOlder),
            child: const Text('Muat pesan lama'),
          ),
        ),
    ];
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(AppSpace.m),
      itemCount: items.length,
      itemBuilder: (_, i) => items[i],
    );
  }

  Widget _composer(Conversation chat) => Padding(
        padding: const EdgeInsets.all(AppSpace.s),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            PopupMenuButton<String>(
              tooltip: 'Lampirkan',
              icon: const Icon(Icons.attach_file_rounded),
              enabled: chat.loaded && !chat.uploading && !_locating,
              onSelected: _attach,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'file', child: Text('Gambar atau dokumen')),
                PopupMenuItem(value: 'location', child: Text('Lokasi saya')),
                PopupMenuItem(value: 'booking', child: Text('Detail booking')),
              ],
            ),
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.send,
                maxLength: ChatConfig.maxTextLength,
                decoration: const InputDecoration(hintText: 'Tulis pesan', counterText: ''),
                onChanged: (text) {
                  if (text.trim().isNotEmpty) _controller.typing();
                },
                onEditingComplete: () {}, // Enter keeps the focus.
                onSubmitted: (_) => _sendText(),
              ),
            ),
            const SizedBox(width: AppSpace.s),
            ValueListenableBuilder(
              valueListenable: _input,
              builder: (_, value, _) => IconButton.filled(
                tooltip: 'Kirim',
                onPressed: chat.loaded && value.text.trim().isNotEmpty ? _sendText : null,
                icon: const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
      );
}

class _BookingPicker extends ConsumerWidget {
  const _BookingPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(myBookingsProvider),
        onRetry: () => ref.invalidate(myBookingsProvider),
        builder: (bookings) => bookings.isEmpty
            ? const EmptyState(icon: Icons.confirmation_number_rounded, message: 'Belum ada booking.')
            : ListView(
                children: [
                  for (final b in bookings)
                    ListTile(
                      title: Text(b.title),
                      subtitle: Text([if (b.date case final date?) formatDate(date), b.statusLabel].join(' · ')),
                      onTap: () => Navigator.pop(context, b.id),
                    ),
                ],
              ),
      );
}
