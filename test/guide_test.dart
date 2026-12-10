import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/upload.dart';
import 'package:trevora/features/guide/data.dart';
import 'package:trevora/features/guide/earnings_screen.dart';
import 'package:trevora/features/guide/home_screen.dart';
import 'package:trevora/features/guide/profile_screen.dart';
import 'package:trevora/features/guide/schedule_detail_screen.dart';
import 'package:trevora/features/guide/schedule_form_screen.dart';
import 'package:trevora/features/guide/schedules_screen.dart';

import 'support.dart';

typedef Sent = ({String method, String path, Object? data, Map<String, dynamic> query});

/// Records every request and answers by `METHOD path`.
class Api {
  Api(this.routes);

  final Map<String, ResponseBody Function(RequestOptions)> routes;
  final sent = <Sent>[];

  ResponseBody call(RequestOptions o) {
    sent.add((method: o.method, path: o.path, data: o.data, query: o.queryParameters));
    final route = routes['${o.method} ${o.path}'];
    return route == null ? apiFail('NOT_FOUND', 404) : route(o);
  }

  List<Sent> of(String method) => [
        for (final s in sent)
          if (s.method == method) s,
      ];
}

Map<String, Object?> profile({String status = 'verified', String note = '', String? bank}) => {
      'id': 'g1',
      'name': 'Alex Tanaka',
      'photo_url': '',
      'bio': 'Pemandu Tokyo',
      'experience_years': 5,
      'languages': ['en', 'id'],
      'certifications': <String>[],
      'base_price_per_day': null,
      'currency': 'IDR',
      'rating_avg': '0',
      'rating_count': 0,
      'verification_status': status,
      'verification_note': note,
      'bank_account_masked': bank,
    };

ResponseBody me({String status = 'verified', String note = '', String? bank}) =>
    ok({'id': 'u1', 'profile': profile(status: status, note: note, bank: bank)});

Map<String, Object?> schedule({String id = 's1', String status = 'draft', int booked = 0, String title = 'Tur Tokyo'}) => {
      'id': id,
      'destination_id': 'd1',
      'destination_name': 'Tokyo',
      'title': title,
      'description': null,
      'category': null,
      'date': '2027-01-20',
      'start_time': '09:00',
      'end_time': '17:00',
      'timezone': 'Asia/Tokyo',
      'capacity': 3,
      'booked_count': booked,
      'remaining': 3 - booked,
      'price': '1500000',
      'currency': 'IDR',
      'meeting_point': 'Shibuya',
      'meeting_point_lat': null,
      'meeting_point_lng': null,
      'status': status,
    };

ResponseBody participants([List<Object?> bookings = const []]) =>
    ok({'total_people': 0, 'bookings': bookings});

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextFormField, label);

bool enabled(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>())).enabled;

