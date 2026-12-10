import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../auth/auth.dart';

final travellerProfileRoute = GoRoute(path: '/t/profile', builder: (_, _) => const ProfileTab());

final guideProfileRoute = GoRoute(path: '/g/profile', builder: (_, _) => const ProfileTab());

final accountPages = <GoRoute>[];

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
