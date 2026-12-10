import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../features/auth/auth.dart';
import '../features/auth/auth_screens.dart';
import 'splash_screen.dart';

typedef _Tab = ({String path, String label, IconData icon});

const List<_Tab> _travellerTabs = [
  (path: '/t/home', label: 'Beranda', icon: Icons.home_rounded),
  (path: '/t/explore', label: 'Jelajah', icon: Icons.explore_rounded),
  (path: '/t/trips', label: 'Trip', icon: Icons.luggage_rounded),
  (path: '/t/chat', label: 'Chat', icon: Icons.chat_bubble_rounded),
  (path: '/t/profile', label: 'Profil', icon: Icons.person_rounded),
];

const List<_Tab> _guideTabs = [
  (path: '/g/home', label: 'Beranda', icon: Icons.home_rounded),
  (path: '/g/schedules', label: 'Jadwal', icon: Icons.event_rounded),
  (path: '/g/bookings', label: 'Booking', icon: Icons.confirmation_number_rounded),
  (path: '/g/chat', label: 'Chat', icon: Icons.chat_bubble_rounded),
  (path: '/g/profile', label: 'Profil', icon: Icons.person_rounded),
];

/// The one place that decides who may see what.
String? redirectFor(SessionState session, Uri location) {
  final path = location.path;
  switch (session) {
    case SessionLoading() || SessionError():
      return path == '/splash' ? null : Uri(path: '/splash', queryParameters: {'from': path}).toString();
    case SignedOut():
      return const {'/login', '/register', '/forgot-password'}.contains(path) ? null : '/login';
    case SignedIn(:final user):
      final area = user.role == UserRole.tourGuide ? '/g/' : '/t/';
      final home = '${area}home';
      if (path == '/verify-email') return user.emailVerified ? home : null;
      if (path.startsWith(area)) return null;
      if (path == '/register' && !user.emailVerified) return '/verify-email';
      final from = location.queryParameters['from'];
      return path == '/splash' && from != null && from.startsWith(area) ? from : home;
  }
}

StatefulShellRoute _shell(List<_Tab> tabs) => StatefulShellRoute.indexedStack(
      builder: (_, _, navigation) => RoleShell(navigation: navigation, tabs: tabs),
      branches: [
        for (final tab in tabs)
          StatefulShellBranch(routes: [
            GoRoute(
              path: tab.path,
              builder: (_, _) => tab.label == 'Profil' ? const ProfileTab() : ComingSoon(tab: tab.label, icon: tab.icon),
            ),
          ]),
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
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class RoleShell extends StatelessWidget {
  const RoleShell({super.key, required this.navigation, required this.tabs});

  final StatefulNavigationShell navigation;
  final List<({String path, String label, IconData icon})> tabs;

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

class ComingSoon extends StatelessWidget {
  const ComingSoon({super.key, required this.tab, required this.icon});

  final String tab;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppSpace.emptyIcon, color: theme.colorScheme.primary),
          const SizedBox(height: AppSpace.m),
          Text('Segera hadir', style: theme.textTheme.titleLarge),
        ],
      ),
    );
  }
}

class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final user = session.user;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpace.l),
          children: [
            Text(user.name, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
            Text(user.email, textAlign: TextAlign.center),
            const SizedBox(height: AppSpace.l),
            if (!user.emailVerified) ...[
              FilledButton(onPressed: () => context.go('/verify-email'), child: const Text('Verifikasi email')),
              const SizedBox(height: AppSpace.m),
            ],
            OutlinedButton(onPressed: ref.read(sessionProvider.notifier).logout, child: const Text('Keluar')),
          ],
        ),
      ),
    );
  }
}
