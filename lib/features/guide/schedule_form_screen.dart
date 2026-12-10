import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'data.dart';
import 'widgets.dart';

/// New draft when [id] is null, otherwise an edit.
class ScheduleFormScreen extends ConsumerWidget {
  const ScheduleFormScreen({super.key, this.id});

  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = this.id;
    return GuidePage(
      title: id == null ? 'Jadwal baru' : 'Ubah jadwal',
      child: id == null
          ? const _Form()
          : AsyncView(
              value: ref.watch(scheduleProvider(id)),
              onRetry: () => ref.invalidate(scheduleProvider(id)),
              builder: (schedule) => _Form(schedule: schedule),
            ),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({this.schedule});

  final Schedule? schedule;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  final _form = GlobalKey<FormState>();
  late final Schedule? _old = widget.schedule;
  late final _title = TextEditingController(text: _old?.title);
  late final _description = TextEditingController(text: _old?.description);
  late final _category = TextEditingController(text: _old?.category);
  late final _destination = TextEditingController(text: _old?.destinationName);
  late final _date = TextEditingController(text: _old?.date);
  late final _start = TextEditingController(text: _old?.startTime);
  late final _end = TextEditingController(text: _old?.endTime);
  late final _capacity = TextEditingController(text: _old == null ? '' : '${_old.capacity}');
  late final _price = TextEditingController(text: _old?.price);
  late final _meetingPoint = TextEditingController(text: _old?.meetingPoint);
  late final _lat = TextEditingController(text: _old?.lat);
  late final _lng = TextEditingController(text: _old?.lng);
  late String _destinationId = _old?.destinationId ?? '';
  late String? _currency = _old?.currency;

  @override
  void dispose() {
    for (final c in [
      _title,
      _description,
      _category,
      _destination,
      _date,
      _start,
      _end,
      _capacity,
      _price,
      _meetingPoint,
      _lat,
      _lng,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _effectiveCurrency => _currency ?? ref.read(guideProfileProvider).value?.currency ?? defaultCurrency;

  Future<void> _pickDestination() async {
    final picked = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _Destinations());
    if (picked == null || !mounted) return;
    _destinationId = text(picked['id']);
    _destination.text = text(picked['name']);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final last = today.add(const Duration(days: scheduleHorizonDays));
    var initial = DateTime.tryParse(_date.text) ?? today;
    if (initial.isBefore(today) || initial.isAfter(last)) initial = today;
    final picked = await showDatePicker(context: context, initialDate: initial, firstDate: today, lastDate: last);
    if (picked != null && mounted) _date.text = apiDate(picked);
  }

  Future<void> _pickTime(TextEditingController into) async {
    final from = into.text.isNotEmpty ? into.text : _start.text;
    final parts = from.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? defaultStartHour,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    String two(int n) => '$n'.padLeft(2, '0');
    into.text = '${two(picked.hour)}:${two(picked.minute)}';
  }

  /// Only changed fields: an unchanged meeting point in a PATCH would still notify every participant.
  Map<String, Object> _body() {
    final old = _old;
    final fields = <String, (String, String, Object Function(String))>{
      'destination_id': (_destinationId, old?.destinationId ?? '', (v) => v),
      'title': (_title.text.trim(), old?.title ?? '', (v) => v),
      'description': (_description.text.trim(), old?.description ?? '', (v) => v),
      'category': (_category.text.trim(), old?.category ?? '', (v) => v),
      'date': (_date.text, old?.date ?? '', (v) => v),
      'start_time': (_start.text, old?.startTime ?? '', (v) => v),
      'end_time': (_end.text, old?.endTime ?? '', (v) => v),
      'capacity': (_capacity.text.trim(), old == null ? '' : '${old.capacity}', int.parse),
      'price': (_price.text.trim(), old?.price ?? '', num.parse),
      'currency': (_effectiveCurrency, old?.currency ?? '', (v) => v),
      'meeting_point': (_meetingPoint.text.trim(), old?.meetingPoint ?? '', (v) => v),
      'meeting_point_lat': (_lat.text.trim(), old?.lat ?? '', num.parse),
      'meeting_point_lng': (_lng.text.trim(), old?.lng ?? '', num.parse),
    };
    return {
      for (final MapEntry(:key, value: (now, before, encode)) in fields.entries)
        // An emptied coordinate cannot be sent as a number, so it stays as it was.
        if (now != before && !(now.isEmpty && key.startsWith('meeting_point_'))) key: encode(now),
    };
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final api = ref.read(apiClientProvider);
    final old = _old;
    final body = _body();
    if (old == null) {
      await api.post('/tour-schedules', body: body);
    } else if (body.isNotEmpty) {
      await api.patch('/tour-schedules/${old.id}', body: body);
    }
    if (!mounted) return;
    ref.invalidate(schedulesProvider);
    ref.invalidate(dashboardProvider);
    if (old != null) ref.invalidate(scheduleProvider(old.id));
    showMessage(context, old == null ? 'Draf jadwal tersimpan.' : 'Jadwal diperbarui.');
    context.canPop() ? context.pop() : context.go('/g/schedules');
  }

  String? _coordinate(String? v, int limit, TextEditingController other) {
    final value = v?.trim() ?? '';
    if (value.isEmpty) return other.text.trim().isEmpty ? null : 'Isi juga lintang dan bujur';
    final number = num.tryParse(value);
    return number == null || number.abs() > limit ? 'Antara -$limit dan $limit' : null;
  }

  Widget _field(
    TextEditingController controller,
    String labelText, {
    String? Function(String?)? validator,
    VoidCallback? onTap,
    bool enabled = true,
    int maxLines = 1,
    int? maxLength,
    TextInputType? keyboardType,
  }) =>
      TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: labelText),
        validator: validator,
        readOnly: onTap != null,
        onTap: enabled ? onTap : null,
        enabled: enabled,
        maxLines: maxLines,
        maxLength: maxLength,
        keyboardType: keyboardType,
      );

  @override
  Widget build(BuildContext context) {
    // Keeps the guide's own currency as the default while the profile loads.
    final profileCurrency = ref.watch(guideProfileProvider).value?.currency;
    final currency = _currency ?? profileCurrency ?? defaultCurrency;
    // The server refuses to move a booked tour to another place or currency.
    final booked = (_old?.bookedCount ?? 0) > 0;
    const decimal = TextInputType.numberWithOptions(decimal: true, signed: true);
    return Form(
      key: _form,
      child: Scroll(children: [
        if (booked) const Notice('Sudah ada booking: destinasi dan mata uang tidak bisa diubah.'),
        _field(_destination, 'Destinasi', onTap: _pickDestination, enabled: !booked, validator: requiredText),
        _field(_title, 'Judul tur', maxLength: 150, validator: (v) => (v ?? '').trim().length < 3 ? requiredText(v) ?? 'Minimal 3 karakter' : null),
        _field(_description, 'Deskripsi (opsional)', maxLines: 4, maxLength: 10000),
        _field(_category, 'Kategori (opsional)', maxLength: 50),
        _field(_date, 'Tanggal', onTap: _pickDate, validator: requiredText),
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: AppSpace.s, children: [
          Expanded(child: _field(_start, 'Jam mulai', onTap: () => _pickTime(_start), validator: requiredText)),
          Expanded(
            child: _field(_end, 'Jam selesai',
                onTap: () => _pickTime(_end),
                validator: (v) => requiredText(v) ?? (v!.compareTo(_start.text) > 0 ? null : 'Harus setelah jam mulai')),
          ),
        ]),
        const Text('Tanggal dan jam mengikuti waktu setempat destinasi.'),
        _field(_capacity, 'Kapasitas (orang)', keyboardType: TextInputType.number, validator: (v) {
          final n = int.tryParse(v?.trim() ?? '');
          if (n == null || n < 1 || n > maxCapacity) return requiredText(v) ?? 'Antara 1 dan $maxCapacity';
          final taken = _old?.bookedCount ?? 0;
          return n < taken ? 'Sudah ada $taken peserta' : null;
        }),
        DropdownButtonFormField<String>(
          key: ValueKey(currency),
          initialValue: currency,
          decoration: const InputDecoration(labelText: 'Mata uang'),
          items: [
            for (final c in {...guideCurrencies, currency}) DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: booked ? null : (v) => setState(() => _currency = v),
        ),
        _field(_price, 'Harga per orang',
            keyboardType: decimal, validator: (v) => requiredText(v) ?? moneyError(v, currency)),
        _field(_meetingPoint, 'Titik temu (opsional)', maxLength: 255),
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: AppSpace.s, children: [
          Expanded(
            child: _field(_lat, 'Lintang (opsional)',
                keyboardType: decimal, validator: (v) => _coordinate(v, 90, _lng)),
          ),
          Expanded(
            child: _field(_lng, 'Bujur (opsional)',
                keyboardType: decimal, validator: (v) => _coordinate(v, 180, _lat)),
          ),
        ]),
        BusyButton(label: _old == null ? 'Simpan draf' : 'Simpan perubahan', onPressed: _save),
      ]),
    );
  }
}

