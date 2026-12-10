import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/realtime.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

void _refresh(WidgetRef ref, String id) {
  ref.invalidate(bookingProvider(id));
  ref.invalidate(instructionsProvider(id));
  ref.invalidate(proofsProvider(id));
  ref.invalidate(refundsProvider(id));
}

/// Admin decisions arrive as notifications; events can be lost while away.
void _refreshOnEvents(WidgetRef ref, String id) => ref.listen(realtimeEventsProvider, (_, next) {
      final event = next.value?.event;
      if (event == 'connected' || event == 'notification:new') _refresh(ref, id);
    });

Widget _page(WidgetRef ref, String id, Widget Function(Booking) builder) => BookingPage(
      title: 'Detail booking',
      actions: [
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: () => _refresh(ref, id),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: AsyncView(
        value: ref.watch(bookingProvider(id)),
        onRetry: () => _refresh(ref, id),
        builder: builder,
      ),
    );

List<Widget> _facts(Booking b) => [
      InfoRow('Waktu', b.schedule.when),
      InfoRow('Titik kumpul', b.schedule.meetingPoint),
      InfoRow('Peserta', b.participants > 0 ? '${b.participants} orang' : ''),
      InfoRow('Harga per orang', b.unitPrice.isEmpty ? '' : money(b.unitPrice, b.currency)),
      InfoRow('Total', b.totalPrice.isEmpty ? '' : money(b.totalPrice, b.currency)),
      InfoRow('Alasan batal', b.cancelledReason),
    ];

class TravellerBookingScreen extends ConsumerWidget {
  const TravellerBookingScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _refreshOnEvents(ref, id);
    return _page(ref, id, (b) => _body(context, ref, b));
  }

  Widget _body(BuildContext context, WidgetRef ref, Booking b) {
    Future<void> open(String path) async {
      await context.push(path);
      if (context.mounted) _refresh(ref, id);
    }

    final preview = b.refundPreview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: b.title,
          children: [
            StatusChips(b),
            InfoRow('Guide', b.schedule.guideName),
            ..._facts(b),
            if (b.status == 'pending' && b.payBefore != null) Text(payBeforeText(b.payBefore!)),
          ],
        ),
        if (b.status == 'awaiting_verification')
          const Section(children: [
            Text('Bukti transfer sudah dikirim. Menunggu verifikasi admin; kamu akan dapat notifikasi.'),
          ]),
        if (b.status == 'pending') _Payment(id: id, onUpload: () => open('/t/bookings/$id/pay')),
        _Proofs(id: id),
        _Refunds(id: id, onAccount: () => open('/t/bookings/$id/refund-account')),
        if (const {'pending', 'awaiting_verification', 'paid', 'confirmed'}.contains(b.status)) _Policy(id: id),
        if (preview != null)
          Section(children: [
            InfoRow('Perkiraan refund kalau dibatalkan sekarang',
                '${money(preview.amount, b.currency)} (${preview.percent}%)'),
          ]),
        if (b.canReview) _ReviewForm(id: id),
        if (b.status != 'failed' && b.schedule.id.isNotEmpty) ...[
          OutlinedButton.icon(
            onPressed: () => context.push('/t/chats/booking/$id'),
            icon: const Icon(Icons.chat_bubble_rounded),
            label: const Text('Chat guide'),
          ),
          const SizedBox(height: AppSpace.s),
        ],
        if (b.cancellable)
          TextButton(
            onPressed: () => open('/t/bookings/$id/cancel'),
            child: const Text('Batalkan booking'),
          ),
      ],
    );
  }
}

/// A part of the page with its own request; a failure here keeps the rest usable.
Widget _part<T>(AsyncValue<T> value, VoidCallback onRetry, Widget Function(T) builder) => value.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: builder,
      loading: () => const Padding(padding: EdgeInsets.all(AppSpace.m), child: Center(child: CircularProgressIndicator())),
      error: (e, _) => Section(children: [
        Text(bookingErrorText(e)),
        TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
      ]),
    );

class _Payment extends ConsumerWidget {
  const _Payment({required this.id, required this.onUpload});

  final String id;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _part(
        ref.watch(instructionsProvider(id)),
        () => ref.invalidate(instructionsProvider(id)),
        (info) {
          final latest = info.latest;
          return Section(
            title: 'Cara bayar',
            children: [
              if (latest != null && latest.status == 'rejected')
                Text('Bukti sebelumnya ditolak: ${latest.reviewNote}',
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              InfoRow('Transfer sebesar', money(info.amount, info.currency)),
              for (final a in info.accounts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${a.bank} ${a.number}'),
                  subtitle: Text(['a.n. ${a.holder}', if (a.notes.isNotEmpty) a.notes].join('\n')),
                  trailing: IconButton(
                    tooltip: 'Salin nomor rekening',
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: a.number));
                      showMessage(context, 'Nomor rekening disalin.');
                    },
                  ),
                ),
              for (var i = 0; i < info.steps.length; i++) Text('${i + 1}. ${info.steps[i]}'),
              if (info.accounts.isEmpty)
                const Text('Belum ada rekening tujuan untuk mata uang ini. Hubungi admin lewat chat bantuan.')
              else
                FilledButton(onPressed: onUpload, child: const Text('Unggah bukti transfer')),
            ],
          );
        },
      );
}

