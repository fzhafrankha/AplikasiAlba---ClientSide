import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'data.dart';
import 'widgets.dart';

const _dateHorizon = Duration(days: 730);

class GuideSearchScreen extends StatefulWidget {
  const GuideSearchScreen({super.key, this.destinationId});

  final String? destinationId;

  @override
  State<GuideSearchScreen> createState() => _GuideSearchScreenState();
}

class _GuideSearchScreenState extends State<GuideSearchScreen> {
  /// Exactly the query sent to the server.
  late Map<String, String> _filters = {'destination_id': ?widget.destinationId};

  Future<void> _openFilters() async {
    final next = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FilterSheet(_filters),
    );
    if (next != null && mounted) setState(() => _filters = next);
  }

  @override
  Widget build(BuildContext context) => ExplorePage(
        title: 'Cari pemandu',
        child: PagedList(
          url: Uri(path: '/tour-guides', queryParameters: _filters.isEmpty ? null : _filters).toString(),
          itemBuilder: (item) => GuideCard(Guide.fromJson(item)),
          empty: const EmptyState(icon: Icons.hiking_rounded, message: 'Belum ada pemandu yang cocok'),
          header: Wrap(
            spacing: AppSpace.s,
            children: [
              TextButton.icon(
                onPressed: _openFilters,
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Filter'),
              ),
              if (_filters.isNotEmpty)
                TextButton(onPressed: () => setState(() => _filters = {}), child: const Text('Hapus filter')),
            ],
          ),
        ),
      );
}

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet(this.initial);

  final Map<String, String> initial;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  final _form = GlobalKey<FormState>();
  late String? _destination = widget.initial['destination_id'];
  late String? _language = widget.initial['language'];
  late String? _rating = widget.initial['min_rating'];
  late String? _currency = widget.initial['currency'];
  late DateTime? _date = DateTime.tryParse(widget.initial['date'] ?? '');
  late final _min = TextEditingController(text: widget.initial['min_price']);
  late final _max = TextEditingController(text: widget.initial['max_price']);

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date != null && !_date!.isBefore(today) ? _date : today,
      firstDate: today,
      lastDate: today.add(_dateHorizon),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    final min = _min.text.trim(), max = _max.text.trim();
    Navigator.of(context).pop(<String, String>{
      'destination_id': ?_destination,
      'language': ?_language,
      'min_rating': ?_rating,
      if (_date != null) 'date': apiDate(_date!),
      // The price stays the typed text: money never becomes a number here.
      if (min.isNotEmpty) 'min_price': min,
      if (max.isNotEmpty) 'max_price': max,
      'currency': ?_currency,
    });
  }

  String? _amount(String? v) =>
      RegExp(r'^(\d+(\.\d{1,2})?)?$').hasMatch(v!.trim()) ? null : 'Angka saja, tanpa titik ribuan';

  Widget _dropdown(String label, String? value, Map<String, String> options, ValueChanged<String?> onChanged,
          {FormFieldValidator<String>? validator}) =>
      DropdownButtonFormField<String>(
        initialValue: options.containsKey(value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final MapEntry(:key, value: text) in options.entries)
            DropdownMenuItem(value: key, child: Text(text, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged,
        validator: validator,
      );

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(destinationOptionsProvider);
    final destinations = options.value ?? const [];
    const gap = SizedBox(height: AppSpace.s);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.m),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Rebuilt when the options arrive so a preset destination is selected.
              KeyedSubtree(
                key: ValueKey(destinations.length),
                child: _dropdown('Destinasi', _destination, {for (final d in destinations) d.id: d.name},
                    (v) => _destination = v),
              ),
              if (options.hasError)
                TextButton(
                  onPressed: () => ref.invalidate(destinationOptionsProvider),
                  child: const Text('Destinasi gagal dimuat. Coba lagi'),
                ),
              gap,
              _dropdown('Bahasa',_language, guideLanguages, (v) => _language = v),
              gap,
              _dropdown('Rating minimal', _rating, {for (final r in ratingOptions) r: '★ $r ke atas'},
                  (v) => _rating = v),
              TextButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_rounded),
                label: Text(_date == null ? 'Pilih tanggal' : formatDate(_date!)),
              ),
              _dropdown(
                'Mata uang',
                _currency,
                {for (final c in priceCurrencies) c: c},
                (v) => _currency = v,
                validator: (v) =>
                    v == null && '${_min.text}${_max.text}'.trim().isNotEmpty ? 'Pilih mata uang' : null,
              ),
              gap,
              TextFormField(
                controller: _min,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Harga minimum'),
                validator: _amount,
              ),
              gap,
              TextFormField(
                controller: _max,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Harga maksimum'),
                validator: _amount,
              ),
              const SizedBox(height: AppSpace.m),
              FilledButton(onPressed: _apply, child: const Text('Terapkan')),
            ],
          ),
        ),
      ),
    );
  }
}

