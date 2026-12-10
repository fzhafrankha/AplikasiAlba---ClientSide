import 'package:go_router/go_router.dart';

import 'ai_chat_screen.dart';
import 'recommendations_screen.dart';
import 'trip_detail_screen.dart';
import 'trip_form_screen.dart';
import 'trips_screen.dart';

final travellerTripsRoute = GoRoute(path: '/t/trips', builder: (_, _) => const TripsScreen());

final tripPages = <GoRoute>[
  GoRoute(path: '/t/trips/new', builder: (_, _) => const TripFormScreen()),
  GoRoute(path: '/t/trips/:id', builder: (_, state) => TripDetailScreen(id: state.pathParameters['id']!)),
  GoRoute(path: '/t/trips/:id/edit', builder: (_, state) => TripFormScreen(tripId: state.pathParameters['id']!)),
  GoRoute(
    path: '/t/trips/:id/recommendations',
    builder: (_, state) => RecommendationsScreen(tripId: state.pathParameters['id']!),
  ),
  GoRoute(path: '/t/ai', builder: (_, state) => AiChatScreen(tripId: state.uri.queryParameters['trip'])),
];
