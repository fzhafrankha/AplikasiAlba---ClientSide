import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

class TravellerBookingsScreen extends StatelessWidget {
  const TravellerBookingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _BookingList(title: 'Booking saya', base: '/t/bookings');
}

class GuideBookingsScreen extends StatelessWidget {
  const GuideBookingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _BookingList(title: 'Booking masuk', base: '/g/bookings', guide: true);
}

const _filters = <String?>[null, 'pending', 'awaiting_verification', 'confirmed', 'completed', 'cancelled', 'refunded'];

class _BookingList extends ConsumerStatefulWidget {
  const _BookingList({required this.title, required this.base, this.guide = false});

  final String title;
  final String base;
  final bool guide;

  @override
  ConsumerState<_BookingList> createState() => _BookingListState();
}

class _BookingListState extends ConsumerState<_BookingList> {
  String? _status;
  int _pages = 1;

  @override
  Widget build(BuildContext context) {
    final pages = [
      for (var page = 1; page <= _pages; page++) ref.watch(bookingsProvider((status: _status, page: page))),
    ];
    return BookingPage(
      title: widget.title,
      maxWidth: Breakpoints.maxContent,
      actions: [
        if (!widget.guide)
          IconButton(
            tooltip: 'Refund',
            onPressed: () => context.push('/t/refunds'),
            icon: const Icon(Icons.undo_rounded),
          ),
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: () => ref.invalidate(bookingsProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.m,
        children: [
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              for (final status in _filters)
                ChoiceChip(
                  label: Text(status == null ? 'Semua' : bookingStatusLabel(status)),
                  selected: _status == status,
                  onSelected: (_) => setState(() {
                    _status = status;
                    _pages = 1;
                  }),
                ),
            ],
          ),
          AsyncView(
            value: pages.first,
            onRetry: () => ref.invalidate(bookingsProvider),
            builder: (_) => _list(pages),
          ),
        ],
      ),
    );
  }

  Widget _list(List<AsyncValue<({List<Booking> items, bool hasMore})>> pages) {
    final items = [for (final page in pages) ...?page.value?.items];
    if (items.isEmpty) {
      return const EmptyState(icon: Icons.confirmation_number_rounded, message: 'Belum ada booking.');
    }
    final last = pages.last;
    return Column(
      spacing: AppSpace.m,
      children: [
        LayoutBuilder(builder: (context, box) {
          final columns = box.maxWidth >= Breakpoints.wide ? 2 : 1;
          final width = (box.maxWidth - AppSpace.m * (columns - 1)) / columns;
          return Wrap(
            spacing: AppSpace.m,
            children: [for (final b in items) SizedBox(width: width, child: _card(b))],
          );
        }),
        if (last.hasError)
          TextButton(
            onPressed: () => ref.invalidate(bookingsProvider((status: _status, page: _pages))),
            child: Text('${errorText(last.error!)} Coba lagi'),
          )
        else if (last.isLoading && !last.hasValue)
          const CircularProgressIndicator()
        else if (last.value?.hasMore ?? false)
          TextButton(onPressed: () => setState(() => _pages++), child: const Text('Muat lagi')),
      ],
    );
  }

  Widget _card(Booking b) => Card(
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.only(bottom: AppSpace.m),
        child: InkWell(
          onTap: () async {
            await context.push('${widget.base}/${b.id}');
            if (mounted) ref.invalidate(bookingsProvider);
          },
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpace.s,
              children: [
                Text(b.title, style: Theme.of(context).textTheme.titleMedium),
                if (widget.guide && b.travellerName.isNotEmpty) Text(b.travellerName),
                Text(b.schedule.when),
                Text('${b.participants} orang · ${money(b.totalPrice, b.currency)}'),
                StatusChips(b),
              ],
            ),
          ),
        ),
      );
}
