import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import 'auth.dart';

String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

String? _email(String? v) => _required(v) ?? (v!.contains('@') ? null : 'Format email belum benar');

String? _newPassword(String? v) {
  final missing = _required(v);
  if (missing != null) return missing;
  if (v!.length < AppConfig.passwordMinLength) return 'Minimal ${AppConfig.passwordMinLength} karakter';
  if (v.length > AppConfig.passwordMaxLength) return 'Maksimal ${AppConfig.passwordMaxLength} karakter';
  return null;
}

String? _otp(String? v) => v?.length == AppConfig.otpLength ? null : 'Kodenya ${AppConfig.otpLength} angka';

const _ruleText = {'email': 'Format email belum benar', 'min': 'Terlalu pendek', 'max': 'Terlalu panjang'};

/// One request at a time, with the server's errors shown on the form.
mixin _Submit<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final formKey = GlobalKey<FormState>();
  bool busy = false;
  String? error;
  Map<String, String> fieldErrors = {};

  Future<bool> submit(Future<void> Function() action) async {
    if (busy || !formKey.currentState!.validate()) return false;
    setState(() {
      busy = true;
      error = null;
      fieldErrors = {};
    });
    try {
      await action();
      return true;
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          error = messageFor(e);
          fieldErrors = {for (final f in e.fields) f.field: _ruleText[f.rule] ?? 'Isian belum pas'};
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class _AuthPage extends StatelessWidget {
  const _AuthPage({required this.title, required this.formKey, required this.children, this.notice, this.backTo});

  final String title;
  final GlobalKey<FormState> formKey;
  final String? notice;
  final List<Widget> children;

  /// Where the system back button leads; these pages replace each other, so
  /// without it Android would close the app.
  final String? backTo;

  @override
  Widget build(BuildContext context) {
    final to = backTo;
    final theme = Theme.of(context);
    final page = Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.l),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppSpace.formWidth),
              child: Form(
                key: formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
                      if (notice != null) ...[
                        const SizedBox(height: AppSpace.m),
                        Text(notice!, textAlign: TextAlign.center),
                      ],
                      const SizedBox(height: AppSpace.l),
                      for (final child in children) ...[child, const SizedBox(height: AppSpace.m)],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (to == null) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(to);
      },
      child: page,
    );
  }
}

class _Error extends StatelessWidget {
  const _Error(this.message);
  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Text(message!,
              textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        );
}

Widget _codeField(TextEditingController controller) => TextFormField(
      controller: controller,
      decoration: const InputDecoration(labelText: 'Kode 6 angka'),
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(AppConfig.otpLength),
      ],
      validator: _otp,
    );

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginState();
}

class _LoginState extends ConsumerState<LoginScreen> with _Submit {
  final _id = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _id.dispose();
    _password.dispose();
    super.dispose();
  }

  void _send() => submit(() => ref.read(sessionProvider.notifier).login(_id.text.trim(), _password.text));

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return _AuthPage(
      title: 'Halo lagi!',
      notice: session is SignedOut ? session.notice : null,
      formKey: formKey,
      children: [
        TextFormField(
          controller: _id,
          decoration: InputDecoration(labelText: 'Email', errorText: fieldErrors['identifier']),
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          validator: _required,
        ),
        TextFormField(
          controller: _password,
          decoration: InputDecoration(labelText: 'Kata sandi', errorText: fieldErrors['password']),
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          onFieldSubmitted: (_) => _send(),
          validator: _required,
        ),
        _Error(error),
        FilledButton(onPressed: busy ? null : _send, child: const Text('Masuk')),
        TextButton(onPressed: () => context.go('/forgot-password'), child: const Text('Lupa kata sandi?')),
        TextButton(onPressed: () => context.go('/register'), child: const Text('Belum punya akun? Daftar')),
      ],
    );
  }
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterState();
}

class _RegisterState extends ConsumerState<RegisterScreen> with _Submit {
  final _name = TextEditingController();
  final _emailText = TextEditingController();
  final _password = TextEditingController();
  UserRole _role = UserRole.traveller;

  @override
  void dispose() {
    _name.dispose();
    _emailText.dispose();
    _password.dispose();
    super.dispose();
  }

  void _send() => submit(() => ref.read(sessionProvider.notifier).register(
        role: _role,
        name: _name.text.trim(),
        email: _emailText.text.trim(),
        password: _password.text,
      ));

