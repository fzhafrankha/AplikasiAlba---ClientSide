import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

class RefundsScreen extends ConsumerWidget {
  const RefundsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => BookingPage(
        title: 'Refund',
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: () => ref.invalidate(allRefundsProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        child: AsyncView(
          value: ref.watch(allRefundsProvider),
          onRetry: () => ref.invalidate(allRefundsProvider),
          builder: (data) => data.items.isEmpty
              ? const EmptyState(icon: Icons.undo_rounded, message: 'Belum ada refund.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in data.items)
                      RefundCard(
                        refund: e.refund,
                        title: e.booking.title,
                        onAccount: () async {
                          await context.push('/t/bookings/${e.refund.bookingId}/refund-account');
                          if (context.mounted) ref.invalidate(allRefundsProvider);
                        },
                      ),
                    if (data.partial) const Text('Cuma booking terbaru yang dicek. Refund lama ada di detail booking.'),
                  ],
                ),
        ),
      );
}

class RefundAccountScreen extends ConsumerStatefulWidget {
  const RefundAccountScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<RefundAccountScreen> createState() => _RefundAccountScreenState();
}

class _RefundAccountScreenState extends ConsumerState<RefundAccountScreen> {
  final _form = GlobalKey<FormState>();
  final _account = AccountInput();
  bool _busy = false;

  @override
  void dispose() {
    _account.dispose();
    super.dispose();
  }

  void _done(String message) {
    showMessage(context, message);
    ref.invalidate(refundsProvider(widget.bookingId));
    ref.invalidate(allRefundsProvider);
    leave(context, '/t/bookings/${widget.bookingId}');
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(putDioProvider)
          .put<void>('/bookings/${widget.bookingId}/refund-account', data: _account.value);
      if (mounted) _done('Rekening tersimpan.');
    } on DioException catch (e) {
      if (!mounted) return;
      final error = apiExceptionFrom(e);
      if (error.code == 'NO_PENDING_REFUND') {
        _done(bookingErrorText(error));
      } else {
        showMessage(context, bookingErrorText(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BookingPage(
      title: 'Rekening refund',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.m,
          children: [
            const Text('Dipakai untuk semua refund booking ini yang belum ditransfer.'),
            AccountFields(_account),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Menyimpan…' : 'Simpan rekening'),
            ),
          ],
        ),
      ),
    );
  }
}
