import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets.dart';

final guideHomeRoute =
    GoRoute(path: '/g/home', builder: (_, _) => const ComingSoon(icon: Icons.home_rounded));

final guideSchedulesRoute =
    GoRoute(path: '/g/schedules', builder: (_, _) => const ComingSoon(icon: Icons.event_rounded));

final guidePages = <GoRoute>[];
