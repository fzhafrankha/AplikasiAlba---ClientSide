import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'common.dart';
import 'data.dart';

/// The Trip tab: the traveller's trips, filtered by the server's status.
class TripsScreen extends ConsumerStatefulWidget {
  const TripsScreen({super.key});

  @override
  ConsumerState<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends ConsumerState<TripsScreen> {
  String? _status;
  bool _loadingMore = false;

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      await ref.read(tripsProvider(_status).notifier).loadMore();
    } catch (e) {
      if (mounted) showMessage(context, tripError(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = tripsProvider(_status);
    return PageBody(children: [
      Wrap(
        spacing: AppSpace.s,
        runSpacing: AppSpace.s,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Trip kamu', style: Theme.of(context).textTheme.headlineSmall),
          FilledButton.icon(
            style: inlineButton,
            onPressed: () => context.push('/t/trips/new'),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Trip baru'),
          ),
          OutlinedButton.icon(
            onPressed: () => context.push('/t/ai'),
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Tanya AI'),
          ),
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: () => ref.invalidate(provider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.m),
      Wrap(
        spacing: AppSpace.s,
        runSpacing: AppSpace.s,
        children: [
          for (final (value, label) in [(null, 'Semua'), for (final s in tripStatuses.entries) (s.key, s.value)])
            ChoiceChip(
              label: Text(label),
              selected: _status == value,
              onSelected: (_) => setState(() => _status = value),
            ),
        ],
      ),
      const SizedBox(height: AppSpace.m),
      AsyncView(
        value: ref.watch(provider),
        onRetry: () => ref.invalidate(provider),
        builder: (list) {
          if (list.trips.isEmpty) {
            return const EmptyState(
              icon: Icons.luggage_rounded,
              message: 'Belum ada trip di sini. Yuk bikin rencana.',
            );
          }
          return Column(children: [
            LayoutBuilder(builder: (context, constraints) {
              final columns = constraints.maxWidth >= Breakpoints.wide ? 2 : 1;
              final width = (constraints.maxWidth - AppSpace.s * (columns - 1)) / columns;
              return Wrap(
                spacing: AppSpace.s,
                runSpacing: AppSpace.s,
                children: [
                  for (final trip in list.trips) SizedBox(width: width, child: _TripCard(trip)),
                ],
              );
            }),
            if (list.hasMore)
              TextButton(onPressed: _loadingMore ? null : _more, child: const Text('Muat lagi')),
          ]);
        },
      ),
    ]);
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard(this.trip);

  final Trip trip;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/t/trips/${trip.id}'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trip.title, style: Theme.of(context).textTheme.titleMedium),
                if (trip.place.isNotEmpty) Text(trip.place),
                Text(dateRange(trip.start, trip.end)),
                const SizedBox(height: AppSpace.s),
                if (trip.status.isNotEmpty) Chip(label: Text(trip.statusLabel)),
              ],
            ),
          ),
        ),
      );
}
