import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets.dart';

final guideBookingsRoute = GoRoute(
    path: '/g/bookings', builder: (_, _) => const ComingSoon(icon: Icons.confirmation_number_rounded));

final bookingPages = <GoRoute>[];
