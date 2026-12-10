import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/upload.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

class PayScreen extends ConsumerStatefulWidget {
  const PayScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends ConsumerState<PayScreen> {
  final _form = GlobalKey<FormState>();
  final _senderName = TextEditingController();
  final _senderBank = TextEditingController();
  TextEditingController? _amount;
  DateTime _date = DateTime.now();
  String? _accountId;
  PickedFile? _file;
  bool _busy = false;
  String? _notice;

  /// Kept across retries so one proof is uploaded once and recorded once. The
  /// server keys on [_idempotencyKey], so a retry after a lost response returns
  /// the proof it already has.
  String? _fileKey;
  String? _idempotencyKey;
  String? _sentBody;

  @override
  void dispose() {
    _senderName.dispose();
    _senderBank.dispose();
    _amount?.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final file = await ref.read(proofPickerProvider)();
      if (file == null || !mounted) return;
      setState(() {
        _file = file;
        _fileKey = null;
        _notice = null;
      });
    } on Exception {
      if (mounted) showMessage(context, 'File nggak bisa dibaca. Coba pilih lagi.');
    }
  }

  void _done(String message) {
    showMessage(context, message);
    ref.invalidate(bookingProvider(widget.bookingId));
    ref.invalidate(instructionsProvider(widget.bookingId));
    ref.invalidate(proofsProvider(widget.bookingId));
    leave(context, '/t/bookings/${widget.bookingId}');
  }

  Future<void> _send(String accountId, String currency) async {
    if (_busy || !_form.currentState!.validate()) return;
    final file = _file;
    if (file == null) {
      setState(() => _notice = 'Pilih file bukti transfer dulu.');
      return;
    }
    // The wire wants a JSON number; the text was validated, and this is the only
    // place it stops being text.
    final amount = num.parse(amountText(_amount!.text, currency)!);
    final api = ref.read(apiClientProvider);
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final fileKey = _fileKey ??= await ref.read(uploaderProvider).upload(UploadPurpose.paymentProof, file);
      if (!mounted) return;
      final body = {
        'bank_account_id': accountId,
        'file_key': fileKey,
        'sender_name': _senderName.text.trim(),
        'sender_bank': _senderBank.text.trim(),
        'transferred_amount': amount,
        'transfer_date': apiDate(_date),
      };
      // The server replays the stored proof for a known key, whatever the body says.
      if ('$body' != _sentBody) _idempotencyKey = null;
      _sentBody = '$body';
      final data = await api.post('/bookings/${widget.bookingId}/payment-proofs',
          headers: {'Idempotency-Key': _idempotencyKey ??= newIdempotencyKey()}, body: body);
      if (!mounted) return;
      final proof = PaymentProof.fromJson(data is Map<String, dynamic> ? data : const {});
      if (proof.status == 'rejected') {
        // A replay of an earlier try that the admin has since turned down.
        _idempotencyKey = null;
        _fileKey = null;
        setState(() => _notice = 'Bukti itu sudah ditolak: ${proof.reviewNote}. Periksa lagi, lalu kirim ulang.');
        return;
      }
      _done(proof.status == 'paid'
          ? 'Pembayaranmu sudah diverifikasi admin.'
          : 'Bukti terkirim. Menunggu verifikasi admin.');
    } on ApiException catch (e) {
      if (!mounted) return;
      switch (e.code) {
        case 'BOOKING_NOT_AWAITING_PAYMENT' || 'BOOKING_HOLD_EXPIRED':
          _done(bookingErrorText(e));
        case 'FILE_NOT_UPLOADED' || 'INVALID_FILE_KEY':
          _fileKey = null;
          setState(() => _notice = bookingErrorText(e));
        default:
          setState(() => _notice = outcomeUnknown(e) || e.code == 'PAYMENT_IN_PROGRESS'
              ? '${bookingErrorText(e)} Tekan "Kirim bukti" lagi; nggak akan dobel.'
              : bookingErrorText(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BookingPage(
      title: 'Bukti transfer',
      child: AsyncView(
        value: ref.watch(payInstructionsProvider(widget.bookingId)),
        onRetry: () => ref.invalidate(payInstructionsProvider(widget.bookingId)),
        builder: _body,
      ),
    );
  }

  Widget _body(Instructions info) {
    if (info.status != 'pending' || info.accounts.isEmpty) {
      return Section(children: [
        Text(info.status != 'pending'
            ? 'Booking ini nggak menunggu pembayaran.'
            : 'Belum ada rekening tujuan untuk mata uang ini.'),
        TextButton(
          onPressed: () => leave(context, '/t/bookings/${widget.bookingId}'),
          child: const Text('Kembali'),
        ),
      ]);
    }
    final amount = _amount ??= TextEditingController(text: info.amount);
    final accountId = _accountId ?? info.accounts.first.id;
    String? name(String? v) => (v ?? '').trim().length < 2 ? 'Minimal 2 huruf' : null;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.m,
        children: [
          Section(children: [InfoRow('Total tagihan', money(info.amount, info.currency))]),
          const Text('Kamu transfer ke rekening mana?'),
          for (final a in info.accounts)
            Semantics(
              inMutuallyExclusiveGroup: true,
              checked: a.id == accountId,
              child: ListTile(
                selected: a.id == accountId,
                leading: Icon(
                    a.id == accountId ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                title: Text('${a.bank} ${a.number}'),
                subtitle: Text('a.n. ${a.holder}'),
                onTap: _busy ? null : () => setState(() => _accountId = a.id),
              ),
            ),
          TextFormField(
            controller: _senderName,
            maxLength: 150,
            decoration: const InputDecoration(labelText: 'Nama pengirim', counterText: ''),
            validator: name,
          ),
          TextFormField(
            controller: _senderBank,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Bank pengirim', counterText: ''),
            validator: name,
          ),
          TextFormField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Nominal yang ditransfer', prefixText: '${info.currency} '),
            validator: (v) => amountText(v ?? '', info.currency) == null ? 'Tulis angkanya saja' : null,
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_rounded),
            label: Text('Tanggal transfer: ${formatDate(_date)}'),
            onPressed: _busy
                ? null
                : () async {
                    final now = DateTime.now();
                    final day = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: now.subtract(transferDateLookback),
                      lastDate: now,
                    );
                    if (day != null && mounted) setState(() => _date = day);
                  },
          ),
          if (_file case final file?) Text(file.name),
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file_rounded),
            label: Text(_file == null ? 'Pilih file bukti' : 'Ganti file bukti'),
            onPressed: _busy ? null : _pick,
          ),
          if (_notice case final notice?)
            Section(color: Theme.of(context).colorScheme.errorContainer, children: [Text(notice)]),
          FilledButton(
            onPressed: _busy ? null : () => _send(accountId, info.currency),
            child: Text(_busy ? 'Mengirim…' : 'Kirim bukti'),
          ),
        ],
      ),
    );
  }
}
