// Small pieces shared by the account and documents screens (one owner, two folders).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/upload.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';

/// Forms and lists read badly when stretched to the full content width.
const pageWidth = 640.0;

/// Overridable so widget tests never reach platform channels.
final pickFileProvider = Provider<Future<PickedFile?> Function(UploadPurpose)>((_) => pickFile);
final openUrlProvider = Provider<Future<bool> Function(Uri)>(
    (_) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

class Country {
  Country.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = (j['name'] as String?) ?? '-',
        iso3 = (j['iso_code'] as String?) ?? '',
        flag = (j['flag_emoji'] as String?) ?? '';

  final String id;
  final String name;
  final String iso3;
  final String flag;

  String get label => '$flag $name'.trim();
}

final countriesProvider = FutureProvider.autoDispose<List<Country>>((ref) async {
  final data = await ref.watch(apiClientProvider).get('/countries') as List;
  return [for (final c in data) Country.fromJson(c as Map<String, dynamic>)];
});

/// A calendar date as the API sends it (`YYYY-MM-DD`), or null.
DateTime? parseDate(Object? value) => value is String ? DateTime.tryParse(value) : null;

/// Keeps the last three characters, like the backend's own passport mask.
String maskNumber(String value) =>
    value.length <= 3 ? '***' : '*****${value.substring(value.length - 3)}';

/// Opens [url] only if it is a web address: the value comes from the server.
Future<void> openExternal(BuildContext context, WidgetRef ref, String url) async {
  final uri = Uri.tryParse(url);
  var done = false;
  if (uri != null && (uri.isScheme('https') || uri.isScheme('http'))) {
    done = await ref.read(openUrlProvider)(uri);
  }
  if (!done && context.mounted) showMessage(context, 'Tautannya nggak bisa dibuka.');
}

Future<bool> confirmDialog(BuildContext context,
        {required String title, required String message, required String action}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// A full page outside the shells.
class FeaturePage extends StatelessWidget {
  const FeaturePage({super.key, required this.title, required this.child, this.floatingActionButton});

  final String title;
  final Widget child;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        floatingActionButton: floatingActionButton,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: pageWidth), child: child),
          ),
        ),
      );
}

/// A titled card, the building block of the long pages here.
class Section extends StatelessWidget {
  const Section({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: AppSpace.m),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.m,
            children: [
              if (title != null) Text(title!, style: Theme.of(context).textTheme.titleMedium),
              ...children,
            ],
          ),
        ),
      );
}

/// Label above value, so long values wrap instead of overflowing.
class Info extends StatelessWidget {
  const Info(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: Theme.of(context).textTheme.labelMedium), Text(value)],
      );
}

class CountryField extends ConsumerWidget {
  const CountryField({super.key, required this.label, required this.value, required this.onChanged});

  final String label;

  /// Country id.
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final countries = ref.watch(countriesProvider);
    final list = countries.value;
    if (list == null) {
      return countries.hasError
          ? OutlinedButton(
              onPressed: () => ref.invalidate(countriesProvider),
              child: Text('$label: daftar negara gagal dimuat, coba lagi'))
          : const LinearProgressIndicator();
    }
    final selected = list.where((c) => c.id == value).firstOrNull;
    return _PickerField(
      label: label,
      text: selected?.label,
      icon: Icons.arrow_drop_down_rounded,
      onTap: () async {
        final id = await showDialog<String>(context: context, builder: (_) => _CountryDialog(list));
        if (id != null) onChanged(id);
      },
    );
  }
}

class _CountryDialog extends StatefulWidget {
  const _CountryDialog(this.countries);
  final List<Country> countries;

  @override
  State<_CountryDialog> createState() => _CountryDialogState();
}

class _CountryDialogState extends State<_CountryDialog> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final c in widget.countries)
        if (c.name.toLowerCase().contains(query.toLowerCase())) c,
    ];
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.m),
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(labelText: 'Cari negara'),
                onChanged: (v) => setState(() => query = v.trim()),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: found.length,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(found[i].label),
                    onTap: () => Navigator.pop(context, found[i].id),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.first,
    required this.last,
    required this.onChanged,
  });

  final String label;
  final DateTime? value;
  final DateTime first;
  final DateTime last;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) => _PickerField(
        label: label,
        text: value == null ? null : formatDate(value!),
        icon: Icons.calendar_today_rounded,
        onTap: () async {
          // The picker asserts that the initial date is inside the range.
          var initial = value ?? DateTime.now();
          if (initial.isBefore(first)) initial = first;
          if (initial.isAfter(last)) initial = last;
          final picked = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
          if (picked != null) onChanged(picked);
        },
      );
}

class _PickerField extends StatelessWidget {
  const _PickerField({required this.label, required this.text, required this.icon, required this.onTap});

  final String label;
  final String? text;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.field),
        child: InputDecorator(
          isEmpty: text == null,
          decoration: InputDecoration(labelText: label, suffixIcon: Icon(icon)),
          child: text == null ? null : Text(text!, overflow: TextOverflow.ellipsis),
        ),
      );
}
