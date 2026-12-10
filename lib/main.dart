import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config.dart';
import 'core/theme.dart';
import 'core/tokens.dart';
import 'features/auth/auth.dart';
import 'shell/router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  runApp(UncontrolledProviderScope(container: container, child: const TrevoraApp()));
  SecureTokenStore.watch(() => container.read(sessionProvider.notifier).syncWithStore());
  // Held back briefly so the splash is seen even when there is nothing to restore.
  Future.delayed(AppConfig.splashMinimum, container.read(sessionProvider.notifier).restore);
}

class TrevoraApp extends ConsumerWidget {
  const TrevoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
        title: 'Trevora',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        routerConfig: ref.watch(routerProvider),
      );
}
