import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'models.dart';
import 'room_screen.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// Ids being marked read, so a second tap does not open the page twice.
  final _busy = <String>{};
  bool _readingAll = false;

  void _refresh() {
    ref.invalidate(notificationsProvider);
    ref.invalidate(unreadNotificationsProvider);
  }

  /// True when the server accepted it.
  Future<bool> _post(String path) async {
    try {
      await ref.read(apiClientProvider).post(path);
      return true;
    } on Exception catch (e) {
      if (mounted) showError(context, e);
      return false;
    }
  }

  Future<void> _open(AppNotification n) async {
    if (_busy.contains(n.id)) return;
    final session = ref.read(sessionProvider);
    if (session is! SignedIn) return;
    final target = notificationTarget(session.user.role, n);
    setState(() => _busy.add(n.id));
    // A failed mark-as-read does not keep the user from the page.
    final marked = !n.isRead && await _post('/notifications/${Uri.encodeComponent(n.id)}/read');
    if (!mounted) return;
    setState(() => _busy.remove(n.id));
    if (marked) _refresh();
    if (target != null) await context.push(target);
  }

  Future<void> _readAll() async {
    setState(() => _readingAll = true);
    final done = await _post('/notifications/read-all');
    if (!mounted) return;
    setState(() => _readingAll = false);
    if (done) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(notificationsProvider);
    final unread = ref.watch(unreadNotificationsProvider).value ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifikasi'),
        actions: [
          TextButton(
            onPressed: unread == 0 || _readingAll ? null : _readAll,
            child: const Text('Tandai semua dibaca'),
          ),
        ],
      ),
      body: PageBody(
        child: AsyncView(
          // A failed background refresh keeps the list on screen.
          value: value.hasValue ? AsyncData(value.requireValue) : value,
          onRetry: _refresh,
          builder: (list) => list.items.isEmpty
              ? const EmptyState(icon: Icons.notifications_none_rounded, message: 'Belum ada notifikasi.')
              : ListView(
                  padding: const EdgeInsets.all(AppSpace.s),
                  children: [
                    for (final n in list.items) _tile(context, n),
                    if (list.hasMore)
                      TextButton(
                        onPressed: value.isLoading ? null : () => ref.read(notificationPagesProvider.notifier).next(),
                        child: const Text('Muat lagi'),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, AppNotification n) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        leading: Icon(
          switch (n.type) {
            'chat_message' => Icons.chat_bubble_rounded,
            'payment_success' || 'payment_failure' || 'refund_update' => Icons.payments_rounded,
            'document_reminder' || 'visa_reminder' => Icons.description_rounded,
            'announcement' => Icons.campaign_rounded,
            _ => Icons.notifications_rounded,
          },
        ),
        title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
        subtitle: Text('${n.body}\n${formatDateTime(n.createdAt.toLocal())}'),
        trailing: n.isRead
            ? null
            : Icon(Icons.circle, size: AppSpace.m, color: theme.colorScheme.tertiary, semanticLabel: 'Belum dibaca'),
        enabled: !_busy.contains(n.id),
        onTap: () => _open(n),
      ),
    );
  }
}
