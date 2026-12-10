import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

class GuideHomeScreen extends ConsumerWidget {
  const GuideHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The tab stays alive, so reload after coming back from a page.
    Future<void> open(String path) async {
      await context.push(path);
      if (context.mounted) ref.invalidate(dashboardProvider);
    }

    return AsyncView(
      value: ref.watch(dashboardProvider),
      onRetry: () => ref.invalidate(dashboardProvider),
      builder: (data) {
        final account = map(data['profile']);
        final status = GuideProfile.fromJson(map(account['profile'])).status;
        // The server's upcoming list keeps cancelled tours.
        final schedules = [
          for (final j in maps(data['upcoming_schedules']))
            if (j['status'] != 'cancelled') Schedule.fromJson(j)
        ];
        final bookings = maps(data['recent_bookings']);
        final unread = (data['unread_notifications'] as num?)?.toInt() ?? 0;
        return RefreshIndicator(
          onRefresh: () => ref.refresh(dashboardProvider.future),
          child: Scroll(children: [
            Row(children: [
              Expanded(child: SectionTitle('Halo, ${text(account['name'])}')),
              IconButton(
                tooltip: 'Muat ulang',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => ref.invalidate(dashboardProvider),
              ),
            ]),
            if (status != 'verified')
              Notice('${label(verificationLabels, status)}. Lengkapi di profil pemandu untuk menerbitkan jadwal.',
                  icon: Icons.verified_user_outlined),
            CardGrid(children: [
              OutlinedButton.icon(
                onPressed: () => open('/g/guide-profile'),
                icon: const Icon(Icons.badge_outlined),
                label: const Text('Profil pemandu'),
              ),
              OutlinedButton.icon(
                onPressed: () => open('/g/earnings'),
                icon: const Icon(Icons.savings_outlined),
                label: const Text('Pendapatan'),
              ),
              OutlinedButton.icon(
                onPressed: () => open('/g/notifications'),
                icon: const Icon(Icons.notifications_outlined),
                label: Text(unread > 0 ? 'Notifikasi ($unread)' : 'Notifikasi'),
              ),
            ]),
            const SectionTitle('Jadwal mendatang'),
            if (schedules.isEmpty)
              const Notice('Belum ada jadwal mendatang.', icon: Icons.event_outlined)
            else
              CardGrid(children: [
                for (final s in schedules) ScheduleCard(schedule: s, onTap: () => open('/g/schedules/${s.id}')),
              ]),
            const SectionTitle('Booking terbaru'),
            if (bookings.isEmpty)
              const Notice('Belum ada booking.', icon: Icons.confirmation_number_outlined)
            else
              CardGrid(children: [
                for (final b in bookings)
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      onTap: () => open('/g/bookings/${text(b['id'])}'),
                      title: Text(
                        '${map(b['traveller'])['name'] ?? 'Traveller'} · ${b['participant_count'] ?? '-'} orang',
                      ),
                      subtitle: Text([
                        label(bookingStatusLabels, b['status']),
                        if (map(b['schedule'])['title'] case final String title) title,
                        formatMoney(text(b['total_price']), text(b['currency'])),
                      ].join('\n')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                    ),
                  ),
              ]),
            const SectionTitle('Pendapatan'),
            EarningsCards(summary: maps(data['earnings'])),
          ]),
        );
      },
    );
  }
}
