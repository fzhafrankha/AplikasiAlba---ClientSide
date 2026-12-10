import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../account/account_screen.dart' show meProvider;
import '../account/shared.dart';
import '../auth/auth.dart';
import 'checklist_screen.dart' show sourceNotes;
import 'data.dart';

const _purposes = {
  'tourism': 'Wisata',
  'business': 'Bisnis',
  'study': 'Belajar',
  'work': 'Kerja',
  'transit': 'Transit',
  'family': 'Kunjungan keluarga',
};

typedef _Query = ({String destination, String nationality, String purpose});

/// Null means the admin has no data for this route: that is an answer, not an error.
final _visaProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, _Query>((ref, q) async {
  try {
    return await ref.watch(apiClientProvider).get('/visa-requirements', query: {
      'destination_country_id': q.destination,
      'nationality_country_id': q.nationality,
      'travel_purpose': q.purpose,
    }) as Map<String, dynamic>;
  } on ApiException catch (e) {
    if (e.code == 'VISA_INFO_NOT_AVAILABLE') return null;
    rethrow;
  }
});

final _requirementsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, _Query>((ref, q) async =>
    await ref.watch(apiClientProvider).post('/documents/check-requirements', body: {
      'destination_country_id': q.destination,
      'nationality_country_id': q.nationality,
      'travel_purpose': q.purpose,
    }) as Map<String, dynamic>);

class VisaScreen extends ConsumerStatefulWidget {
  const VisaScreen({super.key});

  @override
  ConsumerState<VisaScreen> createState() => _VisaState();
}

class _VisaState extends ConsumerState<VisaScreen> {
  String? _destination;
  String? _nationality;
  String _purpose = 'tourism';
  _Query? _query;

  /// A result must never stay on screen under a different selection.
  void _edit(VoidCallback change) => setState(() {
        change();
        _query = null;
      });

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider).value;
    final profile = me?['profile'] as Map<String, dynamic>?;
    final nationality =
        _nationality ?? (profile?['passport_country_id'] ?? me?['country_of_origin_id']) as String?;
    final destination = _destination;
    final query = _query;
    return FeaturePage(
      title: 'Cek visa',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Section(
              children: [
                CountryField(
                    label: 'Negara tujuan', value: destination, onChanged: (v) => _edit(() => _destination = v)),
                CountryField(
                    label: 'Kewarganegaraan', value: nationality, onChanged: (v) => _edit(() => _nationality = v)),
                DropdownButtonFormField<String>(
                  initialValue: _purpose,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tujuan perjalanan'),
                  items: [
                    for (final p in _purposes.entries) DropdownMenuItem(value: p.key, child: Text(p.value)),
                  ],
                  onChanged: (v) => _edit(() => _purpose = v ?? _purpose),
                ),
                FilledButton(
                  onPressed: destination == null || nationality == null
                      ? null
                      : () => setState(() =>
                          _query = (destination: destination, nationality: nationality, purpose: _purpose)),
                  child: const Text('Cek persyaratan'),
                ),
              ],
            ),
            if (query != null) ...[
              AsyncView(
                value: ref.watch(_visaProvider(query)),
                onRetry: () => ref.invalidate(_visaProvider(query)),
                builder: _visa,
              ),
              AsyncView(
                value: ref.watch(_requirementsProvider(query)),
                onRetry: () => ref.invalidate(_requirementsProvider(query)),
                builder: _requirements,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _visa(Map<String, dynamic>? visa) {
    if (visa == null) {
      return const Section(
        title: 'Visa',
        children: [Text('Belum ada data visa untuk kombinasi ini. Cek situs resmi kedutaan atau imigrasi.')],
      );
    }
    final source = visa['official_source_url'] as String?;
    final checked = parseDate(visa['last_verified_at']);
    final disclaimer = visa['disclaimer'] as String?;
    return Section(
      title: switch (visa['visa_required']) { true => 'Perlu visa', false => 'Bebas visa', _ => 'Visa' },
      children: [
        if (visa['visa_type'] != null) Info('Jenis visa', '${visa['visa_type']}'),
        if (visa['max_stay_days'] != null) Info('Lama tinggal maksimal', '${visa['max_stay_days']} hari'),
        if (visa['min_passport_validity_months'] != null)
          Info('Masa berlaku paspor minimal', '${visa['min_passport_validity_months']} bulan'),
        // Free text from the admin, not an amount of money.
        if (visa['fees'] != null) Info('Biaya', '${visa['fees']}'),
        if (visa['application_process'] != null) Info('Cara mengajukan', '${visa['application_process']}'),
        Info('Terakhir dicek', checked == null ? '-' : formatDate(checked)),
        if (source != null) ...[
          Info('Sumber resmi', source),
          OutlinedButton(
              onPressed: () => openExternal(context, ref, source), child: const Text('Buka sumber resmi')),
        ],
        if (disclaimer != null) Text(disclaimer, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _requirements(Map<String, dynamic> data) {
    final note = sourceNotes[data['source']];
    final message = data['message'] as String?;
    return Section(
      title: 'Dokumen yang disiapkan',
      children: [
        if (note != null) Text(note),
        if (message != null) Text(message, style: Theme.of(context).textTheme.bodySmall),
        for (final type in (data['required'] as List? ?? const [])) Text('• ${typeLabel('$type')}'),
      ],
    );
  }
}
