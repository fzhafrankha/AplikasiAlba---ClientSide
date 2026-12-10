import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../account/account_screen.dart' show meProvider;
import '../account/shared.dart';
import '../auth/auth.dart';

/// How far the date pickers reach around today.
const _expiryYears = 20;
const _returnYears = 5;

const _statusLabels = {
  'valid': 'Masih berlaku',
  'expiring_soon': 'Segera kedaluwarsa',
  'expired': 'Kedaluwarsa',
  'missing': 'Belum lengkap',
};
const _fieldLabels = {
  'passport_number': 'nomor paspor',
  'passport_expiration_date': 'tanggal kedaluwarsa',
  'passport_country_id': 'negara paspor',
};
final _number = RegExp(r'^[A-Za-z0-9]{5,20}$');

typedef _Check = ({String? destination, String? returnDate});

final _statusProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, _Check>((ref, check) async =>
    await ref.watch(apiClientProvider).get('/me/passport-status', query: {
      'destination_country_id': ?check.destination,
      'return_date': ?check.returnDate,
    }) as Map<String, dynamic>);

class PassportScreen extends ConsumerStatefulWidget {
  const PassportScreen({super.key});

  @override
  ConsumerState<PassportScreen> createState() => _PassportState();
}

class _PassportState extends ConsumerState<PassportScreen> {
  final _form = GlobalKey<FormState>();
  final _input = TextEditingController();
  DateTime? _expiry;
  String? _country;
  String? _destination;
  DateTime? _returnDate;
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final number = _input.text.trim().toUpperCase();
    final body = {
      if (number.isNotEmpty) 'passport_number': number,
      if (_expiry != null) 'passport_expiration_date': apiDate(_expiry!),
      'passport_country_id': ?_country,
    };
    if (body.isEmpty) return showMessage(context, 'Isi dulu yang mau diubah.');
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).patch('/me/traveller-profile', body: body);
      if (!mounted) return;
      // The full number must not stay on screen.
      _input.clear();
      setState(() {
        _expiry = null;
        _country = null;
      });
      ref.invalidate(_statusProvider);
      ref.invalidate(meProvider);
      showMessage(context, 'Data paspor disimpan.');
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final check = (
      destination: _destination,
      returnDate: _returnDate == null ? null : apiDate(_returnDate!),
    );
    final now = DateTime.now();
    return FeaturePage(
      title: 'Paspor',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AsyncView(
              value: ref.watch(_statusProvider(check)),
              onRetry: () => ref.invalidate(_statusProvider(check)),
              builder: _status,
            ),
            Section(
              title: 'Cek untuk perjalanan',
              children: [
                CountryField(
                    label: 'Negara tujuan', value: _destination, onChanged: (v) => setState(() => _destination = v)),
                DateField(
                  label: 'Tanggal pulang',
                  value: _returnDate,
                  first: now,
                  last: DateTime(now.year + _returnYears),
                  onChanged: (v) => setState(() => _returnDate = v),
                ),
              ],
            ),
            Section(
              title: 'Perbarui data paspor',
              children: [
                Form(
                  key: _form,
                  child: TextFormField(
                    controller: _input,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Nomor paspor baru'),
                    validator: (v) {
                      final text = (v ?? '').trim();
                      return text.isEmpty || _number.hasMatch(text) ? null : '5 sampai 20 huruf atau angka';
                    },
                  ),
                ),
                DateField(
                  label: 'Berlaku sampai',
                  value: _expiry,
                  first: DateTime(now.year - _expiryYears),
                  last: DateTime(now.year + _expiryYears),
                  onChanged: (v) => setState(() => _expiry = v),
                ),
                CountryField(label: 'Negara paspor', value: _country, onChanged: (v) => setState(() => _country = v)),
                const Text('Yang kosong tidak diubah. Nomor disimpan terenkripsi.'),
                FilledButton(onPressed: _busy ? null : _save, child: const Text('Simpan paspor')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(Map<String, dynamic> status) {
    final masked = status['passport_number_masked'] as String?;
    final expiry = parseDate(status['expiration_date']);
    final days = status['days_until_expiry'] as int?;
    final missing = (status['missing_fields'] as List? ?? const []).map((f) => _fieldLabels[f] ?? '$f').toList();
    final validity = status['validity_check'] as Map<String, dynamic>?;
    final until = parseDate(validity?['required_valid_until']);
    final disclaimer = status['disclaimer'] as String?;
    return Section(
      title: _statusLabels[status['status']] ?? '${status['status']}',
      children: [
        if (masked != null && masked.isNotEmpty) Info('Nomor paspor', masked),
        if (expiry != null)
          Info('Berlaku sampai', days == null
              ? formatDate(expiry)
              : '${formatDate(expiry)} (${days < 0 ? 'sudah lewat ${-days} hari' : '$days hari lagi'})'),
        if (missing.isNotEmpty) Info('Belum diisi', missing.join(', ')),
        if (validity != null) ...[
          Info(
              'Untuk perjalanan ini',
              validity['ok'] == true
                  ? 'Masa berlaku paspor cukup'
                  : 'Masa berlaku paspor kurang, perpanjang dulu'),
          if (until != null)
            Info('Harus berlaku sampai', '${formatDate(until)} (${validity['min_validity_required_months']} bulan)'),
          Info(
              'Dasar aturan',
              validity['min_validity_source'] == 'official_data'
                  ? 'Data resmi negara tujuan'
                  : 'Aturan umum (rekomendasi), bukan data resmi'),
        ],
        if (disclaimer != null) Text(disclaimer, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
