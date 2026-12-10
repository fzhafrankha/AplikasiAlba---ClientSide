import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../account/shared.dart';
import 'data.dart';

class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => FeaturePage(
        title: 'Dokumen perjalanan',
        child: AsyncView(
          value: ref.watch(documentsProvider),
          onRetry: () => ref.invalidate(documentsProvider),
          builder: (documents) => documents.isEmpty
              ? const EmptyState(
                  icon: Icons.folder_open_rounded,
                  message: 'Belum ada dokumen',
                  action: UploadButton(label: 'Unggah dokumen'),
                )
              : RefreshIndicator(
                  onRefresh: () => ref.refresh(documentsProvider.future),
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpace.m),
                    children: [
                      const UploadButton(label: 'Unggah dokumen'),
                      const SizedBox(height: AppSpace.m),
                      for (final d in documents)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.description_rounded),
                            title: Text(typeLabel(d.type)),
                            subtitle: Text([
                              d.label,
                              if (d.createdAt != null) formatDate(d.createdAt!),
                              ?d.rejectionReason,
                            ].join(' · ')),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/t/documents/${d.id}'),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      );
}
