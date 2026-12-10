import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../account/shared.dart';
import 'data.dart';

const sourceNotes = {
  'default_checklist': 'Daftar umum, bukan data resmi untuk rute ini. Cek ke sumber resmi.',
  'official_visa_data': 'Berdasarkan data visa resmi.',
};

class ChecklistScreen extends ConsumerWidget {
  const ChecklistScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The checklist has no `verified_by`, so a "verified" item needs the list to
    // tell a self confirmation from an admin review.
    final documents = {for (final d in ref.watch(documentsProvider).value ?? <TravelDocument>[]) d.id: d};
    return FeaturePage(
      title: 'Checklist dokumen',
      child: AsyncView(
        value: ref.watch(checklistProvider(tripId)),
        onRetry: () => ref.invalidate(checklistProvider(tripId)),
        builder: (checklist) {
          final items = (checklist['items'] as List? ?? const []).cast<Map<String, dynamic>>();
          if (items.isEmpty) {
            return const EmptyState(icon: Icons.checklist_rounded, message: 'Belum ada daftar dokumen');
          }
          final note = sourceNotes[checklist['source']];
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Section(
                  title: '${checklist['completed_count'] ?? 0}/${checklist['total_count'] ?? items.length} lengkap',
                  children: [?(note == null ? null : Text(note))],
                ),
                for (final item in items) _item(context, item, documents[item['document_id']]),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _item(BuildContext context, Map<String, dynamic> item, TravelDocument? doc) {
    final type = (item['type'] as String?) ?? 'other';
    final status = (item['status'] as String?) ?? 'missing';
    final id = item['document_id'] as String?;
    final complete = item['complete'] == true;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(complete ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded),
            title: Text(typeLabel(type)),
            subtitle: Text(doc?.label ?? statusLabel(status, null)),
            trailing: id == null ? null : const Icon(Icons.chevron_right_rounded),
            onTap: id == null ? null : () => context.push('/t/documents/$id'),
          ),
          if (!complete)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.m, 0, AppSpace.m, AppSpace.m),
              child: UploadButton(label: 'Unggah', type: type, tripId: tripId),
            ),
        ],
      ),
    );
  }
}
