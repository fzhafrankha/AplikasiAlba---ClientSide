import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'common.dart';
import 'data.dart';
import 'item_dialog.dart';

/// One trip with its day by day itinerary.
class TripDetailScreen extends ConsumerWidget {
  const TripDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Detail trip')),
        body: AsyncView(
          value: ref.watch(tripProvider(id)),
          onRetry: () => ref.invalidate(tripProvider(id)),
          builder: (trip) => _Detail(trip),
        ),
      );
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail(this.trip);

  final Trip trip;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> {
  bool _busy = false;
  bool _generating = false;
  String? _summary;
  String? _disclaimer;

  Trip get trip => widget.trip;

  /// One mutation at a time; the trip is refetched either way, so a status that
  /// changed on the server shows up after a refusal too.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showMessage(context, tripError(e));
    } finally {
      if (mounted) {
        ref.invalidate(tripProvider(trip.id));
        ref.invalidate(tripsProvider);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _post(String action) => _run(() => ref.read(apiClientProvider).post('/trips/${trip.id}/$action'));

  Future<void> _cancel() async {
    if (await confirm(context,
        title: 'Batalkan trip?', body: 'Trip yang dibatalkan nggak bisa diaktifkan lagi.', yes: 'Ya, batalkan')) {
      if (mounted) await _post('cancel');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, title: 'Hapus trip?', body: 'Trip dan itinerary-nya dihapus.', yes: 'Ya, hapus')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).delete('/trips/${trip.id}');
      if (!mounted) return;
      ref.invalidate(tripsProvider);
      context.canPop() ? context.pop() : context.go('/t/trips');
    } catch (e) {
      if (mounted) {
        showMessage(context, tripError(e));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _generate({required bool again}) async {
    if (!await confirm(context,
        title: 'Susun pakai AI?',
        body: 'Hari yang sudah kamu ubah manual tetap aman. Hari lainnya diganti seluruhnya.',
        yes: 'Ya, buat')) {
      return;
    }
    if (!mounted) return;
    setState(() => _generating = true);
    await _run(() async {
      final data = await ref
          .read(apiClientProvider)
          .post('/trips/${trip.id}/itinerary/${again ? 'regenerate' : 'generate'}',
              receiveTimeout: AppConfig.aiTimeout) as Map<String, dynamic>;
      if (!mounted) return;
      _summary = data['summary'] as String?;
      _disclaimer = data['disclaimer'] as String?;
    });
    if (mounted) setState(() => _generating = false);
  }

  Future<void> _deleteItem(ItineraryItem item) async {
    if (!await confirm(context, title: 'Hapus kegiatan?', body: item.title, yes: 'Ya, hapus')) return;
    if (mounted) await _run(() => ref.read(apiClientProvider).delete('/itinerary-items/${item.id}'));
  }

  Future<void> _addPlace(String destinationId, int day) async {
    final place = await showModalBottomSheet<Named>(
      context: context,
      builder: (_) => _PlaceSheet(destinationId),
    );
    if (place == null || !mounted) return;
    await _run(() => ref
        .read(apiClientProvider)
        .post('/tourist-places/${place.id}/add-to-trip', body: {'trip_id': trip.id, 'day_number': day}));
  }

  void _editItem(int day, [ItineraryItem? item]) => showDialog<void>(
        context: context,
        builder: (_) => ItemDialog(trip: trip, day: day, item: item),
      );

  Widget _day(int number, ItineraryDay? day) {
    final theme = Theme.of(context);
    final start = trip.start;
    final date = day?.date ?? (start == null ? null : DateTime(start.year, start.month, start.day + number - 1));
    final items = day?.items ?? const <ItineraryItem>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(date == null ? 'Hari $number' : 'Hari $number · ${formatDate(date)}',
                style: theme.textTheme.titleMedium),
            if (items.any((i) => i.edited))
              Text('Diubah manual, nggak ditimpa AI', style: theme.textTheme.bodySmall)
            else if (day?.byAi ?? false)
              Text('Disusun AI', style: theme.textTheme.bodySmall),
            if (items.isEmpty) const Text('Belum ada kegiatan.'),
            for (final item in items) _item(number, item),
            if (trip.canPlan)
              Wrap(
                spacing: AppSpace.s,
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : () => _editItem(number),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Tambah'),
                  ),
                  if (trip.destinationId case final destination?)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _addPlace(destination, number),
                      icon: const Icon(Icons.place_rounded),
                      label: const Text('Dari tempat wisata'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _item(int day, ItineraryItem item) {
    final time = [?item.start, ?item.end].join(' – ');
    final route = Uri.tryParse(item.directionsUrl ?? '');
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: Theme.of(context).textTheme.titleSmall),
                if (time.isNotEmpty) Text(time),
                if (item.travelMinutes > 0) Text('Perkiraan ${item.travelMinutes} menit perjalanan'),
                if (item.notes case final notes?) Text(notes),
                if (route != null && route.isScheme('https'))
                  TextButton.icon(
                    onPressed: () => launchUrl(route),
                    icon: const Icon(Icons.directions_rounded),
                    label: const Text('Buka rute'),
                  ),
              ],
            ),
          ),
          if (trip.canPlan) ...[
            IconButton(
              tooltip: 'Ubah kegiatan',
              onPressed: _busy ? null : () => _editItem(day, item),
              icon: const Icon(Icons.edit_rounded),
            ),
            IconButton(
              tooltip: 'Hapus kegiatan',
              onPressed: _busy ? null : () => _deleteItem(item),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = {for (final d in trip.itinerary) d.number: d};
    final count = days.keys.fold(trip.days, max);
    final byAi = trip.itinerary.any((d) => d.byAi);
    const gap = SizedBox(height: AppSpace.m);
    final level = budgetLevels[trip.budgetLevel];

    return PageBody(children: [
      Text(trip.title, style: theme.textTheme.headlineSmall),
      Wrap(children: [if (trip.status.isNotEmpty) Chip(label: Text(trip.statusLabel))]),
      if (trip.place.isNotEmpty) Text(trip.place),
      Text('${dateRange(trip.start, trip.end)} · ${trip.days} hari · ${trip.travellers} orang'),
      if (trip.budgetAmount case final amount?) Text(formatMoney(amount, trip.budgetCurrency ?? '')),
      if (level != null) Text('Budget: $level'),
      if (travelPurposes[trip.purpose] case final purpose?) Text('Tujuan: $purpose'),
      if (trip.preferences.isNotEmpty)
        Text('Minat: ${trip.preferences.map((p) => interests[p] ?? p).join(', ')}'),
      gap,
      Wrap(
        spacing: AppSpace.s,
        runSpacing: AppSpace.s,
        children: [
          if (trip.canConfirm)
            FilledButton(
              style: inlineButton,
              onPressed: _busy ? null : () => _post('confirm'),
              child: const Text('Konfirmasi'),
            ),
          if (trip.canEdit)
            OutlinedButton(
              onPressed: _busy ? null : () => context.push('/t/trips/${trip.id}/edit'),
              child: const Text('Ubah'),
            ),
          if (trip.canCancel)
            OutlinedButton(onPressed: _busy ? null : _cancel, child: const Text('Batalkan trip')),
          if (trip.canDelete) TextButton(onPressed: _busy ? null : _delete, child: const Text('Hapus')),
          if (trip.canPlan)
            TextButton.icon(
              onPressed: () => context.push('/t/trips/${trip.id}/recommendations'),
              icon: const Icon(Icons.lightbulb_outline_rounded),
              label: const Text('Rekomendasi AI'),
            ),
          TextButton.icon(
            onPressed: () => context.push('/t/ai?trip=${trip.id}'),
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Tanya AI'),
          ),
          TextButton.icon(
            onPressed: () => context.push('/t/checklist/${trip.id}'),
            icon: const Icon(Icons.checklist_rounded),
            label: const Text('Cek dokumen'),
          ),
        ],
      ),
      gap,
      Text('Itinerary', style: theme.textTheme.titleLarge),
      if (trip.canPlan) ...[
        const SizedBox(height: AppSpace.s),
        FilledButton.icon(
          onPressed: _busy ? null : () => _generate(again: byAi),
          icon: const Icon(Icons.auto_awesome_rounded),
          label: Text(_generating
              ? 'AI lagi menyusun…'
              : byAi
                  ? 'Buat ulang dengan AI'
                  : 'Buat itinerary dengan AI'),
        ),
      ],
      if (_summary case final summary?) ...[gap, Text(summary)],
      if (_disclaimer != null || byAi) ...[gap, Disclaimer(_disclaimer ?? aiDisclaimer)],
      gap,
      for (var n = 1; n <= count; n++) _day(n, days[n]),
    ]);
  }
}

class _PlaceSheet extends ConsumerWidget {
  const _PlaceSheet(this.destinationId);

  final String destinationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(placesProvider(destinationId)),
        onRetry: () => ref.invalidate(placesProvider(destinationId)),
        builder: (places) => places.isEmpty
            ? const EmptyState(icon: Icons.place_rounded, message: 'Belum ada tempat wisata untuk destinasi ini.')
            : ListView(
                children: [
                  for (final p in places) ListTile(title: Text(p.name), onTap: () => Navigator.pop(context, p)),
                ],
              ),
      );
}
