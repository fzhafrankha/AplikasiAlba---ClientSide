import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trevora/core/api.dart';
import 'package:trevora/core/tokens.dart';
import 'package:trevora/features/auth/auth.dart';
import 'package:trevora/main.dart';
import 'package:trevora/shell/router.dart';
import 'package:trevora/shell/splash_screen.dart';

import 'session_test.dart' show FakeRepo, setUpSession, user;
import 'tokens_test.dart' show tokens;

Future<(ProviderContainer, FakeRepo)> pumpApp(
  WidgetTester tester, {
  Tokens? stored,
  UserRole role = UserRole.traveller,
  bool verified = true,
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final (c, repo, _) = setUpSession(stored);
  repo.current = user(role, verified);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const TrevoraApp()));
  await c.read(sessionProvider.notifier).restore();
  await tester.pumpAndSettle();
  return (c, repo);
}

Future<void> fill(WidgetTester tester, String label, String text) =>
    tester.enterText(find.widgetWithText(TextFormField, label), text);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder button(String label) => find.widgetWithText(FilledButton, label);

void main() {
  testWidgets('system back from email verification goes home', (tester) async {
    final (c, _) = await pumpApp(tester, stored: tokens('a'), verified: false);
    c.read(routerProvider).go('/verify-email');
    await tester.pumpAndSettle();
    expect(button('Verifikasi'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(button('Verifikasi'), findsNothing);
  });

  testWidgets('system back from register and forgot password returns to login', (tester) async {
    await pumpApp(tester);
    for (final link in ['Belum punya akun? Daftar', 'Lupa kata sandi?']) {
      await tap(tester, find.text(link));
      expect(button('Masuk'), findsNothing);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(button('Masuk'), findsOneWidget);
    }
  });

  group('redirectFor', () {
    final traveller = SignedIn(user());
    final guide = SignedIn(user(UserRole.tourGuide));
    String? go(SessionState s, String path) => redirectFor(s, Uri.parse(path));

    test('keeps the deep link while loading', () {
      expect(go(const SessionLoading(), '/t/chat'), '/splash?from=%2Ft%2Fchat');
      expect(go(traveller, '/splash?from=%2Ft%2Fchat'), '/t/chat');
    });
    test('guards signed out and wrong role', () {
      expect(go(const SignedOut(), '/g/home'), '/login');
      expect(go(const SignedOut(), '/login'), isNull);
      expect(go(traveller, '/g/home'), '/t/home');
      expect(go(guide, '/t/home'), '/g/home');
      expect(go(traveller, '/login'), '/t/home');
    });
    test('a reload keeps the query of the deep link', () {
      final splash = go(const SessionLoading(), '/t/guides?destination_id=7')!;
      expect(go(traveller, splash), '/t/guides?destination_id=7');
    });
    test('verification returns to where it was asked for', () {
      expect(go(traveller, '/verify-email?from=%2Ft%2Fbook%2Fs1'), '/t/book/s1');
      expect(go(traveller, '/verify-email?from=%2Fg%2Fhome'), '/t/home');
    });
    test('a reload keeps an unverified user on verification', () {
      final unverified = SignedIn(user(UserRole.traveller, false));
      final splash = go(const SessionLoading(), '/verify-email')!;
      expect(go(unverified, splash), '/verify-email');
    });
    test('a reload keeps where verification was asked from', () {
      final unverified = SignedIn(user(UserRole.traveller, false));
      const page = '/verify-email?from=%2Ft%2Fbook%2Fs1';
      expect(go(unverified, go(const SessionLoading(), page)!), page);
    });
    test('ignores a foreign from', () {
      expect(go(traveller, '/splash?from=https%3A%2F%2Fevil.example'), '/t/home');
    });
    test('sends a fresh unverified account to verification', () {
      expect(go(SignedIn(user(UserRole.traveller, false)), '/register'), '/verify-email');
      expect(go(traveller, '/verify-email'), '/t/home');
    });
  });

  testWidgets('splash is labelled TREVORA', (tester) async {
    final handle = tester.ensureSemantics();
    final (c, _, _) = setUpSession();
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const MaterialApp(home: SplashScreen())));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('TREVORA'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('framework widgets speak Indonesian', (tester) async {
    await pumpApp(tester, stored: tokens('a'));
    final context = tester.element(find.byType(NavigationBar));
    expect(MaterialLocalizations.of(context).cancelButtonLabel, 'Batal');
  });

  testWidgets('narrow screen uses a bottom bar with traveller tabs', (tester) async {
    await pumpApp(tester, stored: tokens('a'));
    for (final label in ['Beranda', 'Jelajah', 'Trip', 'Chat', 'Profil']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)), findsOneWidget);
    }
  });

  testWidgets('wide screen uses a rail with guide tabs', (tester) async {
    await pumpApp(tester, stored: tokens('a'), role: UserRole.tourGuide, size: const Size(1200, 900));
    for (final label in ['Beranda', 'Jadwal', 'Booking', 'Chat', 'Profil']) {
      expect(find.descendant(of: find.byType(NavigationRail), matching: find.text(label)), findsOneWidget);
    }
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('empty login shows field errors and calls nothing', (tester) async {
    final (_, repo) = await pumpApp(tester);
    await tap(tester, button('Masuk'));
    expect(find.text('Wajib diisi'), findsNWidgets(2));
    expect(repo.calls, isEmpty);
  });

  testWidgets('login button is disabled while pending, then shows the error', (tester) async {
    final (_, repo) = await pumpApp(tester);
    repo.gate = Completer<void>();
    repo.error = const ApiException('INVALID_CREDENTIALS');
    await fill(tester, 'Email', 'a@b.test');
    await fill(tester, 'Kata sandi', 'salah-sekali');
    await tester.tap(button('Masuk'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    repo.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Email atau kata sandi salah.'), findsOneWidget);
  });

  testWidgets('register rejects a short password and sends the guide role', (tester) async {
    final (c, repo) = await pumpApp(tester);
    await tap(tester, find.text('Belum punya akun? Daftar'));
    await tap(tester, find.text('Aku pemandu'));
    await fill(tester, 'Nama', 'Budi');
    await fill(tester, 'Email', 'budi@b.test');
    await fill(tester, 'Kata sandi', 'pendek');
    await tap(tester, button('Daftar'));
    expect(find.text('Minimal 8 karakter'), findsOneWidget);
    expect(repo.calls, isEmpty);
    await fill(tester, 'Kata sandi', 'cukup-panjang');
    await tap(tester, button('Daftar'));
    expect(repo.calls, ['register tour_guide budi@b.test']);
    expect(c.read(sessionProvider), isA<SignedIn>());
    expect(button('Verifikasi'), findsOneWidget);
  });

  testWidgets('verify email wants six digits and cools down resend', (tester) async {
    final (_, repo) = await pumpApp(tester, stored: tokens('a'), verified: false);
    await tap(tester, find.text('Profil'));
    await tap(tester, button('Verifikasi email'));
    await fill(tester, 'Kode 6 angka', '12345');
    await tap(tester, button('Verifikasi'));
    expect(find.text('Kodenya 6 angka'), findsOneWidget);

    repo.error = const ApiException('OTP_COOLDOWN');
    await tester.tap(find.text('Kirim ulang'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Kirim ulang ('), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Kirim ulang (59)')).onPressed, isNull);
  });

  testWidgets('forgot password goes from email to code and new password', (tester) async {
    final (_, repo) = await pumpApp(tester);
    await tap(tester, find.text('Lupa kata sandi?'));
    await fill(tester, 'Email', 'a@b.test');
    await tap(tester, button('Kirim kode'));
    await fill(tester, 'Kode 6 angka', '123456');
    await fill(tester, 'Kata sandi baru', 'sandi-baru-1');
    await tap(tester, button('Ganti kata sandi'));
    expect(repo.calls, ['forgotPassword a@b.test', 'resetPassword a@b.test 123456']);
    expect(button('Masuk'), findsOneWidget);
  });
}
