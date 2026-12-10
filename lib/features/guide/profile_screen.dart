import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/upload.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

class GuideProfileScreen extends ConsumerWidget {
  const GuideProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => GuidePage(
        title: 'Profil pemandu',
        child: AsyncView(
          value: ref.watch(guideProfileProvider),
          onRetry: () => ref.invalidate(guideProfileProvider),
          builder: (profile) => Scroll(children: [
            Notice(
              [
                label(verificationLabels, profile.status),
                if (profile.status == 'rejected' && profile.note.isNotEmpty) 'Catatan admin: ${profile.note}',
                if (profile.ratingCount > 0) 'Rating ${profile.ratingAvg} dari ${profile.ratingCount} ulasan',
              ].join('\n'),
              icon: profile.verified ? Icons.verified_rounded : Icons.verified_user_outlined,
            ),
            const SectionTitle('Profil publik'),
            _ProfileForm(profile),
            if (profile.status == 'unsubmitted' || profile.status == 'rejected') ...[
              const SectionTitle('Verifikasi identitas'),
              const _KycForm(),
            ] else ...[
              const SectionTitle('Rekening pencairan'),
              if (profile.bankMasked.isNotEmpty) Notice(profile.bankMasked, icon: Icons.account_balance_rounded),
              const _BankForm(),
            ],
          ]),
        ),
      );
}

void _reload(WidgetRef ref) {
  ref.invalidate(guideProfileProvider);
  ref.invalidate(dashboardProvider);
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm(this.profile);

  final GuideProfile profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _form = GlobalKey<FormState>();
  late final _bio = TextEditingController(text: widget.profile.bio);
  late final _years = TextEditingController(text: widget.profile.experienceYears);
  late final _certifications = TextEditingController(text: widget.profile.certifications.join('\n'));
  late final _price = TextEditingController(text: widget.profile.basePricePerDay);
  late final _languages = {...widget.profile.languages};
  late String _currency = widget.profile.currency;

  @override
  void dispose() {
    for (final c in [_bio, _years, _certifications, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _certificationLines =>
      [for (final line in _certifications.text.split('\n')) if (line.trim().isNotEmpty) line.trim()];

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final years = _years.text.trim();
    final price = _price.text.trim();
    await ref.read(apiClientProvider).patch('/me/tourguide-profile', body: {
      'bio': _bio.text.trim(),
      if (years.isNotEmpty) 'experience_years': int.parse(years),
      'languages': _languages.toList(),
      'certifications': _certificationLines,
      if (price.isNotEmpty) 'base_price_per_day': num.parse(price),
      'currency': _currency,
    });
    if (!mounted) return;
    _reload(ref);
    showMessage(context, 'Profil tersimpan.');
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.m, children: [
          TextFormField(
            controller: _bio,
            maxLines: 4,
            maxLength: 5000,
            decoration: const InputDecoration(labelText: 'Tentang kamu'),
          ),
          TextFormField(
            controller: _years,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Pengalaman (tahun)'),
            validator: (v) {
              if ((v ?? '').trim().isEmpty) return null;
              final n = int.tryParse(v!.trim());
              return n == null || n < 0 || n > 80 ? 'Antara 0 dan 80' : null;
            },
          ),
          const Text('Bahasa yang dikuasai'),
          Wrap(spacing: AppSpace.s, runSpacing: AppSpace.s, children: [
            for (final code in {...guideLanguages.keys, ...widget.profile.languages})
              FilterChip(
                label: Text(guideLanguages[code] ?? code),
                selected: _languages.contains(code),
                onSelected: (on) => setState(() => on ? _languages.add(code) : _languages.remove(code)),
              ),
          ]),
          TextFormField(
            controller: _certifications,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Sertifikasi (satu per baris)'),
            validator: (_) {
              final lines = _certificationLines;
              if (lines.length > maxCertifications) return 'Maksimal $maxCertifications sertifikasi';
              return lines.any((l) => l.length > 200) ? 'Tiap baris maksimal 200 karakter' : null;
            },
          ),
          TextFormField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Harga dasar per hari (opsional)'),
            validator: (v) => (v ?? '').trim().isEmpty ? null : moneyError(v, _currency),
          ),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            decoration: const InputDecoration(labelText: 'Mata uang'),
            items: [
              for (final c in {...guideCurrencies, _currency}) DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (v) => setState(() => _currency = v ?? _currency),
          ),
          BusyButton(label: 'Simpan profil', onPressed: _save),
        ]),
      );
}

/// Payout account inputs. The server only ever returns the account masked.
class _Bank {
  final name = TextEditingController();
  final number = TextEditingController();
  final holder = TextEditingController();
  final swift = TextEditingController();

