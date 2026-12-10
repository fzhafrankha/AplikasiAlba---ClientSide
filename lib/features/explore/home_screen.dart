import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/realtime.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

const _tripStatus = {'planning': 'Direncanakan', 'upcoming': 'Akan datang', 'ongoing': 'Sedang berjalan'};

class TravellerHomeScreen extends ConsumerWidget {
  const TravellerHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = homeProvider(currentUserId(ref));
    ref.listen(realtimeEventsProvider, (_, next) {
      // Events can be lost while away, so a reconnect refetches too.
      if (const {'notification:new', 'connected'}.contains(next.value?.event)) ref.invalidate(provider);
    });
    // Anything done on the opened page (reading notifications, a new document) shows on return.
    Future<void> open(String path) async {
      await context.push(path);
      if (context.mounted) ref.invalidate(provider);
    }

    return RefreshIndicator(
      onRefresh: () => ref.refresh(provider.future),
      child: AsyncView(
        value: ref.watch(provider),
        onRetry: () => ref.invalidate(provider),
        builder: (home) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpace.m),
          children: [
            Row(
              children: [
                Expanded(child: Text('Beranda', style: Theme.of(context).textTheme.headlineMedium)),
                IconButton(
                  tooltip: 'Notifikasi',
                  onPressed: () => open('/t/notifications'),
                  icon: Badge(
                    isLabelVisible: home.unread > 0,
                    label: Text('${home.unread}'),
                    child: const Icon(Icons.notifications_rounded),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              children: [
                // Trips is a tab of its own; the rest are pages on top.
                _action(Icons.luggage_rounded, 'Trip', () => context.go('/t/trips')),
                _action(Icons.confirmation_number_rounded, 'Booking', () => open('/t/bookings')),
                _action(Icons.folder_rounded, 'Dokumen', () => open('/t/documents')),
                _action(Icons.badge_rounded, 'Visa', () => open('/t/visa')),
                _action(Icons.hiking_rounded, 'Cari pemandu', () => open('/t/guides')),
              ],
            ),
            if (home.trip case final trip?)
              Section(title: 'Trip terdekat', children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    onTap: () => open('/t/trips/${trip.id}'),
                    leading: const Icon(Icons.flight_takeoff_rounded),
                    title: Text(trip.title),
                    subtitle: Text([
                      if (trip.place.isNotEmpty) trip.place,
                      if (trip.start != null && trip.end != null)
                        '${formatDate(trip.start!)} – ${formatDate(trip.end!)}',
                      if (trip.status != null) _tripStatus[trip.status] ?? trip.status!,
                    ].join('\n')),
                  ),
                ),
              ]),
            if (home.documents case final documents?)
              Section(title: 'Dokumen perjalanan', children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    onTap: () =>
                        open(home.trip == null ? '/t/documents' : '/t/checklist/${home.trip!.id}'),
                    leading: Icon(documents.total > 0 && documents.done >= documents.total
                        ? Icons.check_circle_rounded
                        : Icons.pending_actions_rounded),
                    title: Text(documents.total == 0
                        ? 'Belum ada persyaratan'
                        : '${documents.done}/${documents.total} lengkap'),
                    subtitle: const Text('Lihat daftar dokumen'),
                  ),
                ),
              ]),
            if (home.visa case final visa?)
              Section(title: 'Visa', children: [VisaCard(visa, onTap: () => open('/t/visa'))]),
            if (home.destinations.isNotEmpty)
              Section(title: 'Destinasi untukmu', children: [
                CardGrid(children: [for (final d in home.destinations) DestinationCard(d)]),
              ]),
            if (home.guides.isNotEmpty)
              Section(title: 'Pemandu rekomendasi', children: [
                CardGrid(children: [for (final g in home.guides) GuideCard(g)]),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onPressed) =>
      ActionChip(avatar: Icon(icon), label: Text(label), onPressed: onPressed);
}
