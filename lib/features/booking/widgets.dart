import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';

/// A page outside the shells: app bar and a centred, scrolling column. The
/// column is not lazy, so form state survives scrolling.
class BookingPage extends StatelessWidget {
  const BookingPage({super.key, required this.title, required this.child, this.actions, this.maxWidth = formWidth});

  final String title;
  final Widget child;
  final List<Widget>? actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: actions,
          leading: context.canPop() || StatefulNavigationShell.maybeOf(context) != null
              ? null
              : IconButton(
                  tooltip: 'Ke beranda',
                  icon: const Icon(Icons.home_rounded),
                  // Splash sends a signed-in user to their own home.
                  onPressed: () => context.go('/splash'),
                ),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.m),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: SizedBox(width: double.infinity, child: child),
              ),
            ),
          ),
        ),
      );
}

/// Pops back, or opens [fallback] when this page was entered by its URL.
void leave(BuildContext context, String fallback) =>
    context.canPop() ? context.pop() : context.go(fallback);

class Section extends StatelessWidget {
  const Section({super.key, this.title, required this.children, this.color});

  final String? title;
  final List<Widget> children;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
        color: color,
        margin: const EdgeInsets.only(bottom: AppSpace.m),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.s,
            children: [
              if (title case final title?) Text(title, style: Theme.of(context).textTheme.titleMedium),
              ...children,
            ],
          ),
        ),
      );
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => value.isEmpty
      ? const SizedBox.shrink()
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpace.m,
          children: [
            Expanded(flex: 2, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
            Expanded(flex: 3, child: Text(value, textAlign: TextAlign.end)),
          ],
        );
}

const _bookingStatuses = {
  'pending': ('Menunggu pembayaran', Icons.schedule_rounded),
  'awaiting_verification': ('Menunggu verifikasi', Icons.hourglass_top_rounded),
  'paid': ('Dibayar', Icons.payments_rounded),
  'confirmed': ('Terkonfirmasi', Icons.check_circle_rounded),
  'completed': ('Selesai', Icons.flag_rounded),
  'cancelled': ('Dibatalkan', Icons.cancel_rounded),
  'refunded': ('Refund selesai', Icons.undo_rounded),
  'failed': ('Gagal', Icons.error_rounded),
};

const _paymentStatuses = {
  'pending': ('Belum dibayar', Icons.account_balance_wallet_rounded),
  'under_review': ('Menunggu verifikasi admin', Icons.manage_search_rounded),
  'paid': ('Lunas', Icons.verified_rounded),
  'refunded': ('Dana dikembalikan', Icons.undo_rounded),
  'failed': ('Pembayaran gagal', Icons.error_rounded),
};

const _proofStatuses = {
  'submitted': 'Menunggu verifikasi admin',
  'paid': 'Diterima',
  'rejected': 'Ditolak',
  'refunded': 'Sudah direfund',
  'partially_refunded': 'Direfund sebagian',
};

String bookingStatusLabel(String status) => _bookingStatuses[status]?.$1 ?? status;

String proofStatusLabel(String status) => _proofStatuses[status] ?? status;

/// The server's booking and payment status. Unknown values are shown as sent.
class StatusChips extends StatelessWidget {
  const StatusChips(this.booking, {super.key});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, IconData icon) => Chip(avatar: Icon(icon), label: Text(label));
    final payment = _paymentStatuses[booking.paymentStatus];
    return Wrap(
      spacing: AppSpace.s,
      runSpacing: AppSpace.s,
      children: [
        if (booking.status.isNotEmpty)
          chip(bookingStatusLabel(booking.status), _bookingStatuses[booking.status]?.$2 ?? Icons.info_rounded),
        if (payment != null) chip(payment.$1, payment.$2),
      ],
    );
  }
}