  Map<String, String> get json => {
        'bank_name': name.text.trim(),
        'account_number': number.text.replaceAll(' ', ''),
        'account_holder': holder.text.trim(),
        if (swift.text.trim().isNotEmpty) 'swift_code': swift.text.trim(),
      };

  void clear() {
    for (final c in [name, number, holder, swift]) {
      c.clear();
    }
  }

  void dispose() {
    for (final c in [name, number, holder, swift]) {
      c.dispose();
    }
  }

  List<Widget> get fields => [
        TextFormField(
          controller: name,
          maxLength: 100,
          decoration: const InputDecoration(labelText: 'Nama bank'),
          validator: requiredText,
        ),
        TextFormField(
          controller: number,
          maxLength: 50,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Nomor rekening'),
          validator: requiredText,
        ),
        TextFormField(
          controller: holder,
          maxLength: 150,
          decoration: const InputDecoration(labelText: 'Nama pemilik rekening'),
          validator: requiredText,
        ),
        TextFormField(
          controller: swift,
          maxLength: 20,
          decoration: const InputDecoration(labelText: 'Kode SWIFT (opsional)'),
        ),
      ];
}

class _BankForm extends ConsumerStatefulWidget {
  const _BankForm();

  @override
  ConsumerState<_BankForm> createState() => _BankFormState();
}

class _BankFormState extends ConsumerState<_BankForm> {
  final _form = GlobalKey<FormState>();
  final _bank = _Bank();

  @override
  void dispose() {
    _bank.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    // `patch` on this client goes out as PUT.
    await ref.read(guideBankClientProvider).patch('/me/tourguide-profile/bank-account', body: _bank.json);
    if (!mounted) return;
    _bank.clear();
    _reload(ref);
    showMessage(context, 'Rekening diperbarui.');
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.s, children: [
          ..._bank.fields,
          BusyButton(label: 'Simpan rekening', onPressed: _save),
        ]),
      );
}

const _documentTypes = {'id_card': 'KTP / paspor', 'certificate': 'Sertifikat', 'other': 'Dokumen lain'};

typedef _Document = ({String type, PickedFile file});

class _KycForm extends ConsumerStatefulWidget {
  const _KycForm();

  @override
  ConsumerState<_KycForm> createState() => _KycFormState();
}

class _KycFormState extends ConsumerState<_KycForm> {
  final _form = GlobalKey<FormState>();
  final _bank = _Bank();
  final _documents = <_Document>[];

  /// A retry reuses what already reached storage.
  final _keys = <PickedFile, String>{};
  bool _missingId = false;

  @override
  void dispose() {
    _bank.dispose();
    super.dispose();
  }

  Future<void> _add(String type) async {
    final file = await ref.read(guidePickFileProvider)(UploadPurpose.guideKyc);
    if (file == null || !mounted) return;
    if (file.bytes.length > UploadPurpose.guideKyc.maxBytes) throw const ApiException('FILE_TOO_LARGE');
    setState(() {
      _documents.add((type: type, file: file));
      if (type == 'id_card') _missingId = false;
    });
  }

  Future<void> _submit() async {
    final valid = _form.currentState!.validate();
    // The list can still be edited while uploads run.
    final documents = [..._documents];
    final hasId = documents.any((d) => d.type == 'id_card');
    setState(() => _missingId = !hasId);
    if (!valid || !hasId) return;
    final api = ref.read(apiClientProvider);
    final uploader = ref.read(uploaderProvider);
    for (final d in documents) {
      _keys[d.file] ??= await uploader.upload(UploadPurpose.guideKyc, d.file);
    }
    await api.post('/me/tourguide-profile/verification', body: {
      'documents': [
        for (final d in documents) {'type': d.type, 'file_key': _keys[d.file]},
      ],
      'bank_account': _bank.json,
    });
    if (!mounted) return;
    _reload(ref);
    showMessage(context, 'Dokumen terkirim. Tunggu verifikasi admin.');
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.s, children: [
          const Text('Unggah KTP atau paspor (wajib), lalu isi rekening pencairan. JPG, PNG, WebP, atau PDF.'),
          for (final d in _documents)
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                title: Text(d.file.name, overflow: TextOverflow.ellipsis),
                subtitle: Text(_documentTypes[d.type]!),
                trailing: IconButton(
                  tooltip: 'Hapus ${d.file.name}',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() => _documents.remove(d)),
                ),
              ),
            ),
          for (final MapEntry(:key, :value) in _documentTypes.entries)
            BusyButton(
              label: 'Tambah $value',
              secondary: true,
              onPressed: _documents.length >= maxKycDocuments ? null : () => _add(key),
            ),
          if (_missingId)
            Text('Lampirkan minimal satu KTP atau paspor.',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ..._bank.fields,
          BusyButton(label: 'Ajukan verifikasi', onPressed: _submit),
        ]),
      );
}
