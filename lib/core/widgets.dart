import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'theme.dart';

String errorText(Object error) =>
    error is ApiException ? messageFor(error) : 'Ada yang salah. Coba lagi.';

void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

void showError(BuildContext context, Object error) => showMessage(context, errorText(error));

/// Loading, error with retry, or [builder] for the data.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.onRetry, required this.builder});

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        data: builder,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: Icons.cloud_off_rounded,
          message: errorText(e),
          action: FilledButton.tonal(onPressed: onRetry, child: const Text('Coba lagi')),
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppSpace.emptyIcon, color: theme.colorScheme.primary),
            const SizedBox(height: AppSpace.m),
            Text(message, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (action case final action?) ...[
              const SizedBox(height: AppSpace.m),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: AppSpace.formWidth), child: action),
            ],
          ],
        ),
      ),
    );
  }
}

/// Placeholder for a screen that is not built yet.
class ComingSoon extends StatelessWidget {
  const ComingSoon({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => EmptyState(icon: icon, message: 'Segera hadir');
}
