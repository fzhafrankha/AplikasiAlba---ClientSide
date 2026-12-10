import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// The theme's filled buttons are full width; this one sits inline.
ButtonStyle get inlineButton => FilledButton.styleFrom(minimumSize: const Size(48, 48));

String dateRange(DateTime? start, DateTime? end) =>
    start == null || end == null ? 'Tanggal belum ada' : '${formatDate(start)} – ${formatDate(end)}';

/// Scrolling page body, held to the content width on wide screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final side = (constraints.maxWidth - Breakpoints.maxContent) / 2;
          return ListView(
            padding: EdgeInsets.symmetric(horizontal: side > AppSpace.m ? side : AppSpace.m, vertical: AppSpace.m),
            children: children,
          );
        },
      );
}

/// The server's AI disclaimer, wherever AI output is shown.
class Disclaimer extends StatelessWidget {
  const Disclaimer(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded),
          const SizedBox(width: AppSpace.s),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ],
      );
}

/// Loading and error states with the wording of this feature (`AsyncView` only
/// knows the core error codes).
class AiView<T> extends StatelessWidget {
  const AiView({super.key, required this.value, required this.onRetry, required this.error, required this.builder});

  final T? value;
  final VoidCallback onRetry;
  final String? error;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    if (error case final message?) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        message: message,
        action: FilledButton.tonal(onPressed: onRetry, child: const Text('Coba lagi')),
      );
    }
    if (value case final data?) return builder(data);
    return const Center(child: CircularProgressIndicator());
  }
}

Future<bool> confirm(BuildContext context, {required String title, required String body, required String yes}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Nggak jadi')),
          FilledButton(style: inlineButton, onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;
