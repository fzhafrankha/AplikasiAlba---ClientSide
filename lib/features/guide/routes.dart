import 'package:go_router/go_router.dart';

import 'earnings_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'schedule_detail_screen.dart';
import 'schedule_form_screen.dart';
import 'schedules_screen.dart';

final guideHomeRoute = GoRoute(path: '/g/home', builder: (_, _) => const GuideHomeScreen());

final guideSchedulesRoute = GoRoute(path: '/g/schedules', builder: (_, _) => const GuideSchedulesScreen());

final guidePages = <GoRoute>[
  GoRoute(path: '/g/schedules/new', builder: (_, _) => const ScheduleFormScreen()),
  GoRoute(path: '/g/schedules/:id', builder: (_, state) => ScheduleDetailScreen(id: state.pathParameters['id']!)),
  GoRoute(path: '/g/schedules/:id/edit', builder: (_, state) => ScheduleFormScreen(id: state.pathParameters['id']!)),
  GoRoute(path: '/g/guide-profile', builder: (_, _) => const GuideProfileScreen()),
  GoRoute(path: '/g/earnings', builder: (_, _) => const GuideEarningsScreen()),
];
