import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../features/auth/auth.dart';

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final still = MediaQuery.of(context).disableAnimations;
    final wordmark = SvgPicture.asset(
      'assets/splash/trevora_wordmark.svg',
      width: AppSpace.wordmarkWidth,
      semanticsLabel: 'TREVORA',
    );
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : 0, end: 1),
                duration: still ? Duration.zero : AppConfig.splashAnimation,
                curve: Curves.easeOutBack,
                builder: (_, t, child) => Opacity(
                  opacity: t.clamp(0, 1),
                  child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
                ),
                child: wordmark,
              ),
              if (session is SessionError) ...[
                const SizedBox(height: AppSpace.l),
                Text(messageFor(session.error), textAlign: TextAlign.center),
                const SizedBox(height: AppSpace.m),
                FilledButton(
                  onPressed: ref.read(sessionProvider.notifier).restore,
                  child: const Text('Coba lagi'),
                ),
                TextButton(onPressed: ref.read(sessionProvider.notifier).logout, child: const Text('Keluar')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
