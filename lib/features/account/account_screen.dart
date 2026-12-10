import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/upload.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';
import 'shared.dart';

const _exportName = 'trevora-data-export.json';
const _oldestBirthYear = 1900;
const _languages = {'id': 'Indonesia', 'en': 'English'};
final _e164 = RegExp(r'^\+[1-9]\d{6,14}$');

/// Browser download on web, "save as" dialog elsewhere.
final saveFileProvider = Provider<Future<void> Function(String, Uint8List)>(
    (_) => (name, bytes) => FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'application/json'));

/// The raw `GET /me` object: the session's `User` carries only part of it.
final meProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
    (ref) async => await ref.watch(apiClientProvider).get('/me') as Map<String, dynamic>);

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => FeaturePage(
        title: 'Edit akun',
        child: AsyncView(
          value: ref.watch(meProvider),
          onRetry: () => ref.invalidate(meProvider),
          builder: (me) => SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ProfileForm(me),
                const _PasswordForm(),
                const _Privacy(),
              ],
            ),
          ),
        ),
      );
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm(this.me);
  final Map<String, dynamic> me;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: _text('name'));
  late final _phone = TextEditingController(text: _text('phone_number'));
  late String _language = _text('preferred_language');
  late String? _country = widget.me['country_of_origin_id'] as String?;
  late DateTime? _birth = parseDate(widget.me['date_of_birth']);
  bool _busy = false;

  String _text(String key) => (widget.me[key] as String?) ?? '';

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// Only what changed: the backend ignores empty fields, and re-sending the
  /// phone number of this account is wasted work.
  Map<String, Object?> _changes() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final birth = _birth == null ? null : apiDate(_birth!);
    return {
      if (name.isNotEmpty && name != _text('name')) 'name': name,
      if (phone.isNotEmpty && phone != _text('phone_number')) 'phone_number': phone,
      if (_language.isNotEmpty && _language != _text('preferred_language')) 'preferred_language': _language,
      if (birth != null && birth != widget.me['date_of_birth']) 'date_of_birth': birth,
      if (_country != null && _country != widget.me['country_of_origin_id']) 'country_of_origin_id': _country,
    };
  }

  Future<void> _patch(Future<Map<String, Object?>?> Function() body, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final session = ref.read(sessionProvider.notifier);
    try {
      final changes = await body();
      if (changes == null) return;
      if (changes.isNotEmpty) {
        await ref.read(apiClientProvider).patch('/me', body: changes);
        if (!mounted) return;
        ref.invalidate(meProvider);
        await session.reloadUser();
      }
      if (mounted) showMessage(context, done);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    if (_form.currentState!.validate()) _patch(() async => _changes(), 'Profil disimpan.');
  }

  void _changePhoto() => _patch(() async {
        final file = await ref.read(pickFileProvider)(UploadPurpose.profilePhoto);
        if (file == null || !mounted) return null;
        final key = await ref.read(uploaderProvider).upload(UploadPurpose.profilePhoto, file);
        return {'profile_photo_key': key};
      }, 'Foto profil diganti.');

  @override
  Widget build(BuildContext context) {
    final photo = _text('profile_photo_url');
    final now = DateTime.now();
    return Section(
      title: 'Profil',
      children: [
        Center(
          child: CircleAvatar(
            radius: AppSpace.xl,
            foregroundImage: photo.isEmpty ? null : NetworkImage(photo),
            onForegroundImageError: photo.isEmpty ? null : (_, _) {},
            child: const Icon(Icons.person_rounded, size: AppSpace.xl),
          ),
        ),
        TextButton(onPressed: _busy ? null : _changePhoto, child: const Text('Ganti foto')),
        Text(_text('email'), textAlign: TextAlign.center),
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.m,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nama'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
              ),
              TextFormField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Nomor telepon'),
                keyboardType: TextInputType.phone,
                validator: (v) {
                  final phone = (v ?? '').trim();
                  return phone.isEmpty || _e164.hasMatch(phone) ? null : 'Format: +62 lalu nomor, tanpa spasi';
                },
              ),
              DropdownButtonFormField<String>(
                initialValue: _language.isEmpty ? null : _language,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Bahasa'),
                items: [
                  // A value set elsewhere stays selectable instead of crashing the dropdown.
                  for (final code in {..._languages.keys, if (_language.isNotEmpty) _language})
                    DropdownMenuItem(value: code, child: Text(_languages[code] ?? code)),
                ],
                onChanged: (v) => _language = v ?? _language,
              ),
              DateField(
                label: 'Tanggal lahir',
                value: _birth,
                first: DateTime(_oldestBirthYear),
                last: now,
                onChanged: (v) => setState(() => _birth = v),
              ),
              CountryField(label: 'Negara asal', value: _country, onChanged: (v) => setState(() => _country = v)),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('Simpan profil')),
            ],
          ),
        ),
      ],
    );
  }
}