final _destinationsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
    (ref, query) async => (await ref.watch(apiClientProvider).getPage('/destinations', query: {
          if (query.isNotEmpty) 'q': query,
          'per_page': destinationPageSize,
        }))
            .items);

class _Destinations extends ConsumerStatefulWidget {
  const _Destinations();

  @override
  ConsumerState<_Destinations> createState() => _DestinationsState();
}

class _DestinationsState extends ConsumerState<_Destinations> {
  String _query = '';

  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Column(mainAxisSize: MainAxisSize.min, spacing: AppSpace.s, children: [
              TextField(
                decoration: const InputDecoration(labelText: 'Cari destinasi, lalu tekan enter'),
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => setState(() => _query = v.trim()),
              ),
              Flexible(
                child: AsyncView(
                  value: ref.watch(_destinationsProvider(_query)),
                  onRetry: () => ref.invalidate(_destinationsProvider(_query)),
                  builder: (items) => items.isEmpty
                      ? const EmptyState(icon: Icons.place_outlined, message: 'Destinasi tidak ditemukan.')
                      : SingleChildScrollView(
                          child: Column(children: [
                            for (final d in items)
                              ListTile(title: Text(text(d['name'])), onTap: () => Navigator.pop(context, d)),
                          ]),
                        ),
                ),
              ),
            ]),
          ),
        ),
      );
}
