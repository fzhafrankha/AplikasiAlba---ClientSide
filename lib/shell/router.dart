import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../features/auth/auth.dart';
import '../features/account/routes.dart';
import '../features/auth/auth_screens.dart';
import '../features/booking/routes.dart';
import '../features/chat/routes.dart';
import '../features/documents/routes.dart';
import '../features/explore/routes.dart';
import '../features/guide/routes.dart';
import '../features/trips/routes.dart';
import 'splash_screen.dart';

typedef ShellTab = ({String label, IconData icon, GoRoute route});

/// Each feature owns its routes; this file only places them.
final List<ShellTab> _travellerTabs = [
  (label: 'Beranda', icon: Icons.home_rounded, route: travellerHomeRoute),
  (label: 'Jelajah', icon: Icons.explore_rounded, route: travellerExploreRoute),
  (label: 'Trip', icon: Icons.luggage_rounded, route: travellerTripsRoute),
  (label: 'Chat', icon: Icons.chat_bubble_rounded, route: travellerChatRoute),
  (label: 'Profil', icon: Icons.person_rounded, route: travellerProfileRoute),
];

final List<ShellTab> _guideTabs = [
  (label: 'Beranda', icon: Icons.home_rounded, route: guideHomeRoute),
  (label: 'Jadwal', icon: Icons.event_rounded, route: guideSchedulesRoute),
  (label: 'Booking', icon: Icons.confirmation_number_rounded, route: guideBookingsRoute),
  (label: 'Chat', icon: Icons.chat_bubble_rounded, route: guideChatRoute),
  (label: 'Profil', icon: Icons.person_rounded, route: guideProfileRoute),
];

/// The one place that decides who may see what.
String? redirectFor(SessionState session, Uri location) {
  final path = location.path;
  switch (session) {
    case SessionLoading() || SessionError():
      return path == '/splash' ? null : Uri(path: '/splash', queryParameters: {'from': location.toString()}).toString();
    case SignedOut():
      return const {'/login', '/register', '/forgot-password'}.contains(path) ? null : '/login';
    case SignedIn(:final user):
      final area = user.role == UserRole.tourGuide ? '/g/' : '/t/';
      final home = '${area}home';
      final from = location.queryParameters['from'];
      final back = from != null && from.startsWith(area) ? from : home;
      if (path == '/verify-email') return user.emailVerified ? back : null;
      if (path.startsWith(area)) return null;
      if (path == '/register' && !user.emailVerified) return '/verify-email';
      if (path != '/splash') return home;
      if (from != null && Uri.parse(from).path == '/verify-email' && !user.emailVerified) return from;
      return back;
  }
}

StatefulShellRoute _shell(List<ShellTab> tabs) => StatefulShellRoute.indexedStack(
      builder: (_, _, navigation) => RoleShell(navigation: navigation, tabs: tabs),
      branches: [
        for (final tab in tabs) StatefulShellBranch(routes: [tab.route]),
      ],
    );

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);
  final router = GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (_, state) => redirectFor(ref.read(sessionProvider), state.uri),
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
      GoRoute(path: '/forgot-password', builder: (_, _) => const ForgotPasswordScreen()),
      GoRoute(path: '/verify-email', builder: (_, _) => const VerifyEmailScreen()),
      _shell(_travellerTabs),
      _shell(_guideTabs),
      // Full-screen pages, outside the shells.
      ...guidePages,
      ...explorePages,
      ...bookingPages,
      ...chatPages,
      ...tripPages,
      ...accountPages,
      ...documentPages,
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class RoleShell extends StatelessWidget {
  const RoleShell({super.key, required this.navigation, required this.tabs});

  final StatefulNavigationShell navigation;
  final List<ShellTab> tabs;

  void _go(int i) => navigation.goBranch(i, initialLocation: i == navigation.currentIndex);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.wide;
    final body = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Breakpoints.maxContent),
          child: navigation,
        ),
      ),
    );
    if (!wide) {
      return Scaffold(
        body: body,
        bottomNavigationBar: NavigationBar(
          selectedIndex: navigation.currentIndex,
          onDestinationSelected: _go,
          destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label)],
        ),
      );
    }
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: navigation.currentIndex,
            onDestinationSelected: _go,
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final t in tabs) NavigationRailDestination(icon: Icon(t.icon), label: Text(t.label)),
            ],
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
