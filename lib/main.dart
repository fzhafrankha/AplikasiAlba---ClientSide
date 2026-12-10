import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config.dart';
import 'core/realtime.dart';
import 'core/theme.dart';
import 'core/tokens.dart';
import 'features/auth/auth.dart';
import 'shell/router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Riverpod's automatic retry would hide errors; screens offer "Coba lagi".
  final container = ProviderContainer(retry: (_, _) => null);
  container.listen(sessionProvider, (previous, session) {
    final realtime = container.read(realtimeProvider);
    // Another account in the same tab needs its own socket.
    if (previous is SignedIn && (session is! SignedIn || session.user.id != previous.user.id)) {
      realtime.stop();
    }
    if (session is SignedIn) realtime.start();
  });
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
        locale: const Locale('id'),
        supportedLocales: const [Locale('id')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: ref.watch(routerProvider),
      );
}
