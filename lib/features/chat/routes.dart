import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'notifications_screen.dart';
import 'room_screen.dart';
import 'rooms_screen.dart';

final travellerChatRoute = GoRoute(path: '/t/chat', builder: (_, _) => const ChatRoomsScreen());

final guideChatRoute = GoRoute(path: '/g/chat', builder: (_, _) => const ChatRoomsScreen());

final chatPages = <GoRoute>[
  for (final area in const ['/t', '/g']) ...[
    GoRoute(path: '$area/chats/support', builder: (_, _) => const OpenChatScreen()),
    GoRoute(
      path: '$area/chats/booking/:bookingId',
      builder: (_, state) => OpenChatScreen(bookingId: state.pathParameters['bookingId']),
    ),
    GoRoute(
      path: '$area/chats/:roomId',
      builder: (_, state) {
        final id = state.pathParameters['roomId']!;
        return ChatRoomScreen(key: ValueKey(id), roomId: id);
      },
    ),
    GoRoute(path: '$area/notifications', builder: (_, _) => const NotificationsScreen()),
  ],
];
