import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/features/account/account_screen.dart';
import 'package:trevora/features/account/routes.dart';
import 'package:trevora/features/auth/auth.dart';

import 'session_test.dart' show user;
import 'support.dart';

class FakeSession extends SessionController {
  FakeSession(this._user);
  final User _user;
  int logouts = 0;

  @override
  SessionState build() => SignedIn(_user);

  @override
  Future<void> logout() async {
    logouts++;
    state = const SignedOut();
  }

  @override
  Future<void> reloadUser() async {}
}

const countries = [
  {'id': 'c-id', 'name': 'Indonesia', 'iso_code': 'IDN', 'flag_emoji': '🇮🇩'},
  {'id': 'c-jp', 'name': 'Jepang', 'iso_code': 'JPN', 'flag_emoji': '🇯🇵'},
];

Map<String, Object?> me([Map<String, Object?> more = const {}]) => {
      'name': 'Siti Aminah',
      'email': 'siti@trevora.test',
      'phone_number': null,
      'preferred_language': 'id',
      'date_of_birth': null,
      'country_of_origin_id': null,
      'profile_photo_url': '',
      'profile': {'passport_country_id': null},
      ...more,
    };

void main() {
  late List<String> calls;
  late List<Object?> bodies;
  late FakeSession session;

  setUp(() {
    calls = [];
    bodies = [];
    session = FakeSession(user());
  });

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    ResponseBody? Function(RequestOptions)? handler,
    Future<void> Function(String, Uint8List)? save,
    Size size = const Size(400, 900),
  }) =>
      pumpScreen(
        tester,
        screen,
        size: size,
        overrides: [
          sessionProvider.overrideWith(() => session),
          if (save != null) saveFileProvider.overrideWithValue(save),
        ],
        handler: (o) {
          calls.add('${o.method} ${o.path}');
          bodies.add(o.data);
          final custom = handler?.call(o);
          if (custom != null) return custom;
          if (o.path == '/countries') return ok(countries);
          if (o.path == '/me') return ok(me());
          return ok({});
        },
      );

  Future<void> press(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('profile tab offers traveller links and makes no request', (tester) async {
    await pump(tester, const ProfileTab());
    for (final label in ['Edit akun', 'Dokumen perjalanan', 'Cek visa', 'Paspor', 'Keluar']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Verifikasi email'), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('guide profile tab has no traveller-only links', (tester) async {
    session = FakeSession(user(UserRole.tourGuide, false));
    await pump(tester, const ProfileTab());
    expect(find.text('Edit akun'), findsOneWidget);
    expect(find.text('Verifikasi email'), findsOneWidget);
    for (final label in ['Dokumen perjalanan', 'Cek visa', 'Paspor']) {
      expect(find.text(label), findsNothing);
    }
    await press(tester, find.text('Edit akun'));
    expect(find.text('/g/account'), findsOneWidget);
  });

  testWidgets('saving sends only the changed fields', (tester) async {
    await pump(tester, const AccountScreen());
    await tester.enterText(field('Nama'), 'Siti Baru');
    await tester.enterText(field('Nomor telepon'), '+6281234567890');
    await press(tester, find.text('Simpan profil'));
    final i = calls.indexOf('PATCH /me');
    expect(bodies[i], {'name': 'Siti Baru', 'phone_number': '+6281234567890'});
  });

  testWidgets('a bad phone number is rejected before any request', (tester) async {
    await pump(tester, const AccountScreen());
    await tester.enterText(field('Nomor telepon'), '0812');
    await press(tester, find.text('Simpan profil'));
    expect(calls, isNot(contains('PATCH /me')));
    expect(find.textContaining('Format: +62'), findsOneWidget);
  });

  testWidgets('failed load shows retry', (tester) async {
    await pump(tester, const AccountScreen(), handler: (o) => o.path == '/me' ? apiFail('BAD_RESPONSE', 500) : null);
    expect(find.text('Coba lagi'), findsOneWidget);
  });

  testWidgets('wrong current password keeps the session', (tester) async {
    await pump(tester, const AccountScreen(),
        handler: (o) => o.path == '/auth/change-password' ? apiFail('INVALID_PASSWORD', 401) : null);
    await press(tester, find.text('Ganti kata sandi'));
    await tester.enterText(field('Kata sandi sekarang'), 'salah-sekali');
    await tester.enterText(field('Kata sandi baru'), 'baru-sekali-1');
    await tester.enterText(field('Ulangi kata sandi baru'), 'baru-sekali-1');
    await press(tester, find.text('Simpan kata sandi'));
    expect(find.text('Kata sandinya salah.'), findsOneWidget);
    expect(session.logouts, 0);
  });

  testWidgets('a new password signs out', (tester) async {
    await pump(tester, const AccountScreen());
    await press(tester, find.text('Ganti kata sandi'));
    await tester.enterText(field('Kata sandi sekarang'), 'lama-sekali-1');
    await tester.enterText(field('Kata sandi baru'), 'baru-sekali-1');
    await tester.enterText(field('Ulangi kata sandi baru'), 'beda-sekali-1');
    await press(tester, find.text('Simpan kata sandi'));
    expect(calls, isNot(contains('POST /auth/change-password')));
    await tester.enterText(field('Ulangi kata sandi baru'), 'baru-sekali-1');
    await press(tester, find.text('Simpan kata sandi'));
    expect(bodies[calls.indexOf('POST /auth/change-password')],
        {'current_password': 'lama-sekali-1', 'new_password': 'baru-sekali-1'});
    expect(session.logouts, 1);
  });

  testWidgets('logout everywhere asks first', (tester) async {
    await pump(tester, const AccountScreen());
    await press(tester, find.text('Keluar dari semua perangkat'));
    await press(tester, find.text('Batal'));
    expect(calls, isNot(contains('POST /auth/logout-all')));
    await press(tester, find.text('Keluar dari semua perangkat'));
    await press(tester, find.text('Keluar semua'));
    expect(calls, contains('POST /auth/logout-all'));
    expect(session.logouts, 1);
  });

  testWidgets('delete account needs a password and shows why it was refused', (tester) async {
    var refuse = true;
    await pump(tester, const AccountScreen(), handler: (o) {
      if (o.path != '/me/delete') return null;
      return refuse ? apiFail('HAS_ACTIVE_BOOKINGS', 422) : ok({'deleted': true});
    });
    await press(tester, find.text('Hapus akun'));
    await press(tester, find.text('Hapus permanen'));
    expect(calls, isNot(contains('POST /me/delete')));
    await tester.enterText(field('Kata sandi'), 'sandi-panjang');
    await press(tester, find.text('Hapus permanen'));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(session.logouts, 0);
    refuse = false;
    await press(tester, find.text('Hapus permanen'));
    expect(bodies[calls.lastIndexOf('POST /me/delete')], {'password': 'sandi-panjang'});
    expect(session.logouts, 1);
  });

  testWidgets('export saves the server data as a JSON file', (tester) async {
    String? name;
    Map<String, dynamic>? saved;
    await pump(
      tester,
      const AccountScreen(),
      handler: (o) => o.path == '/me/export' ? ok({'account': {'name': 'Siti'}}) : null,
      save: (n, bytes) async {
        name = n;
        saved = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      },
    );
    await press(tester, find.text('Unduh data pribadi'));
    expect(name, 'trevora-data-export.json');
    expect(saved, {'account': {'name': 'Siti'}});
  });

  testWidgets('wide screen and long values do not overflow', (tester) async {
    await pump(tester, const AccountScreen(),
        size: const Size(1200, 900),
        handler: (o) => o.path == '/me' ? ok(me({'name': 'Nama ' * 30, 'preferred_language': 'fr'})) : null);
    expect(find.text('Simpan profil'), findsOneWidget);
  });
}
