import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'common.dart';
import 'data.dart';

/// Chat with the AI assistant, with the history in the side drawer.
class AiChatScreen extends ConsumerStatefulWidget {
  const AiChatScreen({super.key, this.tripId});

  /// Sent with the first message of a new conversation, so the AI knows the trip.
  final String? tripId;

  @override
  ConsumerState<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends ConsumerState<AiChatScreen> {
  final _text = TextEditingController();

  /// A conversation opened from the history; its messages come from the server.
  String? _historyId;
  String? _conversationId;

  /// Messages exchanged on this screen, after any loaded history.
  final _new = <ChatMessage>[];
  bool _sending = false;
  String? _error;
  String? _disclaimer;

  /// Changes whenever the screen switches conversation, so a late reply is dropped.
  int _turn = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _open(String? id) {
    if (id != null) ref.invalidate(messagesProvider(id));
    setState(() {
      _turn++;
      _sending = false;
      _historyId = id;
      _conversationId = id;
      _new.clear();
      _error = null;
      _disclaimer = null;
    });
  }

  Future<void> _send() async {
    final message = _text.text.trim();
    if (message.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _new.add((mine: true, text: message));
      _text.clear();
    });
    final turn = _turn;
    try {
      final data = await ref.read(apiClientProvider).post('/ai/chat', receiveTimeout: AppConfig.aiTimeout, body: {
        'message': message,
        'conversation_id': ?_conversationId,
        if (_conversationId == null) 'trip_id': ?widget.tripId,
      }) as Map<String, dynamic>;
      if (!mounted || turn != _turn) return;
      _conversationId = data['conversation_id'] as String?;
      _disclaimer = data['disclaimer'] as String?;
      _new.add((mine: false, text: '${data['reply'] ?? ''}'));
    } catch (e) {
      if (!mounted || turn != _turn) return;
      _new.removeLast();
      _text.text = message;
      _error = tripError(e);
    }
    // The server stores a new conversation even when the AI call fails.
    ref.invalidate(conversationsProvider);
    setState(() => _sending = false);
  }

  Future<void> _delete(Conversation conversation) async {
    if (!await confirm(context, title: 'Hapus percakapan?', body: conversation.title, yes: 'Ya, hapus')) return;
    if (!mounted) return;
    try {
      await ref.read(apiClientProvider).delete('/ai/conversations/${conversation.id}');
      if (!mounted) return;
      if (conversation.id == _conversationId) _open(null);
    } catch (e) {
      if (mounted) showMessage(context, tripError(e));
    }
    if (mounted) ref.invalidate(conversationsProvider);
  }

  Widget _bubble(ChatMessage message) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: message.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
        margin: const EdgeInsets.only(bottom: AppSpace.s),
        padding: const EdgeInsets.all(AppSpace.m),
        decoration: BoxDecoration(
          color: message.mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppRadius.field),
        ),
        child: SelectableText(message.text),
      ),
    );
  }

  Widget _messages(List<ChatMessage> messages) => messages.isEmpty
      ? const EmptyState(icon: Icons.auto_awesome_rounded, message: 'Tanya apa saja soal perjalananmu.')
      // Reversed, so the newest message stays in view without a scroll controller.
      : ListView(
          reverse: true,
          padding: const EdgeInsets.all(AppSpace.m),
          children: [
            if (_sending) const Text('AI lagi mengetik…'),
            for (final m in messages.reversed) _bubble(m),
          ],
        );

  @override
  Widget build(BuildContext context) {
    // A different account on this tab must not see this conversation.
    ref.listen(sessionProvider.select((s) => s is SignedIn ? s.user.id : null), (_, _) {
      _text.clear();
      _open(null);
    });
    final id = _historyId;
    final history = id == null ? null : ref.watch(messagesProvider(id));
    final ready = history == null || history.hasValue;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tanya AI'),
        actions: [
          IconButton(
            tooltip: 'Chat baru',
            onPressed: _sending ? null : () => _open(null),
            icon: const Icon(Icons.add_comment_rounded),
          ),
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Riwayat chat',
              onPressed: _sending ? null : () => Scaffold.of(context).openEndDrawer(),
              icon: const Icon(Icons.history_rounded),
            ),
          ),
        ],
      ),
      endDrawerEnableOpenDragGesture: false,
      endDrawer: Drawer(child: SafeArea(child: _History(onOpen: _open, onDelete: _delete))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Breakpoints.maxContent),
          child: Column(
            children: [
              Expanded(
                child: history == null
                    ? _messages(_new)
                    : AsyncView(
                        value: history,
                        onRetry: () => ref.invalidate(messagesProvider(id!)),
                        builder: (old) => _messages([...old, ..._new]),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error case final error?)
                      Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    const SizedBox(height: AppSpace.s),
                    Disclaimer(_disclaimer ?? aiDisclaimer),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpace.m),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        inputFormatters: [LengthLimitingTextInputFormatter(maxChatLength)],
                        decoration: const InputDecoration(hintText: 'Tulis pertanyaan…'),
                        onSubmitted: (_) {
                          if (ready) _send();
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpace.s),
                    IconButton.filled(
                      tooltip: 'Kirim',
                      onPressed: _sending || !ready ? null : _send,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.onOpen, required this.onDelete});

  final void Function(String id) onOpen;
  final void Function(Conversation conversation) onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Text('Riwayat chat', style: Theme.of(context).textTheme.titleMedium),
          ),
          Expanded(
            child: AsyncView(
              value: ref.watch(conversationsProvider),
              onRetry: () => ref.invalidate(conversationsProvider),
              builder: (list) => list.isEmpty
                  ? const EmptyState(icon: Icons.history_rounded, message: 'Belum ada percakapan.')
                  : ListView(
                      children: [
                        for (final c in list)
                          ListTile(
                            title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                            onTap: () {
                              Scaffold.of(context).closeEndDrawer();
                              onOpen(c.id);
                            },
                            trailing: IconButton(
                              tooltip: 'Hapus percakapan',
                              onPressed: () => onDelete(c),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      );
}
