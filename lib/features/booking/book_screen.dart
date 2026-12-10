import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

class BookScreen extends ConsumerStatefulWidget {
  const BookScreen({super.key, required this.scheduleId});

  final String scheduleId;

  @override
  ConsumerState<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends ConsumerState<BookScreen> {
  int _count = 1;
  String? _tripId;
  bool _busy = false;
  ApiException? _error;

  Future<void> _book(int count) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await ref.read(apiClientProvider).post('/bookings', body: {
        'tour_schedule_id': widget.scheduleId,
        'participant_count': count,
        'trip_id': ?_tripId,
      });
      if (!mounted) return;
      final booking = data is Map ? data['booking'] : null;
      final id = booking is Map ? booking['id'] : null;
      context.pushReplacement(id is String ? '/t/bookings/$id' : '/t/bookings');
    } on ApiException catch (e) {
      if (!mounted) return;
      // Seats may have changed since the page was loaded.
      ref.invalidate(scheduleProvider(widget.scheduleId));
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => BookingPage(
        title: 'Pesan tour',
        child: AsyncView(
          value: ref.watch(scheduleProvider(widget.scheduleId)),
          onRetry: () => ref.invalidate(scheduleProvider(widget.scheduleId)),
          builder: _form,
        ),
      );

  Widget _form(Schedule schedule) {
    final session = ref.watch(sessionProvider);
    final unverified = session is SignedIn && !session.user.emailVerified;
    final seats = min(schedule.remaining, maxParticipants);
    final bookable = schedule.status == 'published' && seats > 0;
    final count = min(_count, max(seats, 1));
    final trips = schedule.date.isEmpty ? null : ref.watch(tripOptionsProvider(schedule.date)).value;
    final error = _error;
    final code = error?.code;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: schedule.title,
          children: [
            InfoRow('Destinasi', schedule.destination),
            InfoRow('Guide', schedule.guideName),
            InfoRow('Waktu', schedule.when),
            InfoRow('Titik kumpul', schedule.meetingPoint),
          ],
        ),
        if (!bookable)
          Section(children: [
            Text(schedule.remaining <= 0 || schedule.status == 'full'
                ? 'Jadwal ini sudah penuh.'
                : 'Jadwal ini sudah nggak bisa dipesan.'),
          ])
        else ...[
          Section(
            title: 'Ringkasan pesanan',
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Jumlah peserta')),
                  IconButton(
                    tooltip: 'Kurangi peserta',
                    onPressed: _busy || count <= 1 ? null : () => setState(() => _count = count - 1),
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  Text('$count', style: Theme.of(context).textTheme.titleLarge),
                  IconButton(
                    tooltip: 'Tambah peserta',
                    onPressed: _busy || count >= seats ? null : () => setState(() => _count = count + 1),
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
                ],
              ),
              Text('Sisa ${schedule.remaining} kursi', style: Theme.of(context).textTheme.bodySmall),
              InfoRow('Harga per orang', money(schedule.price, schedule.currency)),
              InfoRow('Peserta', '$count orang'),
              const Text('Total dihitung server saat booking dibuat. Bayarnya lewat transfer bank.'),
              if (trips != null && trips.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue: _tripId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Masukkan ke trip (opsional)'),
                  items: [
                    const DropdownMenuItem(child: Text('Tanpa trip')),
                    for (final t in trips)
                      DropdownMenuItem(value: t.id, child: Text(t.title, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: _busy ? null : (id) => _tripId = id,
                ),
            ],
          ),
          if (unverified || code == 'EMAIL_NOT_VERIFIED')
            Section(children: [
              const Text('Verifikasi email dulu sebelum booking.'),
              FilledButton.tonal(
                onPressed: () => context.go(
                    Uri(path: '/verify-email', queryParameters: {'from': '/t/book/${widget.scheduleId}'}).toString()),
                child: const Text('Verifikasi email'),
              ),
            ]),
          if (error != null && code != 'EMAIL_NOT_VERIFIED')
            Section(
              color: Theme.of(context).colorScheme.errorContainer,
              children: [
                Text(bookingErrorText(error)),
                if (code == 'DUPLICATE_BOOKING' || outcomeUnknown(error)) ...[
                  if (outcomeUnknown(error)) const Text('Cek daftar booking dulu sebelum memesan lagi.'),
                  FilledButton.tonal(
                    onPressed: () => context.push('/t/bookings'),
                    child: const Text('Lihat booking saya'),
                  ),
                ],
              ],
            ),
          const SizedBox(height: AppSpace.s),
          FilledButton(
            onPressed: _busy || unverified ? null : () => _book(count),
            child: Text(_busy ? 'Memesan…' : 'Pesan sekarang'),
          ),
        ],
      ],
    );
  }
}
