import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

class CancelScreen extends ConsumerStatefulWidget {
  const CancelScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<CancelScreen> createState() => _CancelScreenState();
}

class _CancelScreenState extends ConsumerState<CancelScreen> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _account = AccountInput();
  bool _busy = false;

  /// The server asked for an account although the preview did not call for one.
  bool _accountDemanded = false;

  @override
  void dispose() {
    _reason.dispose();
    _account.dispose();
    super.dispose();
  }

  Future<bool?> _confirm() => showDialog<bool>(
        context: context,
        builder: (dialog) {
          // A second tap during the closing animation must not pop the page.
          void close(bool yes) {
            if (ModalRoute.of(dialog)?.isCurrent ?? false) Navigator.pop(dialog, yes);
          }

          return AlertDialog(
            title: const Text('Batalkan booking?'),
            content: const Text('Pembatalan nggak bisa diurungkan.'),
            actions: [
              TextButton(onPressed: () => close(false), child: const Text('Nggak jadi')),
              TextButton(onPressed: () => close(true), child: const Text('Ya, batalkan')),
            ],
          );
        },
      );

  void _done(String message) {
    showMessage(context, message);
    final id = widget.bookingId;
    ref.invalidate(bookingProvider(id));
    ref.invalidate(proofsProvider(id));
    ref.invalidate(refundsProvider(id));
    ref.invalidate(allRefundsProvider);
    leave(context, '/t/bookings/$id');
  }

  Future<void> _cancel(bool withAccount) async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (await _confirm() != true || !mounted) return;
      await ref.read(apiClientProvider).post('/bookings/${widget.bookingId}/cancel', body: {
        'reason': _reason.text.trim(),
        if (withAccount) 'refund_account': _account.value,
      });
      if (mounted) _done('Booking dibatalkan.');
    } on ApiException catch (e) {
      if (!mounted) return;
      switch (e.code) {
        case 'TOUR_ALREADY_STARTED' || 'INVALID_BOOKING_STATUS':
          _done(bookingErrorText(e));
        case 'REFUND_ACCOUNT_REQUIRED':
          setState(() => _accountDemanded = true);
          showMessage(context, bookingErrorText(e));
        default:
          if (outcomeUnknown(e)) ref.invalidate(cancelBookingProvider(widget.bookingId));
          showMessage(context, bookingErrorText(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BookingPage(
      title: 'Batalkan booking',
      child: AsyncView(
        value: ref.watch(cancelBookingProvider(widget.bookingId)),
        onRetry: () => ref.invalidate(cancelBookingProvider(widget.bookingId)),
        builder: _body,
      ),
    );
  }

  Widget _body(Booking b) {
    if (!b.cancellable) {
      return Section(children: [
        Text('Booking ini nggak bisa dibatalkan (${bookingStatusLabel(b.status)}).'),
        TextButton(
          onPressed: () => leave(context, '/t/bookings/${widget.bookingId}'),
          child: const Text('Kembali'),
        ),
      ]);
    }
    final preview = b.refundPreview;
    final refunds = preview == null || RegExp('[1-9]').hasMatch(preview.amount);
    final withAccount = b.isPaid && (refunds || _accountDemanded);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.m,
        children: [
          Section(
            title: b.title,
            children: [
              InfoRow('Waktu', b.schedule.when),
              if (b.status == 'pending')
                const Text('Belum ada bukti transfer. Kalau kamu sudah transfer tapi belum unggah, '
                    'hubungi admin dulu sebelum membatalkan.'),
              if (b.status == 'awaiting_verification') ...[
                const Text('Kalau kamu sudah transfer, tidak ada refund otomatis: bukti yang sedang '
                    'diperiksa akan ditolak. Hubungi admin lewat chat bantuan.'),
                OutlinedButton(
                  onPressed: () => context.push('/t/chats/support'),
                  child: const Text('Chat bantuan'),
                ),
              ],
              if (b.isPaid) ...[
                if (preview != null)
                  InfoRow('Perkiraan refund',
                      refunds ? '${money(preview.amount, b.currency)} (${preview.percent}%)' : 'Nggak ada refund'),
                const Text('Angka pastinya dihitung server saat kamu membatalkan.'),
              ],
            ],
          ),
          TextFormField(
            controller: _reason,
            maxLength: reasonMaxLength,
            decoration: const InputDecoration(labelText: 'Alasan pembatalan'),
            validator: (v) => (v ?? '').trim().length < reasonMinLength ? 'Minimal $reasonMinLength huruf' : null,
          ),
          if (withAccount) ...[
            const Text('Rekening untuk menerima refund'),
            AccountFields(_account),
          ],
          FilledButton(
            onPressed: _busy ? null : () => _cancel(withAccount),
            child: Text(_busy ? 'Membatalkan…' : 'Batalkan booking ini'),
          ),
        ],
      ),
    );
  }
}
