import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets.dart';

final travellerHomeRoute =
    GoRoute(path: '/t/home', builder: (_, _) => const ComingSoon(icon: Icons.home_rounded));

final travellerExploreRoute =
    GoRoute(path: '/t/explore', builder: (_, _) => const ComingSoon(icon: Icons.explore_rounded));

final explorePages = <GoRoute>[];
