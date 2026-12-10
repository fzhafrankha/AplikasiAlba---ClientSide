import 'package:go_router/go_router.dart';

import 'detail_screens.dart';
import 'explore_screen.dart';
import 'guide_screens.dart';
import 'home_screen.dart';

final travellerHomeRoute = GoRoute(path: '/t/home', builder: (_, _) => const TravellerHomeScreen());

final travellerExploreRoute = GoRoute(path: '/t/explore', builder: (_, _) => const ExploreScreen());

final explorePages = <GoRoute>[
  GoRoute(path: '/t/countries/:id', builder: (_, state) => CountryScreen(id: state.pathParameters['id']!)),
  GoRoute(path: '/t/destinations/:id', builder: (_, state) => DestinationScreen(id: state.pathParameters['id']!)),
  GoRoute(path: '/t/places/:id', builder: (_, state) => PlaceScreen(id: state.pathParameters['id']!)),
  GoRoute(
      path: '/t/guides',
      builder: (_, state) => GuideSearchScreen(destinationId: state.uri.queryParameters['destination_id'])),
  GoRoute(path: '/t/guides/:guideId', builder: (_, state) => GuideScreen(id: state.pathParameters['guideId']!)),
];
