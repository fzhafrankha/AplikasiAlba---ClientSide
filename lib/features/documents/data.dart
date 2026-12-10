import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/upload.dart';
import '../../core/widgets.dart';
import '../account/shared.dart';
import '../auth/auth.dart';

/// Order of the type picker. A type the server adds later shows as its wire name.
const documentTypes = {
  'passport': 'Paspor',
  'visa': 'Visa',
  'flight_ticket': 'Tiket pesawat',
  'hotel_booking': 'Pemesanan hotel',
  'travel_insurance': 'Asuransi perjalanan',
  'identity_card': 'Kartu identitas',
  'photo': 'Pas foto',
  'bank_statement': 'Rekening koran',
  'other': 'Lainnya',
};

String typeLabel(String type) => documentTypes[type] ?? type;

/// The backend says `verified` for both a traveller's own confirmation and an
/// admin review, so the two must read differently.
String statusLabel(String status, String? verifiedBy) => switch (status) {
      'verified' => switch (verifiedBy) {
          'traveller' => 'Dikonfirmasi sendiri',
          'admin' => 'Diverifikasi admin',
          _ => 'Sudah dikonfirmasi',
        },
      'uploaded' => 'Diunggah',
      'rejected' => 'Ditolak',
      'missing' => 'Belum ada',
      _ => status,
    };

class TravelDocument {
  TravelDocument.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        type = (j['type'] as String?) ?? 'other',
        contentType = (j['content_type'] as String?) ?? '',
        status = (j['status'] as String?) ?? 'uploaded',
        verifiedBy = j['verified_by'] as String?,
        rejectionReason = j['rejection_reason'] as String?,
        ocr = j['ocr_extracted_data'] as Map<String, dynamic>?,
        // A decimal string here, a number in the analyze response.
        confidence = double.tryParse('${j['ocr_confidence']}'),
        disclaimer = j['disclaimer'] as String?,
        fileUrl = j['file_url'] as String?,
        createdAt = DateTime.tryParse('${j['created_at']}')?.toLocal();

  final String id;
  final String type;
  final String contentType;
  final String status;
  final String? verifiedBy;
  final String? rejectionReason;
  final Map<String, dynamic>? ocr;
  final double? confidence;
  final String? disclaimer;

  /// Presigned, expires ten minutes after [loadedAt]. Never log it.
  final String? fileUrl;
  final DateTime? createdAt;
  final DateTime loadedAt = DateTime.now();

  String get label => statusLabel(status, verifiedBy);
}

final documentsProvider = FutureProvider.autoDispose<List<TravelDocument>>((ref) async {
  final data = await ref.watch(apiClientProvider).get('/documents') as List;
  return [for (final d in data) TravelDocument.fromJson(d as Map<String, dynamic>)];
});

final documentProvider = FutureProvider.autoDispose.family<TravelDocument, String>((ref, id) async =>
    TravelDocument.fromJson(await ref.watch(apiClientProvider).get('/documents/$id') as Map<String, dynamic>));

final checklistProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, tripId) async =>
    await ref.watch(apiClientProvider).get('/trips/$tripId/documents/checklist') as Map<String, dynamic>);

/// Picks a file, stores it and registers it. Asks for the type when [type] is null.
class UploadButton extends ConsumerStatefulWidget {
  const UploadButton({super.key, required this.label, this.type, this.tripId});

  final String label;
  final String? type;
  final String? tripId;

  @override
  ConsumerState<UploadButton> createState() => _UploadButtonState();
}

class _UploadButtonState extends ConsumerState<UploadButton> {
  bool _busy = false;

  Future<void> _upload() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final type = widget.type ??
          await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('Jenis dokumen'),
              children: [
                for (final entry in documentTypes.entries)
                  SimpleDialogOption(onPressed: () => Navigator.pop(context, entry.key), child: Text(entry.value)),
              ],
            ),
          );
      if (type == null || !mounted) return;
      final file = await ref.read(pickFileProvider)(UploadPurpose.document);
      if (file == null || !mounted) return;
      final api = ref.read(apiClientProvider);
      final key = await ref.read(uploaderProvider).upload(UploadPurpose.document, file);
      await api.post('/documents', body: {'type': type, 'file_key': key, 'trip_id': ?widget.tripId});
      if (!mounted) return;
      showMessage(context, '${typeLabel(type)} terunggah.');
      ref.invalidate(documentsProvider);
      ref.invalidate(checklistProvider);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      FilledButton.tonal(onPressed: _busy ? null : _upload, child: Text(_busy ? 'Mengunggah…' : widget.label));
}
