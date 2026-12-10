import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'common.dart';
import 'data.dart';

/// Creates a trip, or edits the one with [tripId].
class TripFormScreen extends ConsumerWidget {
  const TripFormScreen({super.key, this.tripId});

  final String? tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(tripId == null ? 'Trip baru' : 'Ubah trip')),
        body: switch (tripId) {
          null => const _TripForm(),
          final id => AsyncView(
              value: ref.watch(tripProvider(id)),
              onRetry: () => ref.invalidate(tripProvider(id)),
              builder: (trip) => _TripForm(trip: trip),
            ),
        },
      );
}

class _TripForm extends ConsumerStatefulWidget {
  const _TripForm({this.trip});

  final Trip? trip;

  @override
  ConsumerState<_TripForm> createState() => _TripFormState();
}

class _TripFormState extends ConsumerState<_TripForm> {
  final _form = GlobalKey<FormState>();
  late final Trip? _old = widget.trip;
  late final _title = TextEditingController(text: _old?.title);
  late final _travellers = TextEditingController(text: '${_old?.travellers ?? 1}');
  late final String _oldBudget = (_old?.budgetAmount ?? '').replaceFirst(RegExp(r'\.0+$'), '');
  late final _budget = TextEditingController(text: _oldBudget);
  late String? _countryId = _old?.countryId;
  late String? _destinationId = _old?.destinationId;
  late DateTime? _start = _old?.start;
  late DateTime? _end = _old?.end;
  late String? _level = _old?.budgetLevel;
  late String _currency = _old?.budgetCurrency ?? currencies.first;
  late final Set<String> _preferences = {...?_old?.preferences};
  late String _purpose = _old?.purpose ?? 'tourism';
  bool _submitted = false;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _travellers.dispose();
    _budget.dispose();
    super.dispose();
  }

  String? get _dateError {
    final start = _start, end = _end;
    if (start == null || end == null) return 'Pilih tanggal dulu';
    // Counted in UTC so a clock change inside the range cannot lose a day.
    final days = DateTime.utc(end.year, end.month, end.day)
            .difference(DateTime.utc(start.year, start.month, start.day))
            .inDays +
        1;
    return days > maxTripDays ? 'Maksimal $maxTripDays hari' : null;
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = _start, end = _end;
    final range = await showDateRangePicker(
      context: context,
      firstDate: start != null && start.isBefore(today) ? start : today,
      lastDate: today.add(planningHorizon),
      initialDateRange: start != null && end != null ? DateTimeRange(start: start, end: end) : null,
    );
    if (range != null && mounted) {
      setState(() {
        _start = range.start;
        _end = range.end;
      });
    }
  }

  Map<String, Object?> _body() {
    final old = _old;
    final title = _title.text.trim();
    final travellers = int.parse(_travellers.text);
    final budgetText = _budget.text.trim();
    // Whole amounts only, so money never passes through a `double`.
    final amount = budgetText == _oldBudget ? null : int.tryParse(budgetText);
    final destination = _destinationId == '' ? null : _destinationId;
    final start = _start!, end = _end!;
    return {
      if (old == null) 'country_id': _countryId,
      if (destination != null && destination != old?.destinationId) 'destination_id': destination,
      if (title.isNotEmpty && title != old?.title) 'title': title,
      if (old == null || start != old.start) 'start_date': apiDate(start),
      if (old == null || end != old.end) 'end_date': apiDate(end),
      if (travellers != old?.travellers) 'traveller_count': travellers,
      if (_level != old?.budgetLevel) 'budget_level': ?_level,
      'budget_amount': ?amount,
      if (amount != null || (old?.budgetAmount != null && _currency != old?.budgetCurrency))
        'budget_currency': _currency,
      if (old == null || !setEquals(_preferences, old.preferences.toSet())) 'preferences': _preferences.toList(),
      if (old == null || _purpose != old.purpose) 'travel_purpose': _purpose,
    };
  }

  Future<void> _submit() async {
    setState(() => _submitted = true);
    final valid = _form.currentState!.validate();
    if (!valid || _countryId == null || _dateError != null) return;
    final old = _old;
    final body = _body();
    setState(() => _busy = true);
    try {
      final api = ref.read(apiClientProvider);
      if (old == null) {
        final trip = Trip(await api.post('/trips', body: body) as Map<String, dynamic>);
        if (!mounted) return;
        ref.invalidate(tripsProvider);
        context.pushReplacement('/t/trips/${trip.id}');
        return;
      }
      if (body.isNotEmpty) await api.patch('/trips/${old.id}', body: body);
      if (!mounted) return;
      ref.invalidate(tripsProvider);
      ref.invalidate(tripProvider(old.id));
      context.canPop() ? context.pop() : context.go('/t/trips/${old.id}');
    } catch (e) {
      if (mounted) showMessage(context, tripError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _countryField() {
    final countries = ref.watch(countriesProvider);
    return AsyncView(
      value: countries,
      onRetry: () => ref.invalidate(countriesProvider),
      builder: (list) => DropdownMenu<String>(
        label: const Text('Negara'),
        expandedInsets: EdgeInsets.zero,
        menuHeight: AppSpace.formWidth,
        enableFilter: true,
        requestFocusOnTap: true,
        initialSelection: _countryId,
        errorText: _submitted && _countryId == null ? 'Pilih negara dulu' : null,
        dropdownMenuEntries: [for (final c in list) DropdownMenuEntry(value: c.id, label: c.name)],
        onSelected: (id) => setState(() {
          if (id != _countryId) _destinationId = null;
          _countryId = id;
        }),
      ),
    );
  }

  Widget _destinationField(String countryId) => AsyncView(
        value: ref.watch(destinationsProvider(countryId)),
        onRetry: () => ref.invalidate(destinationsProvider(countryId)),
        builder: (list) => DropdownMenu<String>(
          key: ValueKey(countryId),
          label: const Text('Destinasi (opsional)'),
          expandedInsets: EdgeInsets.zero,
          menuHeight: AppSpace.formWidth,
          initialSelection: _destinationId,
          // The server cannot clear a destination once set, so editing offers no "none".
          dropdownMenuEntries: [
            if (_old == null) const DropdownMenuEntry(value: '', label: 'Belum tahu'),
            for (final d in list) DropdownMenuEntry(value: d.id, label: d.name),
          ],
          onSelected: (id) => setState(() => _destinationId = id),
        ),
      );

  Widget _dropdown(String label, String? value, Map<String, String> options, ValueChanged<String?> onChanged) =>
      DropdownButtonFormField<String>(
        // A value the server added later must not trip the dropdown's assert.
        initialValue: options.containsKey(value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [for (final o in options.entries) DropdownMenuItem(value: o.key, child: Text(o.value))],
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const gap = SizedBox(height: AppSpace.m);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpace.m),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_old == null) _countryField() else Text(_old.countryName, style: theme.textTheme.titleMedium),
                gap,
                if (_countryId case final id? when id.isNotEmpty) ...[_destinationField(id), gap],
                TextFormField(
                  controller: _title,
                  maxLength: maxTitleLength,
                  decoration: const InputDecoration(labelText: 'Judul (opsional)'),
                ),
                OutlinedButton.icon(
                  onPressed: _pickDates,
                  icon: const Icon(Icons.date_range_rounded),
                  label: Text(_start == null ? 'Pilih tanggal' : dateRange(_start, _end)),
                ),
                if (_submitted)
                  if (_dateError case final error?)
                    Text(error, style: TextStyle(color: theme.colorScheme.error)),
                gap,
                TextFormField(
                  controller: _travellers,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Jumlah orang'),
                  validator: (v) {
                    final n = int.tryParse(v ?? '') ?? 0;
                    return n < 1 || n > maxTravellers ? '1 sampai $maxTravellers orang' : null;
                  },
                ),
                gap,
                _dropdown('Level budget (opsional)', _level, budgetLevels, (v) => _level = v),
                gap,
                TextFormField(
                  controller: _budget,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(13)],
                  decoration: const InputDecoration(labelText: 'Budget (opsional)'),
                ),
                gap,
                _dropdown(
                  'Mata uang',
                  _currency,
                  {for (final c in {...currencies, _currency}) c: c},
                  (v) => _currency = v ?? _currency,
                ),
                gap,
                _dropdown('Tujuan', _purpose, travelPurposes, (v) => _purpose = v ?? _purpose),
                gap,
                Text('Minat', style: theme.textTheme.titleSmall),
                Wrap(
                  spacing: AppSpace.s,
                  runSpacing: AppSpace.s,
                  children: [
                    for (final i in interests.entries)
                      FilterChip(
                        label: Text(i.value),
                        selected: _preferences.contains(i.key),
                        onSelected: (on) =>
                            setState(() => on ? _preferences.add(i.key) : _preferences.remove(i.key)),
                      ),
                  ],
                ),
                gap,
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(_old == null ? 'Simpan trip' : 'Simpan perubahan'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