class _PasswordForm extends ConsumerStatefulWidget {
  const _PasswordForm();

  @override
  ConsumerState<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends ConsumerState<_PasswordForm> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final session = ref.read(sessionProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(apiClientProvider).post('/auth/change-password',
          body: {'current_password': _current.text, 'new_password': _next.text});
      // The backend revoked every refresh token, this device's included.
      messenger.showSnackBar(const SnackBar(content: Text('Kata sandi diganti. Masuk lagi ya.')));
      await session.logout();
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label, String? Function(String) check) => TextFormField(
        controller: controller,
        obscureText: true,
        decoration: InputDecoration(labelText: label),
        validator: (v) => (v ?? '').isEmpty ? 'Wajib diisi' : check(v!),
      );

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: AppSpace.m),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          title: const Text('Ganti kata sandi'),
          shape: const Border(),
          childrenPadding: const EdgeInsets.all(AppSpace.m),
          children: [
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpace.m,
                children: [
                  _field(_current, 'Kata sandi sekarang', (_) => null),
                  _field(
                      _next,
                      'Kata sandi baru',
                      (v) => v.length < AppConfig.passwordMinLength || v.length > AppConfig.passwordMaxLength
                          ? '${AppConfig.passwordMinLength} sampai ${AppConfig.passwordMaxLength} karakter'
                          : null),
                  _field(_again, 'Ulangi kata sandi baru', (v) => v == _next.text ? null : 'Belum sama'),
                  const Text('Setelah diganti, kamu harus masuk lagi di semua perangkat.'),
                  FilledButton(onPressed: _busy ? null : _save, child: const Text('Simpan kata sandi')),
                ],
              ),
            ),
          ],
        ),
      );
}

class _Privacy extends ConsumerStatefulWidget {
  const _Privacy();

  @override
  ConsumerState<_Privacy> createState() => _PrivacyState();
}

class _PrivacyState extends ConsumerState<_Privacy> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } catch (_) {
      // A file dialog failure. Nothing is logged: the export holds private data.
      if (mounted) showMessage(context, 'Ada yang salah. Coba lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _export() => _run(() async {
        final save = ref.read(saveFileProvider);
        final data = await ref.read(apiClientProvider).get('/me/export');
        await save(_exportName, utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
        if (mounted) showMessage(context, 'Data kamu sudah diunduh. Simpan di tempat yang aman.');
      });

  void _logoutAll() => _run(() async {
        final session = ref.read(sessionProvider.notifier);
        final yes = await confirmDialog(context,
            title: 'Keluar dari semua perangkat?',
            message: 'Semua perangkat, termasuk yang ini, harus masuk lagi.',
            action: 'Keluar semua');
        if (!yes || !mounted) return;
        await ref.read(apiClientProvider).post('/auth/logout-all');
        await session.logout();
      });

  Future<void> _delete() async {
    final session = ref.read(sessionProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await showDialog<bool>(context: context, builder: (_) => const _DeleteDialog());
    if (deleted != true) return;
    messenger.showSnackBar(const SnackBar(content: Text('Akunmu sudah dihapus.')));
    await session.logout();
  }

  @override
  Widget build(BuildContext context) => Section(
        title: 'Privasi & keamanan',
        children: [
          const Text('File ekspor berisi data pribadimu, termasuk data sensitif seperti nomor paspor lengkap.'),
          OutlinedButton(onPressed: _busy ? null : _export, child: const Text('Unduh data pribadi')),
          OutlinedButton(onPressed: _busy ? null : _logoutAll, child: const Text('Keluar dari semua perangkat')),
          TextButton(
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Hapus akun'),
          ),
        ],
      );
}

class _DeleteDialog extends ConsumerStatefulWidget {
  const _DeleteDialog();

  @override
  ConsumerState<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends ConsumerState<_DeleteDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).post('/me/delete', body: {'password': _password.text});
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        // Leaving mid-request would delete the account without signing out here.
        canPop: !_busy,
        child: AlertDialog(
          title: const Text('Hapus akun?'),
          content: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpace.m,
                children: [
                  const Text('Akun, dokumen, dan fotomu dihapus permanen dan nggak bisa dikembalikan. '
                      'Catatan transaksi tetap disimpan tanpa identitasmu.'),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Kata sandi'),
                    validator: (v) => (v ?? '').isEmpty ? 'Wajib diisi' : null,
                  ),
                  if (_error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Batal')),
            TextButton(onPressed: _busy ? null : _delete, child: const Text('Hapus permanen')),
          ],
        ),
      );
}