class _Proofs extends ConsumerWidget {
  const _Proofs({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _part(
        ref.watch(proofsProvider(id)),
        () => ref.invalidate(proofsProvider(id)),
        (proofs) => proofs.isEmpty
            ? const SizedBox.shrink()
            : Section(
                title: 'Riwayat bukti transfer',
                children: [
                  for (final p in proofs) ...[
                    InfoRow(p.submittedAt == null ? 'Bukti' : formatDateTime(p.submittedAt!.toLocal()),
                        proofStatusLabel(p.status)),
                    InfoRow('Nominal', money(p.transferred, p.currency)),
                    InfoRow('Pengirim', [p.senderName, p.senderBank].where((s) => s.isNotEmpty).join(' · ')),
                    InfoRow('Catatan admin', p.reviewNote),
                    if (p.proofUrl.isNotEmpty)
                      TextButton(onPressed: () => openFile(context, p.proofUrl), child: const Text('Lihat bukti')),
                  ],
                ],
              ),
      );
}

class _Refunds extends ConsumerWidget {
  const _Refunds({required this.id, required this.onAccount});

  final String id;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _part(
        ref.watch(refundsProvider(id)),
        () => ref.invalidate(refundsProvider(id)),
        (refunds) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final r in refunds) RefundCard(refund: r, title: 'Refund', onAccount: onAccount)],
        ),
      );
}

class _Policy extends ConsumerWidget {
  const _Policy({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Informational: nothing is shown when it cannot be read.
    final tiers = ref.watch(refundPolicyProvider(id)).value ?? const [];
    if (tiers.isEmpty) return const SizedBox.shrink();
    return Section(
      title: 'Kebijakan refund',
      children: [
        for (final t in tiers) InfoRow('Batal ${t.hours} jam atau lebih sebelum tour', 'Refund ${t.percent}%'),
      ],
    );
  }
}

class _ReviewForm extends ConsumerStatefulWidget {
  const _ReviewForm({required this.id});

  final String id;

  @override
  ConsumerState<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends ConsumerState<_ReviewForm> {
  final _comment = TextEditingController();
  int _rating = 0;
  bool _busy = false;
  String? _done;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).post('/bookings/${widget.id}/review',
          body: {'rating': _rating, 'comment': _comment.text.trim()});
      if (!mounted) return;
      setState(() => _done = 'Makasih, ulasanmu sudah terkirim.');
      ref.invalidate(bookingProvider(widget.id));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'REVIEW_EXISTS') {
        setState(() => _done = bookingErrorText(e));
      } else {
        showMessage(context, bookingErrorText(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done case final done?) return Section(children: [Text(done)]);
    return Section(
      title: 'Ulas guide-mu',
      children: [
        Wrap(
          children: [
            for (var star = 1; star <= maxRating; star++)
              IconButton(
                tooltip: '$star bintang',
                isSelected: star <= _rating,
                onPressed: _busy ? null : () => setState(() => _rating = star),
                icon: const Icon(Icons.star_outline_rounded),
                selectedIcon: const Icon(Icons.star_rounded, color: AppColors.warning),
              ),
          ],
        ),
        TextFormField(
          controller: _comment,
          maxLength: commentMaxLength,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Ceritakan pengalamanmu (opsional)'),
        ),
        FilledButton(
          onPressed: _busy || _rating == 0 ? null : _send,
          child: Text(_busy ? 'Mengirim…' : 'Kirim ulasan'),
        ),
      ],
    );
  }
}

/// Read only: guides cancel whole tours from the schedule, and see no payment data.
class GuideBookingScreen extends ConsumerWidget {
  const GuideBookingScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A guide has no payment endpoints, so the events only refetch the booking.
    ref.listen(realtimeEventsProvider, (_, next) {
      final event = next.value?.event;
      if (event == 'connected' || event == 'notification:new') ref.invalidate(bookingProvider(id));
    });
    return _page(
      ref,
      id,
      (b) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Section(
            title: b.title,
            children: [
              StatusChips(b),
              InfoRow('Traveller', b.travellerName),
              ..._facts(b),
            ],
          ),
          OutlinedButton.icon(
            onPressed: () => context.push('/g/chats/booking/$id'),
            icon: const Icon(Icons.chat_bubble_rounded),
            label: const Text('Chat traveller'),
          ),
        ],
      ),
    );
  }
}
