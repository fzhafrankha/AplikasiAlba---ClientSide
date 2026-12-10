import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../auth/auth.dart';
import 'account_screen.dart';

final travellerProfileRoute = GoRoute(path: '/t/profile', builder: (_, _) => const ProfileTab());

final guideProfileRoute = GoRoute(path: '/g/profile', builder: (_, _) => const ProfileTab());

final accountPages = <GoRoute>[
  GoRoute(path: '/t/account', builder: (_, _) => const AccountScreen()),
  GoRoute(path: '/g/account', builder: (_, _) => const AccountScreen()),
];

const _travellerLinks = [
  (icon: Icons.folder_shared_rounded, label: 'Dokumen perjalanan', path: '/t/documents'),
  (icon: Icons.public_rounded, label: 'Cek visa', path: '/t/visa'),
  (icon: Icons.menu_book_rounded, label: 'Paspor', path: '/t/passport'),
];

class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final user = session.user;
    final guide = user.role == UserRole.tourGuide;
    final photo = user.profilePhotoUrl;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: CircleAvatar(
                  radius: AppSpace.xl,
                  foregroundImage: photo.isEmpty ? null : NetworkImage(photo),
                  onForegroundImageError: photo.isEmpty ? null : (_, _) {},
                  child: const Icon(Icons.person_rounded, size: AppSpace.xl),
                ),
              ),
              const SizedBox(height: AppSpace.m),
              Text(user.name, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
              Text(user.email, textAlign: TextAlign.center),
              const SizedBox(height: AppSpace.l),
              if (!user.emailVerified) ...[
                FilledButton(onPressed: () => context.go('/verify-email'), child: const Text('Verifikasi email')),
                const SizedBox(height: AppSpace.m),
              ],
              for (final link in [
                (icon: Icons.manage_accounts_rounded, label: 'Edit akun', path: guide ? '/g/account' : '/t/account'),
                if (guide) (icon: Icons.badge_rounded, label: 'Profil pemandu', path: '/g/guide-profile'),
                if (!guide) ..._travellerLinks,
              ])
                ListTile(
                  leading: Icon(link.icon),
                  title: Text(link.label),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push(link.path),
                ),
              const SizedBox(height: AppSpace.m),
              OutlinedButton(onPressed: ref.read(sessionProvider.notifier).logout, child: const Text('Keluar')),
            ],
          ),
        ),
      ),
    );
  }
}
