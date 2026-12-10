import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

class GuideSchedulesScreen extends ConsumerWidget {
  const GuideSchedulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(scheduleQueryProvider);

    Future<void> open(String path) async {
      await context.push(path);
      if (context.mounted) ref.invalidate(schedulesProvider);
    }

    return RefreshIndicator(
      onRefresh: () => ref.refresh(schedulesProvider.future),
      child: Scroll(children: [
        Row(children: [
          const Expanded(child: SectionTitle('Jadwal tur')),
          IconButton(
            tooltip: 'Muat ulang',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(schedulesProvider),
          ),
        ]),
        FilledButton.icon(
          onPressed: () => open('/g/schedules/new'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Buat jadwal'),
        ),
        Wrap(spacing: AppSpace.s, runSpacing: AppSpace.s, children: [
          for (final MapEntry(:key, :value) in {'': 'Semua', ...scheduleStatusLabels}.entries)
            ChoiceChip(
              label: Text(value),
              selected: query.status == key,
              onSelected: (_) => ref.read(scheduleQueryProvider.notifier).filter(key),
            ),
        ]),
        AsyncView(
          value: ref.watch(schedulesProvider),
          onRetry: () => ref.invalidate(schedulesProvider),
          builder: (data) => data.items.isEmpty
              ? const EmptyState(icon: Icons.event_busy_rounded, message: 'Belum ada jadwal di sini.')
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.m, children: [
                  CardGrid(children: [
                    for (final s in data.items) ScheduleCard(schedule: s, onTap: () => open('/g/schedules/${s.id}')),
                  ]),
                  if (data.hasMore)
                    TextButton(
                      onPressed: () => ref.read(scheduleQueryProvider.notifier).more(),
                      child: const Text('Muat lagi'),
                    ),
                ]),
        ),
      ]),
    );
  }
}
