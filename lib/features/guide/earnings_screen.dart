import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

String _day(Object? timestamp) {
  final at = DateTime.tryParse(text(timestamp));
  return at == null ? '-' : formatDate(at.toLocal());
}

class GuideEarningsScreen extends ConsumerWidget {
  const GuideEarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => GuidePage(
        title: 'Pendapatan',
        child: AsyncView(
          value: ref.watch(earningsProvider),
          onRetry: () => ref.invalidate(earningsProvider),
          builder: (data) => RefreshIndicator(
            onRefresh: () => ref.refresh(earningsProvider.future),
            child: Scroll(children: [
              const SectionTitle('Ringkasan'),
              EarningsCards(summary: data.summary),
              const SectionTitle('Rincian'),
              if (data.ledger.isEmpty)
                const Notice('Belum ada transaksi.', icon: Icons.receipt_long_outlined)
              else
                CardGrid(children: [
                  for (final e in data.ledger)
                    Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        onTap: () => context.push('/g/bookings/${text(e['booking_id'])}'),
                        title: Text(formatMoney(text(e['net_amount']), text(e['currency']))),
                        subtitle: Text(
                          '${label(earningStatusLabels, e['status'])} · ${_day(e['created_at'])}\n'
                          'Kotor ${formatMoney(text(e['gross_amount']), text(e['currency']))}, '
                          'komisi ${formatMoney(text(e['commission_amount']), text(e['currency']))}',
                        ),
                      ),
                    ),
                ]),
              if (data.hasMore)
                TextButton(
                  onPressed: () => ref.read(earningsPagesProvider.notifier).more(),
                  child: const Text('Muat lagi'),
                ),
              const SectionTitle('Pencairan'),
              if (data.payouts.isEmpty)
                const Notice('Belum ada pencairan.', icon: Icons.account_balance_outlined)
              else
                CardGrid(children: [
                  for (final p in data.payouts)
                    Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        title: Text(formatMoney(text(p['amount']), text(p['currency']))),
                        subtitle: Text([
                          '${label(payoutStatusLabels, p['status'])} · ${_day(p['paid_at'] ?? p['created_at'])}',
                          if (text(p['reference']).isNotEmpty) 'Ref: ${p['reference']}',
                        ].join('\n')),
                      ),
                    ),
                ]),
            ]),
          ),
        ),
      );
}