void main() {
  group('home', () {
    Api dashboard() => Api({
          'GET /me/dashboard': (_) => ok({
                'profile': {'name': 'Alex Tanaka', 'profile': profile(status: 'unsubmitted')},
                'upcoming_schedules': [schedule(status: 'published', title: 'Tur Tokyo yang judulnya sangat panjang sekali ' * 2)],
                'recent_bookings': [
                  {
                    'id': 'b1',
                    'status': 'awaiting_verification',
                    'participant_count': 1,
                    'total_price': '1500000',
                    'currency': 'IDR',
                    'traveller': {'name': 'Siti A.'},
                    'schedule': null,
                  },
                ],
                'earnings': [
                  {'currency': 'IDR', 'pending': '1000', 'available': '2000', 'paid_out': '0'},
                  {'currency': 'USD', 'pending': '5', 'available': '7.5', 'paid_out': '0'},
                ],
                'unread_notifications': 3,
              }),
        });

    testWidgets('a cancelled tour is not listed as upcoming', (tester) async {
      final api = Api({
        'GET /me/dashboard': (_) => ok({
              'profile': {'name': 'Alex Tanaka', 'profile': profile()},
              'upcoming_schedules': [schedule(status: 'cancelled', title: 'Tur batal')],
            }),
      });
      await pumpScreen(tester, const GuideHomeScreen(), handler: api.call);
      expect(find.text('Tur batal'), findsNothing);
      expect(find.text('Belum ada jadwal mendatang.'), findsOneWidget);
    });

    testWidgets('shows server data per currency and links out', (tester) async {
      await pumpScreen(tester, const GuideHomeScreen(), handler: dashboard().call);
      expect(find.textContaining('Belum diverifikasi'), findsOneWidget);
      expect(find.textContaining('Siti A.'), findsOneWidget);
      expect(find.text('IDR 2.000'), findsOneWidget);
      expect(find.text('USD 7,50'), findsOneWidget);
      expect(find.textContaining('Menunggu verifikasi'), findsOneWidget);
      expect(find.text('Notifikasi (3)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tapOn(tester, find.text('Notifikasi (3)'));
      expect(find.text('/g/notifications'), findsOneWidget);
    });

    testWidgets('fits a wide screen', (tester) async {
      await pumpScreen(tester, const GuideHomeScreen(), handler: dashboard().call, size: const Size(1200, 900));
      expect(tester.takeException(), isNull);
    });

    testWidgets('null fields render as empty states', (tester) async {
      await pumpScreen(tester, const GuideHomeScreen(), handler: (_) => ok(<String, Object?>{}));
      expect(find.text('Belum ada jadwal mendatang.'), findsOneWidget);
      expect(find.text('Belum ada booking.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('error offers a retry', (tester) async {
      var calls = 0;
      await pumpScreen(tester, const GuideHomeScreen(), handler: (_) {
        calls++;
        return calls == 1 ? apiFail('INTERNAL_ERROR', 500) : ok(<String, Object?>{});
      });
      await tapOn(tester, find.text('Coba lagi'));
      expect(find.text('Belum ada booking.'), findsOneWidget);
    });
  });

  group('profile and KYC', () {
    testWidgets('rejected shows the note; KYC needs an ID card', (tester) async {
      final api = Api({'GET /me': (_) => me(status: 'rejected', note: 'Foto KTP buram')});
      await pumpScreen(tester, const GuideProfileScreen(), handler: api.call);
      expect(find.textContaining('Foto KTP buram'), findsOneWidget);
      await tester.ensureVisible(find.text('Ajukan verifikasi'));
      await tester.enterText(field('Nama bank'), 'BCA');
      await tester.enterText(field('Nomor rekening'), '1234567890');
      await tester.enterText(field('Nama pemilik rekening'), 'Alex Tanaka');
      await tapOn(tester, find.text('Ajukan verifikasi'));
      expect(find.text('Lampirkan minimal satu KTP atau paspor.'), findsOneWidget);
      expect(api.of('POST'), isEmpty);
    });

    testWidgets('KYC uploads the ID card and sends its key with the account', (tester) async {
      final api = Api({
        'GET /me': (_) => me(status: 'unsubmitted'),
        'POST /uploads/presign': (_) => ok({'upload_url': 'http://s3.test/put', 'file_key': 'private/guide-kyc/u1/a.jpg'}),
        'POST /me/tourguide-profile/verification': (_) => ok(profile(status: 'pending')),
      });
      await pumpScreen(
        tester,
        const GuideProfileScreen(),
        handler: api.call,
        overrides: [
          guidePickFileProvider.overrideWithValue(
              (_) async => PickedFile(name: 'ktp.jpg', contentType: 'image/jpeg', bytes: Uint8List(3))),
          uploaderProvider.overrideWith(
              (ref) => Uploader(fakeApi(api.call), Dio()..httpClientAdapter = FakeAdapter((_) => jsonBody({})))),
        ],
      );
      await tapOn(tester, find.text('Tambah KTP / paspor'));
      expect(find.text('ktp.jpg'), findsOneWidget);
      await tester.ensureVisible(field('Nama bank'));
      await tester.enterText(field('Nama bank'), 'BCA');
      await tester.enterText(field('Nomor rekening'), '1234 567890');
      await tester.enterText(field('Nama pemilik rekening'), 'Alex Tanaka');
      await tapOn(tester, find.text('Ajukan verifikasi'));
      final body = api.of('POST').last.data as Map;
      expect(body['documents'], [
        {'type': 'id_card', 'file_key': 'private/guide-kyc/u1/a.jpg'},
      ]);
      expect(body['bank_account'], {'bank_name': 'BCA', 'account_number': '1234567890', 'account_holder': 'Alex Tanaka'});
    });

    testWidgets('verified guide sees a masked account and changes it with PUT', (tester) async {
      final api = Api({
        'GET /me': (_) => me(bank: 'BCA ******7890 a.n. Alex Tanaka'),
        'PUT /me/tourguide-profile/bank-account': (_) => ok(profile()),
      });
      await pumpScreen(tester, const GuideProfileScreen(), handler: api.call);
      expect(find.textContaining('******7890'), findsOneWidget);
      expect(find.text('Ajukan verifikasi'), findsNothing);
      await tester.ensureVisible(field('Nama bank'));
      await tester.enterText(field('Nama bank'), 'BNI');
      await tester.enterText(field('Nomor rekening'), '99887766');
      await tester.enterText(field('Nama pemilik rekening'), 'Alex Tanaka');
      await tapOn(tester, find.text('Simpan rekening'));
      expect(api.of('PUT').single.data, {'bank_name': 'BNI', 'account_number': '99887766', 'account_holder': 'Alex Tanaka'});
      expect(find.text('99887766'), findsNothing);
    });

    testWidgets('profile save sends numbers and language codes', (tester) async {
      final api = Api({
        'GET /me': (_) => me(),
        'PATCH /me/tourguide-profile': (_) => ok(profile()),
      });
      await pumpScreen(tester, const GuideProfileScreen(), handler: api.call);
      await tester.enterText(field('Harga dasar per hari (opsional)'), '750000');
      await tapOn(tester, find.widgetWithText(FilterChip, 'Jepang'));
      await tapOn(tester, find.text('Simpan profil'));
      final body = api.of('PATCH').single.data as Map;
      expect(body['base_price_per_day'], 750000);
      expect(body['languages'], ['en', 'id', 'ja']);
      expect(body['experience_years'], 5);
      expect(body['currency'], 'IDR');
    });
  });

  group('schedules', () {
    testWidgets('empty state, status filter and load more', (tester) async {
      final api = Api({
        'GET /me/tour-schedules': (o) {
          if (o.queryParameters['status'] == 'draft') return ok(<Object?>[], meta: {'total': 0});
          final page = o.queryParameters['page'] as int;
          return ok([schedule(id: 's$page', title: 'Tur $page')], meta: {'page': page, 'per_page': 1, 'total': 2});
        },
      });
      await pumpScreen(tester, const GuideSchedulesScreen(), handler: api.call);
      await tapOn(tester, find.text('Muat lagi'));
      expect(find.text('Tur 1'), findsOneWidget);
      expect(find.text('Tur 2'), findsOneWidget);
      expect(find.text('Muat lagi'), findsNothing);
      await tapOn(tester, find.widgetWithText(ChoiceChip, 'Draf'));
      expect(find.text('Belum ada jadwal di sini.'), findsOneWidget);
    });

    testWidgets('long text does not overflow at 400 or 1200 px', (tester) async {
      final long = 'Jalan santai keliling kota lama sambil jajan ' * 3;
      final api = Api({
        'GET /me': (_) => me(),
        'GET /me/tour-schedules': (_) => ok([schedule(title: long)]),
        'GET /tour-schedules/s1': (_) => ok(schedule(title: long, status: 'published')),
        'GET /tour-schedules/s1/registered-travellers': (_) => participants(),
      });
      for (final size in const [Size(400, 900), Size(1200, 900)]) {
        for (final screen in const [
          GuideSchedulesScreen(),
          ScheduleDetailScreen(id: 's1'),
          ScheduleFormScreen(id: 's1'),
          GuideProfileScreen(),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await pumpScreen(tester, screen, handler: api.call, size: size);
          expect(tester.takeException(), isNull, reason: '$screen $size');
        }
      }
    });

    testWidgets('a failed profile load leaves publishing to the server', (tester) async {
      final api = Api({
        'GET /tour-schedules/s1': (_) => ok(schedule()),
        'GET /tour-schedules/s1/registered-travellers': (_) => participants(),
      });
      await pumpScreen(tester, const ScheduleDetailScreen(id: 's1'), handler: api.call);
      expect(enabled(tester, 'Publikasikan'), isTrue);
      expect(find.textContaining('setelah akunmu terverifikasi'), findsNothing);
      // No coordinates from the server means no route link.
      expect(find.text('Buka rute'), findsNothing);
    });

    testWidgets('unverified guide cannot publish', (tester) async {
      final api = Api({
        'GET /me': (_) => me(status: 'pending'),
        'GET /tour-schedules/s1': (_) => ok(schedule()),
        'GET /tour-schedules/s1/registered-travellers': (_) => participants(),
      });
      await pumpScreen(tester, const ScheduleDetailScreen(id: 's1'), handler: api.call);
      expect(enabled(tester, 'Publikasikan'), isFalse);
      expect(find.textContaining('setelah akunmu terverifikasi'), findsOneWidget);
      expect(find.text('Belum ada peserta.'), findsOneWidget);
    });

    testWidgets('a double tap publishes once', (tester) async {
      final api = Api({
        'GET /me': (_) => me(),
        'GET /tour-schedules/s1': (_) => ok(schedule()),
        'GET /tour-schedules/s1/registered-travellers': (_) => participants(),
        'POST /tour-schedules/s1/publish': (_) => ok(schedule(status: 'published')),
      });
      await pumpScreen(tester, const ScheduleDetailScreen(id: 's1'), handler: api.call);
      await tester.ensureVisible(find.text('Publikasikan'));
      await tester.tap(find.text('Publikasikan'));
      await tester.tap(find.text('Publikasikan'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(api.of('POST'), hasLength(1));
    });

    testWidgets('cancel needs a reason and warns about the refund', (tester) async {
      final api = Api({
        'GET /me': (_) => me(),
        'GET /tour-schedules/s1': (_) => ok(schedule(status: 'published', booked: 1)),
        'GET /tour-schedules/s1/registered-travellers': (_) => participants([
              {'booking_id': 'b1', 'traveller_display_name': 'Siti A.', 'participant_count': 1, 'status': 'confirmed'},
            ]),
        'POST /tour-schedules/s1/cancel': (_) => ok(schedule(status: 'cancelled')),
      });
      await pumpScreen(tester, const ScheduleDetailScreen(id: 's1'), handler: api.call);
      expect(find.textContaining('Siti A.'), findsOneWidget);
      await tapOn(tester, find.text('Batalkan jadwal'));
      expect(find.textContaining('refund 100%'), findsOneWidget);
      await tapOn(tester, find.text('Ya, batalkan'));
      expect(find.text('Isi 3 sampai 255 karakter'), findsOneWidget);
      expect(api.of('POST'), isEmpty);
      await tester.enterText(field('Alasan pembatalan'), 'Cuaca buruk');
      await tapOn(tester, find.text('Ya, batalkan'));
      expect(api.of('POST').single.data, {'reason': 'Cuaca buruk'});
    });

    testWidgets('delete refusal shows the server message', (tester) async {
      final api = Api({
        'GET /me': (_) => me(),
        'GET /tour-schedules/s1': (_) => ok(schedule(status: 'published', booked: 1)),
        'GET /tour-schedules/s1/registered-travellers': (_) => participants(),
        'DELETE /tour-schedules/s1': (_) => jsonBody({
              'success': false,
              'error': {'code': 'SCHEDULE_HAS_ACTIVE_BOOKINGS', 'message': 'Jadwal memiliki booking aktif.'},
            }, 422),
      });
      await pumpScreen(tester, const ScheduleDetailScreen(id: 's1'), handler: api.call);
      await tapOn(tester, find.text('Hapus jadwal'));
      await tapOn(tester, find.text('Ya, hapus'));
      expect(find.text('Jadwal memiliki booking aktif.'), findsOneWidget);
    });

    testWidgets('new schedule validates, then creates a draft', (tester) async {
      final api = Api({
        'GET /destinations': (_) => ok([
              {'id': 'd1', 'name': 'Tokyo'},
            ]),
        'POST /tour-schedules': (_) => ok(schedule()),
      });
      await pumpScreen(tester, const ScheduleFormScreen(), handler: api.call);
      await tapOn(tester, find.text('Simpan draf'));
      expect(find.text('Wajib diisi'), findsWidgets);
      expect(api.of('POST'), isEmpty);

      await tapOn(tester, field('Destinasi'));
      await tapOn(tester, find.text('Tokyo'));
      await tester.enterText(field('Judul tur'), 'Tur Asakusa');
      for (final picker in ['Tanggal', 'Jam mulai']) {
        await tapOn(tester, field(picker));
        await tapOn(tester, find.text('OK'));
      }
      await tapOn(tester, field('Jam selesai'));
      // Same picker default as the start time, so the order check must fire.
      await tapOn(tester, find.text('OK'));
      await tester.enterText(field('Kapasitas (orang)'), '4');
      await tester.enterText(field('Harga per orang'), '1500.50');
      await tapOn(tester, find.text('Simpan draf'));
      expect(find.text('IDR tidak memakai desimal'), findsOneWidget);
      expect(find.text('Harus setelah jam mulai'), findsOneWidget);
      expect(api.of('POST'), isEmpty);

      await tester.ensureVisible(field('Harga per orang'));
      await tester.enterText(field('Harga per orang'), '1500000');
      await tapOn(tester, field('Jam selesai'));
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextFormField)).first, '23');
      await tapOn(tester, find.text('OK'));
      await tapOn(tester, find.text('Simpan draf'));
      final body = api.of('POST').single.data as Map;
      expect(body['destination_id'], 'd1');
      expect(body['title'], 'Tur Asakusa');
      expect(body['price'], 1500000);
      expect(body['capacity'], 4);
      expect(body['currency'], 'IDR');
      expect(body['date'], matches(r'^\d{4}-\d{2}-\d{2}$'));
      expect(body['end_time'], '23:00');
      expect(body.containsKey('meeting_point_lat'), isFalse);
    });

    testWidgets('edit sends only what changed', (tester) async {
      // An unchanged meeting_point in the body would notify every participant.
      final api = Api({
        'GET /tour-schedules/s1': (_) => ok(schedule(status: 'published', booked: 1)),
        'PATCH /tour-schedules/s1': (_) => ok(schedule()),
      });
      await pumpScreen(tester, const ScheduleFormScreen(id: 's1'), handler: api.call);
      await tester.enterText(field('Judul tur'), 'Judul baru');
      // The focused field scrolls itself into view on the next frame.
      await tester.pumpAndSettle();
      await tapOn(tester, find.text('Simpan perubahan'));
      expect(api.of('PATCH').single.data, {'title': 'Judul baru'});
    });
  });

  group('earnings', () {
    testWidgets('keeps currencies apart and loads more of the ledger', (tester) async {
      Map<String, Object?> row(int i) => {
            'id': 'e$i',
            'booking_id': 'b$i',
            'gross_amount': '1000',
            'commission_amount': '100',
            'net_amount': '90$i',
            'currency': 'IDR',
            'status': 'available',
            'created_at': '2026-12-01T10:00:00Z',
          };
      final api = Api({
        'GET /me/earnings': (o) {
          final page = o.queryParameters['page'] as int;
          final size = o.queryParameters['per_page'] as int;
          return ok({
            'summary': [
              {'currency': 'IDR', 'pending': '10', 'available': '20', 'paid_out': '30'},
              {'currency': 'USD', 'pending': '1', 'available': '2', 'paid_out': '3'},
            ],
            'earnings': page == 1 ? [for (var i = 0; i < size; i++) row(i % 10)] : [row(7)],
            'payouts': [
              {'id': 'p1', 'amount': '30', 'currency': 'IDR', 'status': 'paid', 'reference': 'TRX1', 'created_at': '2026-12-02T10:00:00Z'},
            ],
          });
        },
      });
      await pumpScreen(tester, const GuideEarningsScreen(), handler: api.call);
      expect(find.text('IDR 20'), findsOneWidget);
      expect(find.text('USD 2'), findsOneWidget);
      expect(find.textContaining('TRX1'), findsOneWidget);
      await tapOn(tester, find.text('Muat lagi'));
      expect(api.of('GET').last.query['page'], 2);
      expect(find.text('Muat lagi'), findsNothing);
    });

    testWidgets('nothing earned yet', (tester) async {
      await pumpScreen(tester, const GuideEarningsScreen(),
          handler: (_) => ok({'summary': <Object?>[], 'earnings': <Object?>[], 'payouts': <Object?>[]}));
      expect(find.text('Belum ada pendapatan.'), findsOneWidget);
    });
  });
}