// Core has no booking codes; the server's own text is the fallback.
const _messages = {
  'EMAIL_NOT_VERIFIED': 'Verifikasi email dulu sebelum booking.',
  'DUPLICATE_BOOKING': 'Kamu sudah punya booking aktif untuk jadwal ini.',
  'BOOKING_SLOT_FULL': 'Kursinya nggak cukup. Kurangi peserta atau pilih jadwal lain.',
  'SCHEDULE_NOT_BOOKABLE': 'Jadwal ini sudah nggak bisa dipesan.',
  'TOO_LATE_TO_BOOK': 'Tour sudah terlalu dekat untuk dipesan.',
  'TOUR_OUTSIDE_TRIP_DATES': 'Tanggal tour di luar rentang trip yang dipilih.',
  'TRIP_CLOSED': 'Trip itu sudah ditutup.',
  'BOOKING_NOT_FOUND': 'Booking nggak ditemukan.',
  'BOOKING_NOT_AWAITING_PAYMENT': 'Booking ini sudah nggak menunggu pembayaran.',
  'BOOKING_HOLD_EXPIRED': 'Batas waktu bayar sudah habis.',
  'PAYMENT_IN_PROGRESS': 'Bukti sedang diproses.',
  'INVALID_BANK_ACCOUNT': 'Rekening tujuan itu nggak tersedia. Pilih yang lain.',
  'BANK_ACCOUNT_NOT_FOUND': 'Rekening tujuan itu nggak tersedia. Pilih yang lain.',
  'FILE_NOT_UPLOADED': 'File belum terunggah sempurna. Kirim lagi ya.',
  'INVALID_FILE_KEY': 'File bukti ditolak. Kirim lagi ya.',
  'REFUND_ACCOUNT_REQUIRED': 'Isi rekening tujuan refund dulu.',
  'TOUR_ALREADY_STARTED': 'Tour sudah mulai, jadi nggak bisa dibatalkan.',
  'INVALID_BOOKING_STATUS': 'Status booking sudah berubah.',
  'NO_PENDING_REFUND': 'Nggak ada refund yang menunggu rekening.',
  'REVIEW_EXISTS': 'Booking ini sudah kamu ulas.',
  'BOOKING_NOT_COMPLETED': 'Ulasan baru bisa diisi setelah tour selesai.',
};

String bookingErrorText(Object error) =>
    (error is ApiException ? _messages[error.code] : null) ?? errorText(error);

/// The request may or may not have reached the server.
bool outcomeUnknown(ApiException e) => e.status == null || e.status! >= 500 || e.code == 'BAD_RESPONSE';

/// Signed file links from the server live for ten minutes; they are never stored.
Future<void> openFile(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    if (context.mounted) showMessage(context, 'File nggak bisa dibuka.');
  }
}

/// One refund. [onAccount] opens the refund account form.
class RefundCard extends StatelessWidget {
  const RefundCard({super.key, required this.refund, this.title, required this.onAccount});

  final Refund refund;
  final String? title;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Section(
      title: title,
      color: refund.needsAccount ? scheme.errorContainer : null,
      children: [
        InfoRow('Refund (${refund.percent}%)', money(refund.amount, refund.currency)),
        InfoRow(
          'Status',
          switch (refund.status) {
            'pending' => 'Menunggu transfer admin',
            'completed' => 'Sudah ditransfer',
            'cancelled' => 'Dibatalkan',
            _ => refund.status,
          },
        ),
        InfoRow('Alasan', refund.reason),
        InfoRow('Referensi transfer', refund.reference),
        InfoRow('Rekening tujuan', refund.account),
        if (refund.needsAccount) ...[
          const Row(
            spacing: AppSpace.s,
            children: [
              Icon(Icons.warning_amber_rounded),
              Expanded(child: Text('Rekening belum diisi. Admin belum bisa mentransfer uangmu.')),
            ],
          ),
          FilledButton(onPressed: onAccount, child: const Text('Isi rekening')),
        ] else if (refund.pending)
          TextButton(onPressed: onAccount, child: const Text('Ganti rekening')),
        if (refund.proofUrl.isNotEmpty)
          TextButton(onPressed: () => openFile(context, refund.proofUrl), child: const Text('Lihat bukti transfer')),
      ],
    );
  }
}

/// Text fields of a refund account. Dispose it with the form's state.
class AccountInput {
  final bank = TextEditingController();
  final number = TextEditingController();
  final holder = TextEditingController();
  final swift = TextEditingController();

  Map<String, String> get value => {
        'bank_name': bank.text.trim(),
        'account_number': number.text.trim(),
        'account_holder': holder.text.trim(),
        if (swift.text.trim().isNotEmpty) 'swift_code': swift.text.trim(),
      };

  void dispose() {
    for (final c in [bank, number, holder, swift]) {
      c.dispose();
    }
  }
}

class AccountFields extends StatelessWidget {
  const AccountFields(this.input, {super.key});

  final AccountInput input;

  @override
  Widget build(BuildContext context) {
    Widget field(String label, TextEditingController controller, int max, {bool required = true}) => TextFormField(
          controller: controller,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [LengthLimitingTextInputFormatter(max)],
          decoration: InputDecoration(labelText: label),
          validator: required ? (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null : null,
        );
    return Column(
      spacing: AppSpace.s,
      children: [
        field('Nama bank', input.bank, 100),
        field('Nomor rekening', input.number, 50),
        field('Nama pemilik rekening', input.holder, 150),
        field('Kode SWIFT (opsional)', input.swift, 20, required: false),
      ],
    );
  }
}

String payBeforeText(DateTime payBefore) => 'Bayar sebelum ${formatDateTime(payBefore.toLocal())}';
