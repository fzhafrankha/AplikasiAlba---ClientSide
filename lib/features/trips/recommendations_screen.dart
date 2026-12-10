import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import 'common.dart';
import 'data.dart';

const _checklist = {'passport': 'Paspor', 'visa': 'Visa', 'travel_insurance': 'Asuransi perjalanan'};

const _budgetParts = {
  'accommodation': 'Penginapan',
  'food': 'Makan',
  'activities': 'Aktivitas',
  'transport': 'Transportasi',
  'other': 'Lainnya',
};

List<Map<String, dynamic>> _maps(Object? v) => [if (v is List) ...v.whereType<Map<String, dynamic>>()];

List<String> _strings(Object? v) => [if (v is List) ...v.whereType<String>()];

/// The AI plan for a trip. Opening the page asks for it; the server caches it.
class RecommendationsScreen extends ConsumerStatefulWidget {
  const RecommendationsScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends ConsumerState<RecommendationsScreen> {
  bool _fresh = false;

  @override
  Widget build(BuildContext context) {
    final provider = recommendationProvider((tripId: widget.tripId, fresh: _fresh));
    final value = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rekomendasi AI'),
        actions: [
          TextButton(
            onPressed: value.isLoading
                ? null
                : () => _fresh ? ref.invalidate(provider) : setState(() => _fresh = true),
            child: const Text('Minta ulang'),
          ),
        ],
      ),
      body: AiView(
        value: value.isLoading ? null : value.value,
        error: value.isLoading || !value.hasError ? null : tripError(value.error!),
        onRetry: () => ref.invalidate(provider),
        builder: _plan,
      ),
    );
  }

  Widget _plan(Map<String, dynamic> data) {
    final theme = Theme.of(context);
    final destination = ref.watch(tripProvider(widget.tripId)).value?.destinationId;
    // The AI answers with ids; names come from the destination's place list.
    final names = {
      if (destination != null)
        for (final p in ref.watch(placesProvider(destination)).value ?? const <Named>[]) p.id: p.name,
    };
    final budget = data['estimated_budget'];
    final currency = budget is Map ? '${budget['currency'] ?? ''}' : '';
    // Printed as text; the app does no arithmetic on these estimates.
    String money(Object? amount) => formatMoney('$amount', currency);

    List<Widget> section(String title, List<Widget> children) => children.isEmpty
        ? const []
        : [
            const SizedBox(height: AppSpace.l),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpace.s),
            ...children,
          ];
    List<Widget> bullets(Iterable<String> items) => [for (final item in items) Text('• $item')];

    return PageBody(children: [
      Disclaimer(data['disclaimer'] as String? ?? aiDisclaimer),
      if (data['crowd_data_used'] == true) const Text('Memakai perkiraan keramaian, bukan data langsung.'),
      if (data['summary'] case final String summary) ...[const SizedBox(height: AppSpace.m), Text(summary)],
      ...section('Tempat yang disarankan', [
        for (final p in _maps(data['recommended_places']))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(names[p['tourist_place_id']] ?? 'Tempat wisata'),
            subtitle: Text('${p['reason'] ?? ''}'),
          ),
      ]),
      ...section('Pemandu yang cocok', [
        for (final g in _maps(data['recommended_tour_guides']))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${g['match_reason'] ?? ''}'),
            subtitle: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => context.push('/t/guides/${g['tourguide_id']}'),
                child: const Text('Lihat pemandu'),
              ),
            ),
          ),
      ]),
      ...section('Aktivitas', bullets(_strings(data['activities']))),
      ...section('Tempat makan', bullets(_strings(data['restaurants']))),
      ...section('Transportasi', bullets(_strings(data['transportation']))),
      ...section('Contoh rencana harian', [
        for (final day in _maps(data['itinerary_draft'])) ...[
          Text('Hari ${day['day']}', style: theme.textTheme.titleSmall),
          ...bullets([
            for (final item in _maps(day['items']))
              [
                if ('${item['start_time'] ?? ''}'.isNotEmpty) '${item['start_time']}',
                '${item['title'] ?? ''}',
              ].join(' · '),
          ]),
        ],
      ]),
      ...section('Perkiraan budget', [
        if (budget is Map && budget['total'] is num) ...[
          Text('Total ${money(budget['total'])}', style: theme.textTheme.titleSmall),
          if (budget['breakdown'] case final Map parts)
            for (final part in _budgetParts.entries)
              if (parts[part.key] case final num amount) Text('${part.value}: ${money(amount)}'),
        ],
      ]),
      ...section('Siapkan', bullets(_strings(data['checklist']).map((c) => _checklist[c] ?? c))),
    ]);
  }
}
