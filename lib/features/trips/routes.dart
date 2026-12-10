import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets.dart';

final travellerTripsRoute =
    GoRoute(path: '/t/trips', builder: (_, _) => const ComingSoon(icon: Icons.luggage_rounded));

final tripPages = <GoRoute>[];
