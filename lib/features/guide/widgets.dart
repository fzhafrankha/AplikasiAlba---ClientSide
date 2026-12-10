import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';

/// Disabled while its action runs; failures show as a snack bar.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.secondary = false});

  final String label;
  final Future<void> Function()? onPressed;
  final bool secondary;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || widget.onPressed == null ? null : _run;
    return widget.secondary
        ? OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(widget.label),
          )
        : FilledButton(onPressed: onPressed, child: Text(widget.label));
  }
}

/// A page outside the shell.
class GuidePage extends StatelessWidget {
  const GuidePage({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Breakpoints.maxContent),
              child: child,
            ),
          ),
        ),
      );
}

class Scroll extends StatelessWidget {
  const Scroll({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpace.m),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.m, children: children),
      );
}

/// One column on a phone, two on a wide screen.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth >= Breakpoints.wide ? 2 : 1;
        final width = (box.maxWidth - (columns - 1) * AppSpace.s) / columns;
        return Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      });
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Text(title, style: Theme.of(context).textTheme.titleLarge);
}

/// A card holding one line of explanation.
class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.icon = Icons.info_outline_rounded});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: ListTile(leading: Icon(icon), title: Text(message)),
      );
}

/// `date, 09:00–17:00 (zone)` from the destination's local strings.
String scheduleTime(Schedule s) {
  final day = DateTime.tryParse(s.date);
  return '${day == null ? s.date : formatDate(day)}, ${s.startTime}–${s.endTime} (${s.timezone})';
}

class ScheduleCard extends StatelessWidget {
  const ScheduleCard({super.key, required this.schedule, required this.onTap});

  final Schedule schedule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          title: Text(schedule.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${label(scheduleStatusLabels, schedule.status)} · ${schedule.destinationName}\n'
            '${scheduleTime(schedule)}\n'
            '${schedule.bookedCount}/${schedule.capacity} peserta · '
            '${formatMoney(schedule.price, schedule.currency)} per orang',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
        ),
      );
}

/// One card per currency; amounts are never added across currencies.
class EarningsCards extends StatelessWidget {
  const EarningsCards({super.key, required this.summary});

  final List<Map<String, dynamic>> summary;

  @override
  Widget build(BuildContext context) {
    if (summary.isEmpty) return const Notice('Belum ada pendapatan.', icon: Icons.savings_outlined);
    return CardGrid(children: [
      for (final row in summary)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Column(spacing: AppSpace.s, children: [
              for (final (key, name) in const [
                ('available', 'Siap dicairkan'),
                ('pending', 'Tertahan'),
                ('paid_out', 'Sudah dicairkan'),
              ])
                Row(spacing: AppSpace.s, children: [
                  Expanded(child: Text(name)),
                  Flexible(
                    child: Text(
                      formatMoney(text(row[key]), text(row['currency'])),
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ]),
            ]),
          ),
        ),
    ]);
  }
}