class GuideScreen extends ConsumerWidget {
  const GuideScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(guideProvider(id));
    final text = Theme.of(context).textTheme;
    return ExplorePage(
      title: 'Profil pemandu',
      child: AsyncView(
        value: value,
        // Seats left change, so a return from booking or a pull refetches.
        onRetry: () => ref.invalidate(guideProvider(id)),
        builder: (g) => RefreshIndicator(
          onRefresh: () => ref.refresh(guideProvider(id).future),
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.m),
            children: [
              Center(child: GuideAvatar(g.photoUrl, radius: AppSpace.xl)),
              const SizedBox(height: AppSpace.s),
              Text(g.name, style: text.headlineMedium, textAlign: TextAlign.center),
              Text(ratingText(g), textAlign: TextAlign.center),
              if (g.experienceYears != null)
                Text('${g.experienceYears} tahun pengalaman', textAlign: TextAlign.center),
              if (g.languages.isNotEmpty) Text(languageText(g.languages), textAlign: TextAlign.center),
              if (g.bio != null) ...[const SizedBox(height: AppSpace.m), Text(g.bio!)],
              if (g.certifications.isNotEmpty)
                Section(title: 'Sertifikasi', children: [for (final c in g.certifications) Text(c)]),
              Section(title: 'Jadwal tur', children: [
                if (g.schedules.isEmpty)
                  const EmptyState(icon: Icons.event_busy_rounded, message: 'Belum ada jadwal yang dibuka')
                else
                  CardGrid(children: [
                    for (final s in g.schedules)
                      _ScheduleCard(s, onBook: () async {
                        await context.push('/t/book/${s.id}');
                        if (context.mounted) ref.invalidate(guideProvider(id));
                      }),
                  ]),
              ]),
              Section(title: 'Ulasan', children: [
                if (g.reviews.isEmpty)
                  const EmptyState(icon: Icons.reviews_rounded, message: 'Belum ada ulasan')
                else
                  for (final r in g.reviews)
                    Card(
                      child: ListTile(
                        title: Text(r.name),
                        subtitle: Text([
                          '★ ${r.rating}${r.createdAt == null ? '' : ' · ${formatDate(r.createdAt!)}'}',
                          ?r.comment,
                        ].join('\n')),
                      ),
                    ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard(this.schedule, {required this.onBook});

  final Schedule schedule;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    final s = schedule;
    final when = [
      if (s.date != null) formatDate(s.date!),
      if (s.startTime != null) '${s.startTime}${s.endTime == null ? '' : '–${s.endTime}'}',
    ].join(', ');
    final full = s.remaining <= 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.title, style: Theme.of(context).textTheme.titleMedium),
            if (s.destinationName != null) Text(s.destinationName!),
            Text('$when${s.timezone == null ? '' : ' (${s.timezone})'}'),
            if (s.description != null) Text(s.description!),
            if (s.meetingPoint != null) Text('Titik kumpul: ${s.meetingPoint}'),
            if (s.meetingPointUrl != null)
              Align(
                alignment: Alignment.centerLeft,
                child: LinkButton(label: 'Buka rute', url: s.meetingPointUrl!, icon: Icons.directions_rounded),
              ),
            if (!full) Text('Sisa ${s.remaining} kursi'),
            if (s.price != null && s.currency != null)
              Text(formatMoney(s.price!, s.currency!), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppSpace.s),
            FilledButton(onPressed: full ? null : onBook, child: Text(full ? 'Penuh' : 'Pesan')),
          ],
        ),
      ),
    );
  }
}
