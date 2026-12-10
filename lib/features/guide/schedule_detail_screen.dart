import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

class ScheduleDetailScreen extends ConsumerWidget {
  const ScheduleDetailScreen({super.key, required this.id});

  final String id;

  void _reload(WidgetRef ref) {
    ref.invalidate(scheduleProvider(id));
    ref.invalidate(participantsProvider(id));
    ref.invalidate(schedulesProvider);
    ref.invalidate(dashboardProvider);
  }

  /// Reloads after success and after a refusal: the server's state may have moved.
  Future<void> _act(WidgetRef ref, Future<Object?> Function(ApiClient api) request) async {
    try {
      await request(ref.read(apiClientProvider));
    } finally {
      if (ref.context.mounted) _reload(ref);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => GuidePage(
        title: 'Detail jadwal',
        child: AsyncView(
          value: ref.watch(scheduleProvider(id)),
          onRetry: () => ref.invalidate(scheduleProvider(id)),
          builder: (s) => _body(context, ref, s),
        ),
      );

  Widget _body(BuildContext context, WidgetRef ref, Schedule s) {
    final profile = ref.watch(guideProfileProvider);
    // If the profile cannot be loaded, the server still refuses an unverified guide.
    final mayPublish = profile.value?.verified ?? profile.hasError;
    final open = s.status == 'published' || s.status == 'full';
    final closed = s.status == 'cancelled' || s.status == 'completed';
    return Scroll(children: [
      SectionTitle(s.title),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.s, children: [
            Text('Status: ${label(scheduleStatusLabels, s.status)}'),
            if (s.cancelledReason.isNotEmpty) Text('Alasan batal: ${s.cancelledReason}'),
            Text('Destinasi: ${s.destinationName}'),
            Text(scheduleTime(s)),
            Text('${formatMoney(s.price, s.currency)} per orang'),
            Text('${s.bookedCount} dari ${s.capacity} kursi terisi'),
            if (s.category.isNotEmpty) Text('Kategori: ${s.category}'),
            if (s.meetingPoint.isNotEmpty) Text('Titik temu: ${s.meetingPoint}'),
            if (s.lat.isNotEmpty && s.lng.isNotEmpty)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.https('www.google.com', '/maps/dir/', {
                  'api': '1',
                  'destination': '${s.lat},${s.lng}',
                })),
                icon: const Icon(Icons.map_outlined),
                label: const Text('Buka rute'),
              ),
            if (s.description.isNotEmpty) Text(s.description),
          ]),
        ),
      ),
      if (!closed)
        BusyButton(
          label: 'Ubah jadwal',
          secondary: true,
          onPressed: () async {
            await context.push('/g/schedules/$id/edit');
            if (context.mounted) _reload(ref);
          },
        ),
      if (s.status == 'draft') ...[
        if (profile.value?.verified == false) const Notice('Jadwal bisa diterbitkan setelah akunmu terverifikasi.'),
        BusyButton(
          label: 'Publikasikan',
          onPressed: mayPublish ? () => _act(ref, (api) => api.post('/tour-schedules/$id/publish')) : null,
        ),
      ],
      if (open)
        BusyButton(
          label: 'Batalkan jadwal',
          secondary: true,
          onPressed: () async {
            final reason = await showDialog<String>(context: context, builder: (_) => const _CancelDialog());
            if (reason == null || !context.mounted) return;
            await _act(ref, (api) => api.post('/tour-schedules/$id/cancel', body: {'reason': reason}));
          },
        ),
      if (s.status != 'completed')
        BusyButton(
          label: 'Hapus jadwal',
          secondary: true,
          onPressed: () => _delete(context, ref),
        ),
      const SectionTitle('Peserta terdaftar'),
      _participants(context, ref),
    ]);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus jadwal?'),
        content: const Text('Jadwal yang dihapus tidak bisa dikembalikan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kembali')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ya, hapus')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(apiClientProvider).delete('/tour-schedules/$id');
    if (!context.mounted) return;
    ref.invalidate(schedulesProvider);
    ref.invalidate(dashboardProvider);
    context.canPop() ? context.pop() : context.go('/g/schedules');
  }

  Widget _participants(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(participantsProvider(id)),
        onRetry: () => ref.invalidate(participantsProvider(id)),
        builder: (data) {
          final bookings = maps(data['bookings']);
          if (bookings.isEmpty) return const Notice('Belum ada peserta.', icon: Icons.group_outlined);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpace.s, children: [
            Text('Total ${data['total_people'] ?? '-'} orang, belum termasuk yang menunggu verifikasi.'),
            for (final b in bookings)
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  onTap: () => context.push('/g/bookings/${text(b['booking_id'])}'),
                  title: Text('${b['traveller_display_name'] ?? 'Traveller'} · ${b['participant_count'] ?? '-'} orang'),
                  subtitle: Text(label(bookingStatusLabels, b['status'])),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
          ]);
        },
      );
}

class _CancelDialog extends StatefulWidget {
  const _CancelDialog();

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Batalkan jadwal?'),
        scrollable: true,
        content: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, spacing: AppSpace.m, children: [
            const Text('Semua booking aktif dibatalkan dan travellernya dapat refund 100%.'),
            TextFormField(
              controller: _reason,
              maxLength: 255,
              decoration: const InputDecoration(labelText: 'Alasan pembatalan'),
              validator: (v) => (v ?? '').trim().length < 3 ? 'Isi 3 sampai 255 karakter' : null,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kembali')),
          TextButton(
            onPressed: () {
              if (_form.currentState!.validate()) Navigator.pop(context, _reason.text.trim());
            },
            child: const Text('Ya, batalkan'),
          ),
        ],
      );
}