  @override
  Widget build(BuildContext context) {
    return _AuthPage(
      backTo: '/login',
      title: 'Gabung Trevora',
      formKey: formKey,
      children: [
        SegmentedButton<UserRole>(
          segments: const [
            ButtonSegment(value: UserRole.traveller, label: Text('Aku traveller')),
            ButtonSegment(value: UserRole.tourGuide, label: Text('Aku pemandu')),
          ],
          selected: {_role},
          onSelectionChanged: (s) => setState(() => _role = s.first),
        ),
        TextFormField(
          controller: _name,
          decoration: InputDecoration(labelText: 'Nama', errorText: fieldErrors['name']),
          autofillHints: const [AutofillHints.name],
          textInputAction: TextInputAction.next,
          validator: _required,
        ),
        TextFormField(
          controller: _emailText,
          decoration: InputDecoration(labelText: 'Email', errorText: fieldErrors['email']),
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          validator: _email,
        ),
        TextFormField(
          controller: _password,
          decoration: InputDecoration(labelText: 'Kata sandi', errorText: fieldErrors['password']),
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          onFieldSubmitted: (_) => _send(),
          validator: _newPassword,
        ),
        _Error(error),
        FilledButton(onPressed: busy ? null : _send, child: const Text('Daftar')),
        TextButton(onPressed: () => context.go('/login'), child: const Text('Sudah punya akun? Masuk')),
      ],
    );
  }
}

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});
  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyState();
}

class _VerifyState extends ConsumerState<VerifyEmailScreen> with _Submit {
  final _code = TextEditingController();
  Timer? _timer;
  int _wait = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _send() => submit(() async {
        await ref.read(authRepositoryProvider).verifyEmail(_code.text);
        await ref.read(sessionProvider.notifier).reloadUser();
      });

  Future<void> _resend() async {
    setState(() => error = null);
    try {
      await ref.read(authRepositoryProvider).sendVerification();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => error = messageFor(e));
      if (e.code != 'OTP_COOLDOWN') return;
    }
    if (!mounted) return;
    setState(() => _wait = AppConfig.otpResendCooldown.inSeconds);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_wait <= 1) t.cancel();
      setState(() => _wait--);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return _AuthPage(
      backTo: '/',
      title: 'Cek emailmu',
      notice: session is SignedIn ? 'Kode dikirim ke ${session.user.email}.' : null,
      formKey: formKey,
      children: [
        _codeField(_code),
        _Error(error),
        FilledButton(onPressed: busy ? null : _send, child: const Text('Verifikasi')),
        TextButton(
          onPressed: _wait > 0 ? null : _resend,
          child: Text(_wait > 0 ? 'Kirim ulang ($_wait)' : 'Kirim ulang'),
        ),
        TextButton(onPressed: () => context.go('/'), child: const Text('Nanti saja')),
      ],
    );
  }
}

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotState();
}

class _ForgotState extends ConsumerState<ForgotPasswordScreen> with _Submit {
  final _emailText = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false;

  @override
  void dispose() {
    _emailText.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _request() async {
    final ok = await submit(() => ref.read(authRepositoryProvider).forgotPassword(_emailText.text.trim()));
    if (ok && mounted) setState(() => _codeSent = true);
  }

  Future<void> _reset() async {
    final ok = await submit(() => ref.read(authRepositoryProvider).resetPassword(
          email: _emailText.text.trim(),
          code: _code.text,
          newPassword: _password.text,
        ));
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kata sandi diganti. Silakan masuk.')));
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return _AuthPage(
      title: 'Lupa kata sandi',
      backTo: '/login',
      notice: _codeSent ? 'Kalau email itu terdaftar, kodenya sudah dikirim.' : null,
      formKey: formKey,
      children: [
        TextFormField(
          controller: _emailText,
          decoration: InputDecoration(labelText: 'Email', errorText: fieldErrors['email']),
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          readOnly: _codeSent,
          validator: _email,
        ),
        if (_codeSent) ...[
          _codeField(_code),
          TextFormField(
            controller: _password,
            decoration: InputDecoration(labelText: 'Kata sandi baru', errorText: fieldErrors['new_password']),
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            validator: _newPassword,
          ),
        ],
        _Error(error),
        FilledButton(
          onPressed: busy ? null : (_codeSent ? _reset : _request),
          child: Text(_codeSent ? 'Ganti kata sandi' : 'Kirim kode'),
        ),
        TextButton(onPressed: () => context.go('/login'), child: const Text('Kembali ke masuk')),
      ],
    );
  }
}
