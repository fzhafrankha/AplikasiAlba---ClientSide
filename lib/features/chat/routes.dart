import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets.dart';

final travellerChatRoute =
    GoRoute(path: '/t/chat', builder: (_, _) => const ComingSoon(icon: Icons.chat_bubble_rounded));

final guideChatRoute =
    GoRoute(path: '/g/chat', builder: (_, _) => const ComingSoon(icon: Icons.chat_bubble_rounded));

final chatPages = <GoRoute>[];
