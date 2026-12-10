import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../account/account_screen.dart' show meProvider;
import '../account/shared.dart';
import '../auth/auth.dart';
import 'data.dart';

/// The presigned file URL lives ten minutes: ask for a new one before that.
const _fileLinkFresh = Duration(minutes: 8);

/// Fields of an OCR result that are shown. Free-text `notes` is left out because
/// it can repeat a document number unmasked.
const _ocrLabels = {
  'full_name': 'Nama lengkap',
  'document_number': 'Nomor dokumen',
  'passport_number': 'Nomor paspor',
  'nationality': 'Kewarganegaraan',
  'date_of_birth': 'Tanggal lahir',
  'issue_date': 'Tanggal terbit',
  'expiration_date': 'Berlaku sampai',
  'issuing_country': 'Negara penerbit',
  'travel_date': 'Tanggal perjalanan',
};
const _ocrSecret = {'document_number', 'passport_number'};
final _passportNumber = RegExp(r'^[A-Za-z0-9]{5,20}$');

class DocumentDetailScreen extends ConsumerStatefulWidget {
  const DocumentDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<DocumentDetailScreen> createState() => _DetailState();
}

class _DetailState extends ConsumerState<DocumentDetailScreen> {
  bool _busy = false;

  /// Last analyze response; the suggestion and `type_matches` are not stored.
  Map<String, dynamic>? _analysis;

  String get _path => '/documents/${widget.id}';

  Future<void> _run(Future<void> Function(ApiClient api) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(ref.read(apiClientProvider));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reload() {
    ref.invalidate(documentProvider(widget.id));
    ref.invalidate(documentsProvider);
    ref.invalidate(checklistProvider);
  }

  void _open(TravelDocument doc) => _run((_) async {
        var url = doc.fileUrl;
        if (DateTime.now().difference(doc.loadedAt) > _fileLinkFresh) {
          url = (await ref.refresh(documentProvider(widget.id).future)).fileUrl;
        }
        if (url != null && mounted) await openExternal(context, ref, url);
      });

  void _analyze() => _run((api) async {
        final result = await api.post('$_path/analyze') as Map<String, dynamic>;
        if (!mounted) return;
        setState(() => _analysis = result);
        _reload();
      });

  void _confirm() => _run((api) async {
        final yes = await confirmDialog(context,
            title: 'Konfirmasi dokumen?',
            message: 'Kamu menyatakan data dokumen ini benar. Statusnya "dikonfirmasi sendiri", '
                'bukan diverifikasi admin.',
            action: 'Ya, sudah benar');
        if (!yes || !mounted) return;
        await api.patch(_path, body: {'confirmed': true});
        if (mounted) _reload();
      });

  void _delete() => _run((api) async {
        final yes = await confirmDialog(context,
            title: 'Hapus dokumen?',
            message: 'File dan datanya dihapus dan nggak bisa dikembalikan.',
            action: 'Hapus');
        if (!yes || !mounted) return;
        await api.delete(_path);
        if (!mounted) return;
        ref.invalidate(documentsProvider);
        ref.invalidate(checklistProvider);
        showMessage(context, 'Dokumen dihapus.');
        context.canPop() ? context.pop() : context.go('/t/documents');
      });

  /// OCR only suggests; the traveller sees the values and decides.
  void _applyToProfile(Map<String, dynamic> suggestion) => _run((api) async {
        final number = '${suggestion['passport_number'] ?? ''}'.replaceAll(' ', '');
        final expiry = parseDate(suggestion['expiration_date']);
        final nationality = suggestion['nationality'];
        String? country;
        if (nationality != null) {
          final countries = await ref.read(countriesProvider.future);
          country = countries.where((c) => c.iso3 == nationality).firstOrNull?.id;
        }
        if (!mounted) return;
        final body = {
          if (_passportNumber.hasMatch(number)) 'passport_number': number.toUpperCase(),
          if (expiry != null) 'passport_expiration_date': apiDate(expiry),
          'passport_country_id': ?country,
        };
        if (body.isEmpty) return showMessage(context, 'Hasilnya belum bisa dipakai. Isi manual di halaman Paspor.');
        final yes = await confirmDialog(context,
            title: 'Perbarui profil paspor?',
            message: [
              if (body.containsKey('passport_number')) 'Nomor paspor: ${maskNumber(number)}',
              if (expiry != null) 'Berlaku sampai: ${formatDate(expiry)}',
              if (country != null) 'Negara paspor: $nationality',
              'Cocokkan dulu dengan paspor aslimu.',
            ].join('\n'),
            action: 'Simpan ke profil');
        if (!yes || !mounted) return;
        await api.patch('/me/traveller-profile', body: body);
        if (!mounted) return;
        ref.invalidate(meProvider);
        showMessage(context, 'Profil paspor diperbarui.');
      });

  @override
  Widget build(BuildContext context) => FeaturePage(
        title: 'Detail dokumen',
        child: AsyncView(
          value: ref.watch(documentProvider(widget.id)),
          onRetry: () => ref.invalidate(documentProvider(widget.id)),
          builder: _body,
        ),
      );

  Widget _body(TravelDocument doc) {
    final analysis = _analysis;
    final ocr = (analysis?['ocr_extracted_data'] as Map<String, dynamic>?) ?? doc.ocr;
    final suggestion = analysis?['suggested_profile_update'] as Map<String, dynamic>?;
    final confidence = double.tryParse('${analysis?['ocr_confidence']}') ?? doc.confidence;
    final disclaimer = (analysis?['disclaimer'] as String?) ?? doc.disclaimer;
    final image = doc.contentType.startsWith('image/');
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Section(
            title: typeLabel(doc.type),
            children: [
              Info('Status', doc.label),
              if (doc.createdAt != null) Info('Diunggah', formatDateTime(doc.createdAt!)),
              if (doc.rejectionReason != null) Info('Alasan ditolak', doc.rejectionReason!),
              if (doc.fileUrl != null)
                OutlinedButton(onPressed: _busy ? null : () => _open(doc), child: const Text('Lihat file')),
              if (doc.status != 'rejected' && doc.status != 'verified')
                FilledButton(
                    onPressed: _busy ? null : _confirm, child: const Text('Konfirmasi data sudah benar')),
              if (doc.status == 'rejected') const Text('Unggah ulang dokumen yang benar.'),
            ],
          ),
          if (image || ocr != null)
            Section(
              title: 'Pembacaan otomatis',
              children: [
                if (analysis?['type_matches'] == false)
                  Text('Isi gambar tidak cocok dengan jenis ${typeLabel(doc.type)}. Cek lagi filenya.',
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                if (ocr != null)
                  for (final entry in _ocrLabels.entries)
                    if ('${ocr[entry.key] ?? ''}'.isNotEmpty)
                      Info(
                          entry.value,
                          _ocrSecret.contains(entry.key)
                              ? maskNumber('${ocr[entry.key]}')
                              : '${ocr[entry.key]}'),
                if (ocr != null && confidence != null)
                  Info('Tingkat keyakinan', '${(confidence * 100).round()}%'),
                if (disclaimer != null) Text(disclaimer, style: Theme.of(context).textTheme.bodySmall),
                if (suggestion != null)
                  OutlinedButton(
                      onPressed: _busy ? null : () => _applyToProfile(suggestion),
                      child: const Text('Pakai untuk profil paspor')),
                if (image)
                  FilledButton.tonal(
                      onPressed: _busy ? null : _analyze, child: const Text('Baca otomatis (OCR)')),
              ],
            ),
          TextButton(
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Hapus dokumen'),
          ),
        ],
      ),
    );
  }
}
