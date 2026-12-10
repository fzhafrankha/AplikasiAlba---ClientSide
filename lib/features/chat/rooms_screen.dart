import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'models.dart';
import 'room_screen.dart';

/// The chat tab. The shell provides the Scaffold and the width limit.
class ChatRoomsScreen extends ConsumerWidget {
  const ChatRoomsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = areaOf(ref);
    final rooms = ref.watch(roomsProvider);
    final unread = ref.watch(unreadNotificationsProvider).value ?? 0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: Row(
            children: [
              Expanded(child: Text('Chat', style: Theme.of(context).textTheme.headlineSmall)),
              IconButton(
                tooltip: 'Chat bantuan Trevora',
                onPressed: () => context.push('$base/chats/support'),
                icon: const Icon(Icons.support_agent_rounded),
              ),
              IconButton(
                tooltip: unread == 0 ? 'Notifikasi' : 'Notifikasi, $unread belum dibaca',
                onPressed: () => context.push('$base/notifications'),
                icon: Badge.count(
                  count: unread,
                  isLabelVisible: unread > 0,
                  child: const Icon(Icons.notifications_rounded),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AsyncView(
            // A failed background refresh keeps the list on screen.
            value: rooms.hasValue ? AsyncData(rooms.requireValue) : rooms,
            onRetry: () => ref.invalidate(roomsProvider),
            builder: (list) => list.items.isEmpty
                ? EmptyState(
                    icon: Icons.chat_bubble_rounded,
                    message: 'Belum ada chat. Mulai dari halaman booking, atau tanya tim Trevora.',
                    action: FilledButton(
                      onPressed: () => context.push('$base/chats/support'),
                      child: const Text('Chat bantuan'),
                    ),
                  )
                : ListView(
                    children: [
                      for (final room in list.items) _RoomTile(room: room, base: base),
                      if (list.hasMore)
                        TextButton(
                          onPressed: rooms.isLoading ? null : () => ref.read(roomPagesProvider.notifier).next(),
                          child: const Text('Muat lagi'),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _RoomTile extends StatelessWidget {
  const _RoomTile({required this.room, required this.base});

  final ChatRoom room;
  final String base;

  @override
  Widget build(BuildContext context) {
    final last = room.lastMessage;
    return ListTile(
      leading: CircleAvatar(
        foregroundImage: room.photoUrl.isEmpty ? null : NetworkImage(room.photoUrl),
        onForegroundImageError: room.photoUrl.isEmpty ? null : (_, _) {},
        child: Icon(room.isSupport ? Icons.support_agent_rounded : Icons.person_rounded),
      ),
      title: Text(room.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(last?.preview ?? 'Belum ada pesan', maxLines: 1, overflow: TextOverflow.ellipsis),
          if (last != null)
            Text(formatDateTime(last.createdAt.toLocal()), style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
      trailing: room.unreadCount > 0
          ? Semantics(label: 'belum dibaca', child: Badge.count(count: room.unreadCount))
          : null,
      onTap: () => context.push('$base/chats/${Uri.encodeComponent(room.id)}'),
    );
  }
}
