import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../auth/auth.dart';
import 'common.dart';
import 'data.dart';

final _time = RegExp(r'^([01]?\d|2[0-3]):[0-5]\d$');

/// `HH:MM` padded, so two values compare as text.
String _pad(String value) => value.trim().padLeft(5, '0');

/// Adds an itinerary item to [day], or edits [item].
class ItemDialog extends ConsumerStatefulWidget {
  const ItemDialog({super.key, required this.trip, required this.day, this.item});

  final Trip trip;
  final int day;
  final ItineraryItem? item;

  @override
  ConsumerState<ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends ConsumerState<ItemDialog> {
  final _form = GlobalKey<FormState>();
  late final ItineraryItem? _old = widget.item;
  late final _title = TextEditingController(text: _old?.title);
  late final _start = TextEditingController(text: _old?.start);
  late final _end = TextEditingController(text: _old?.end);
  late final _notes = TextEditingController(text: _old?.notes);
  late int _day = widget.day;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_title, _start, _end, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _checkTime(String? value, String? old) {
    final text = (value ?? '').trim();
    // The server ignores a missing time and has no way to remove one.
    if (text.isEmpty) return old == null ? null : 'Jam nggak bisa dikosongkan';
    return _time.hasMatch(text) ? null : 'Pakai format JJ:MM';
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final old = _old;
    final title = _title.text.trim(), notes = _notes.text.trim();
    final start = _start.text.trim().isEmpty ? null : _pad(_start.text);
    final end = _end.text.trim().isEmpty ? null : _pad(_end.text);
    // Any save marks the day as hand edited, which keeps the AI away from it.
    if (old != null &&
        _day == widget.day &&
        title == old.title &&
        start == old.start &&
        end == old.end &&
        notes == (old.notes ?? '')) {
      return Navigator.pop(context);
    }
    final body = {
      'day_number': _day,
      'title': title,
      'start_time': ?start,
      'end_time': ?end,
      if (notes.isNotEmpty || old?.notes != null) 'notes': notes,
    };
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      old == null
          ? await api.post('/trips/${widget.trip.id}/itinerary/items', body: body)
          : await api.patch('/itinerary-items/${old.id}', body: body);
      if (!mounted) return;
      ref.invalidate(tripProvider(widget.trip.id));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tripError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpace.m);
    final start = widget.trip.start;
    // Closing mid-save would leave the page behind showing the old itinerary.
    return PopScope(
      canPop: !_busy,
      child: _dialog(context, gap, start),
    );
  }

  Widget _dialog(BuildContext context, Widget gap, DateTime? start) {
    return AlertDialog(
      scrollable: true,
      title: Text(_old == null ? 'Tambah kegiatan' : 'Ubah kegiatan'),
      content: SizedBox(
        width: AppSpace.formWidth,
        child: Form(
          key: _form,
          child: Column(
            children: [
              DropdownButtonFormField<int>(
                initialValue: _day,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Hari'),
                items: [
                  for (var n = 1; n <= widget.trip.days || n <= widget.day; n++)
                    DropdownMenuItem(
                      value: n,
                      child: Text(start == null
                          ? 'Hari $n'
                          : 'Hari $n · ${formatDate(DateTime(start.year, start.month, start.day + n - 1))}'),
                    ),
                ],
                onChanged: (v) => _day = v ?? _day,
              ),
              gap,
              TextFormField(
                controller: _title,
                maxLength: maxTitleLength,
                decoration: const InputDecoration(labelText: 'Nama kegiatan'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
              ),
              TextFormField(
                controller: _start,
                keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(labelText: 'Jam mulai (JJ:MM)'),
                validator: (v) => _checkTime(v, _old?.start),
              ),
              gap,
              TextFormField(
                controller: _end,
                keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(labelText: 'Jam selesai (JJ:MM)'),
                validator: (v) {
                  final error = _checkTime(v, _old?.end);
                  if (error != null || (v ?? '').trim().isEmpty || !_time.hasMatch(_start.text.trim())) return error;
                  return _pad(v!).compareTo(_pad(_start.text)) <= 0 ? 'Harus setelah jam mulai' : null;
                },
              ),
              gap,
              TextFormField(
                controller: _notes,
                maxLength: maxNotesLength,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(labelText: 'Catatan'),
              ),
              if (_error case final error?)
                Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(style: inlineButton, onPressed: _busy ? null : _save, child: const Text('Simpan')),
      ],
    );
  }
}
