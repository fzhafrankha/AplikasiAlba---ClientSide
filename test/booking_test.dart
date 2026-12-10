import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/upload.dart';
import 'package:trevora/features/booking/book_screen.dart';
import 'package:trevora/features/booking/cancel_screen.dart';
import 'package:trevora/features/booking/data.dart';
import 'package:trevora/features/booking/detail_screen.dart';
import 'package:trevora/features/booking/list_screens.dart';
import 'package:trevora/features/booking/pay_screen.dart';
import 'package:trevora/features/booking/refunds_screen.dart';

import 'support.dart';

Map<String, Object?> schedule({String title = 'Tur Tokyo'}) => {
      'id': 's1',
      'title': title,
      'destination_name': 'Tokyo',
      'date': '2099-12-29',
      'start_time': '09:00',
      'end_time': '17:00',
      'timezone': 'Asia/Tokyo',
      'starts_at': '2099-12-29T00:00:00Z',
      'meeting_point': 'Shibuya',
      'price': '1500000',
      'currency': 'IDR',
      'remaining': 2,
      'status': 'published',
      'guide': {'name': 'Alex'},
    };

Map<String, Object?> booking(String status, [Map<String, Object?> extra = const {}]) => {
      'id': 'b1',
      'status': status,
      'payment_status': const {
            'pending': 'pending',
            'awaiting_verification': 'under_review',
            'confirmed': 'paid',
            'completed': 'paid',
          }[status] ??
          'n/a',
      'participant_count': 2,
      'unit_price': '1500000',
      'total_price': '3000000',
      'currency': 'IDR',
      'hold_expires_at': status == 'pending' ? '2099-12-01T10:00:00Z' : null,
      'schedule': schedule(),
      'can_review': false,
      ...extra,
    };

Map<String, Object?> instructions() => {
      'booking_id': 'b1',
      'booking_status': 'pending',
      'amount': '3000000',
      'currency': 'IDR',
      'pay_before': '2099-12-01T10:00:00Z',
      'bank_accounts': [
        {'id': 'acc1', 'bank_name': 'BCA', 'account_number': '1234567890', 'account_holder': 'PT Trevora'},
      ],
      'latest_payment': null,
      'steps': ['Transfer nominal persis.'],
    };

Map<String, Object?> refund({bool provided = false}) => {
      'id': 'r1',
      'booking_id': 'b1',
      'amount': '1500000',
      'currency': 'IDR',
      'percent': '50',
      'status': 'pending',
      'account_provided': provided,
      'destination_account': null,
    };

/// Fake backend. `routes` is keyed by "METHOD /path"; every request is recorded.
class Backend {
  Backend(this.routes);
  final Map<String, Object? Function(RequestOptions)> routes;
  final calls = <RequestOptions>[];

  ResponseBody call(RequestOptions o) {
    calls.add(o);
    final route = routes['${o.method} ${o.path}'];
    if (route == null) return apiFail('ROUTE_NOT_FOUND', 404);
    final data = route(o);
    return data is ResponseBody ? data : ok(data);
  }

  List<RequestOptions> to(String key) => calls.where((o) => '${o.method} ${o.path}' == key).toList();
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Two taps in one frame, before the button can rebuild as disabled.
Future<void> doubleTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  // The first tap may already have blocked pointers (a closing dialog).
  await tester.tap(finder, warnIfMissed: false);
  await tester.pumpAndSettle();
}

Finder button(String label) => find.widgetWithText(FilledButton, label);
Finder field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  group('amountText', () {
    test('keeps money as validated text', () {
      expect(amountText('1500000', 'IDR'), '1500000');
      expect(amountText('1.500.000', 'IDR'), '1500000');
      expect(amountText('12,50', 'USD'), '12.50');
      expect(amountText('12.5', 'USD'), '12.5');
    });
    test('refuses what could be misread', () {
      expect(amountText('1.500', 'USD'), isNull);
      expect(amountText('15.5', 'IDR'), isNull);
      expect(amountText('abc', 'IDR'), isNull);
      expect(amountText('0', 'IDR'), isNull);
      expect(amountText('-5', 'IDR'), isNull);
    });
  });

  group('create', () {
    testWidgets('double tap makes one booking and opens it', (tester) async {
      final api = Backend({
        'GET /tour-schedules/s1': (_) => schedule(),
        'GET /trips': (_) => <Object>[],
        'POST /bookings': (_) => {'booking': booking('pending'), 'order_summary': {}},
      });
      await pumpScreen(tester, const BookScreen(scheduleId: 's1'), handler: api.call);
      expect(find.textContaining('IDR 1.500.000'), findsWidgets);
      await tapOn(tester, find.byTooltip('Tambah peserta'));
      await doubleTap(tester, button('Pesan sekarang'));
      expect(api.to('POST /bookings'), hasLength(1));
      expect(api.to('POST /bookings').single.data, {'tour_schedule_id': 's1', 'participant_count': 2});
      expect(find.text('/t/bookings/b1'), findsOneWidget);
    });

    testWidgets('unverified email is told to verify', (tester) async {
      final api = Backend({
        'GET /tour-schedules/s1': (_) => schedule(),
        'GET /trips': (_) => <Object>[],
        'POST /bookings': (_) => apiFail('EMAIL_NOT_VERIFIED', 403),
      });
      await pumpScreen(tester, const BookScreen(scheduleId: 's1'), handler: api.call);
      await tapOn(tester, button('Pesan sekarang'));
      await tapOn(tester, button('Verifikasi email'));
      expect(find.text('/verify-email?from=%2Ft%2Fbook%2Fs1'), findsOneWidget);
    });

    testWidgets('entered without history, there is still a way home', (tester) async {
      final api = Backend({'GET /tour-schedules/s1': (_) => schedule(), 'GET /trips': (_) => <Object>[]});
      await pumpScreen(tester, const BookScreen(scheduleId: 's1'), handler: api.call);
      await tapOn(tester, find.byTooltip('Ke beranda'));
      expect(find.text('/splash'), findsOneWidget);
    });

    testWidgets('an existing booking is offered instead of a second one', (tester) async {
      final api = Backend({
        'GET /tour-schedules/s1': (_) => schedule(),
        'GET /trips': (_) => <Object>[],
        'POST /bookings': (_) => apiFail('DUPLICATE_BOOKING', 409),
      });
      await pumpScreen(tester, const BookScreen(scheduleId: 's1'), handler: api.call);
      await tapOn(tester, button('Pesan sekarang'));
      await tapOn(tester, button('Lihat booking saya'));
      expect(find.text('/t/bookings'), findsOneWidget);
    });

    testWidgets('a full schedule cannot be booked', (tester) async {
      final api = Backend({
        'GET /tour-schedules/s1': (_) => {...schedule(), 'remaining': 0, 'status': 'full'},
        'GET /trips': (_) => <Object>[],
      });
      await pumpScreen(tester, const BookScreen(scheduleId: 's1'), handler: api.call);
      expect(button('Pesan sekarang'), findsNothing);
    });
  });

  group('traveller detail', () {
    Backend backend(String status, [Map<String, Object?> extra = const {}]) => Backend({
          'GET /bookings/b1': (_) => booking(status, extra),
          'GET /bookings/b1/order-summary': (_) => {
                'refund_policy': {
                  'tiers': [
                    {'min_hours_before': 168, 'percent': 100},
                  ],
                },
              },
          'GET /bookings/b1/payment-instructions': (_) => instructions(),
          'GET /bookings/b1/payments': (_) => <Object>[],
          'GET /bookings/b1/refunds': (_) => <Object>[],
          'POST /bookings/b1/review': (_) => {'id': 'rv'},
        });

    testWidgets('pending shows bank instructions and opens the proof page', (tester) async {
      final api = backend('pending');
      await pumpScreen(tester, const TravellerBookingScreen(id: 'b1'), handler: api.call);
      expect(find.text('Menunggu pembayaran'), findsOneWidget);
      expect(find.textContaining('1234567890'), findsOneWidget);
      expect(find.textContaining('Bayar sebelum'), findsOneWidget);
      await tapOn(tester, button('Unggah bukti transfer'));
      expect(find.text('/t/bookings/b1/pay'), findsOneWidget);
    });

    testWidgets('a sent proof reads as waiting, never as paid', (tester) async {
      await pumpScreen(tester, const TravellerBookingScreen(id: 'b1'), handler: backend('awaiting_verification').call);
      expect(find.textContaining('Menunggu verifikasi admin'), findsWidgets);
      expect(find.textContaining('Lunas'), findsNothing);
      expect(button('Unggah bukti transfer'), findsNothing);
    });

    testWidgets('missing fields render instead of crashing', (tester) async {
      final api = Backend({'GET /bookings/b1': (_) => {'id': 'b1', 'status': 'something_new'}});
      await pumpScreen(tester, const TravellerBookingScreen(id: 'b1'), handler: api.call);
      expect(find.text('something_new'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('chat link', (tester) async {
      await pumpScreen(tester, const TravellerBookingScreen(id: 'b1'), handler: backend('confirmed').call);
      await tapOn(tester, find.text('Chat guide'));
      expect(find.text('/t/chats/booking/b1'), findsOneWidget);
    });

    testWidgets('review is sent once', (tester) async {
      final api = backend('completed', {'can_review': true});
      await pumpScreen(tester, const TravellerBookingScreen(id: 'b1'), handler: api.call);
      await tapOn(tester, find.byTooltip('4 bintang'));
      await tester.enterText(field('Ceritakan pengalamanmu (opsional)'), 'Seru');
      await doubleTap(tester, button('Kirim ulasan'));
      expect(api.to('POST /bookings/b1/review'), hasLength(1));
      expect(api.to('POST /bookings/b1/review').single.data, {'rating': 4, 'comment': 'Seru'});
    });

    for (final size in [const Size(400, 900), const Size(1200, 900)]) {
      testWidgets('long text fits ${size.width.toInt()}px', (tester) async {
        final long = 'Tur keliling kota Tokyo yang panjang sekali judulnya ' * 4;
        final api = backend('pending', {'schedule': schedule(title: long), 'cancelled_reason': long});
        await pumpScreen(tester, const TravellerBookingScreen(id: 'b1'), handler: api.call, size: size);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('lists', () {
    testWidgets('loads the next page on demand', (tester) async {
      final api = Backend({
        'GET /bookings': (o) => ok(
              [booking('confirmed', {'id': 'b${o.queryParameters['page']}'})],
              meta: {'page': o.queryParameters['page'], 'per_page': 1, 'total': 2},
            ),
      });
      await pumpScreen(tester, const TravellerBookingsScreen(), handler: api.call);
      expect(find.text('Tur Tokyo'), findsOneWidget);
      await tapOn(tester, find.text('Muat lagi'));
      expect(find.text('Tur Tokyo'), findsNWidgets(2));
      expect(find.text('Muat lagi'), findsNothing);
      await tapOn(tester, find.text('Tur Tokyo').first);
      expect(find.text('/t/bookings/b1'), findsOneWidget);
    });

    testWidgets('empty and error states', (tester) async {
      var fail = true;
      final api = Backend({'GET /bookings': (_) => fail ? apiFail('RATE_LIMITED', 429) : <Object>[]});
      await pumpScreen(tester, const GuideBookingsScreen(), handler: api.call);
      fail = false;
      await tapOn(tester, find.text('Coba lagi'));
      expect(find.textContaining('Belum ada booking'), findsOneWidget);
    });

    testWidgets('guide sees a display name and no payment calls', (tester) async {
      final api = Backend({
        'GET /bookings/b1': (_) => booking('confirmed', {
              'traveller': {'name': 'Siti A.'},
            }),
      });
      await pumpScreen(tester, const GuideBookingScreen(id: 'b1'), handler: api.call);
      expect(find.text('Siti A.'), findsOneWidget);
      expect(api.calls, hasLength(1));
      await tapOn(tester, find.text('Chat traveller'));
      expect(find.text('/g/chats/booking/b1'), findsOneWidget);
    });
  });

  group('payment proof', () {
    Future<void> pumpPay(WidgetTester tester, Backend api) => pumpScreen(
          tester,
          const PayScreen(bookingId: 'b1'),
          handler: api.call,
          overrides: [
            uploaderProvider.overrideWithValue(
                Uploader(fakeApi(api.call), Dio()..httpClientAdapter = FakeAdapter(api.call))),
            proofPickerProvider.overrideWithValue(
                () async => PickedFile(name: 'bukti.png', contentType: 'image/png', bytes: Uint8List(3))),
          ],
        );

    Backend backend(Object? Function(RequestOptions) submit) {
      var uploads = 0; // As on the server, every upload gets its own key.
      return Backend({
        'GET /bookings/b1/payment-instructions': (_) => instructions(),
        'POST /uploads/presign': (_) => {
              'upload_url': 'http://storage/x',
              'file_key': 'private/payment-proofs/x${++uploads == 1 ? '' : uploads}.png',
            },
        'PUT http://storage/x': (_) => null,
        'POST /bookings/b1/payment-proofs': submit,
      });
    }

    Future<void> fillForm(WidgetTester tester) async {
      await tester.enterText(field('Nama pengirim'), 'Budi Santoso');
      await tester.enterText(field('Bank pengirim'), 'BRI');
      await tapOn(tester, find.text('Pilih file bukti'));
    }

    String? keyOf(RequestOptions o) => o.headers['Idempotency-Key'] as String?;

    testWidgets('double tap sends one proof', (tester) async {
      final api = backend((_) => {'id': 'p1', 'status': 'submitted'});
      await pumpPay(tester, api);
      await fillForm(tester);
      await doubleTap(tester, button('Kirim bukti'));
      expect(api.to('PUT http://storage/x'), hasLength(1));
      final posts = api.to('POST /bookings/b1/payment-proofs');
      expect(posts, hasLength(1));
      expect(keyOf(posts.single), isNotEmpty);
      final body = posts.single.data as Map;
      expect(body['transferred_amount'], 3000000);
      expect(body['bank_account_id'], 'acc1');
      expect(body['file_key'], 'private/payment-proofs/x.png');
      expect(body['transfer_date'], matches(r'^\d{4}-\d{2}-\d{2}$'));
      expect(find.text('/t/bookings/b1'), findsOneWidget);
    });

    testWidgets('a retry reuses the key and the uploaded file', (tester) async {
      var online = false;
      final api = backend((_) => online ? {'id': 'p1', 'status': 'submitted'} : throw Exception('offline'));
      await pumpPay(tester, api);
      await fillForm(tester);
      await tapOn(tester, button('Kirim bukti'));
      expect(find.textContaining('nggak akan dobel'), findsOneWidget);
      online = true;
      await tapOn(tester, button('Kirim bukti'));
      final posts = api.to('POST /bookings/b1/payment-proofs');
      expect(posts, hasLength(2));
      expect(keyOf(posts[1]), keyOf(posts[0]));
      expect(api.to('PUT http://storage/x'), hasLength(1));
    });

    testWidgets('a changed file or field after a failure is not sent under the old key', (tester) async {
      var online = false;
      final api = backend((_) => online ? {'id': 'p1', 'status': 'submitted'} : throw Exception('offline'));
      await pumpPay(tester, api);
      await fillForm(tester);
      await tapOn(tester, button('Kirim bukti'));
      await tapOn(tester, find.textContaining('Ganti file bukti'));
      await tapOn(tester, button('Kirim bukti'));
      await tester.enterText(field('Nama pengirim'), 'Siti');
      online = true;
      await tapOn(tester, button('Kirim bukti'));
      final posts = api.to('POST /bookings/b1/payment-proofs');
      expect(posts.map(keyOf).toSet(), hasLength(3));
    });

    testWidgets('a replayed rejected proof is not called sent, and the next try gets a new key', (tester) async {
      var status = 'rejected';
      final api = backend((_) => {'id': 'p1', 'status': status, 'review_note': 'Nominal kurang'});
      await pumpPay(tester, api);
      await fillForm(tester);
      await tapOn(tester, button('Kirim bukti'));
      expect(find.textContaining('Nominal kurang'), findsOneWidget);
      expect(find.text('/t/bookings/b1'), findsNothing);
      status = 'submitted';
      await tapOn(tester, button('Kirim bukti'));
      final posts = api.to('POST /bookings/b1/payment-proofs');
      expect(keyOf(posts[1]), isNot(keyOf(posts[0])));
    });

    testWidgets('a booking no longer awaiting payment goes back to it', (tester) async {
      final api = backend((_) => apiFail('BOOKING_NOT_AWAITING_PAYMENT', 422));
      await pumpPay(tester, api);
      await fillForm(tester);
      await tapOn(tester, button('Kirim bukti'));
      expect(find.text('/t/bookings/b1'), findsOneWidget);
    });

    testWidgets('nothing is sent without a file', (tester) async {
      final api = backend((_) => {'id': 'p1'});
      await pumpPay(tester, api);
      await tester.enterText(field('Nama pengirim'), 'Budi');
      await tester.enterText(field('Bank pengirim'), 'BRI');
      await tapOn(tester, button('Kirim bukti'));
      expect(api.to('POST /uploads/presign'), isEmpty);
      expect(api.to('POST /bookings/b1/payment-proofs'), isEmpty);
    });
  });

  group('cancel', () {
    Backend backend(String status, [Map<String, Object?> extra = const {}]) => Backend({
          'GET /bookings/b1': (_) => booking(status, extra),
          'POST /bookings/b1/cancel': (_) => booking('cancelled'),
        });

    testWidgets('a paid booking needs a refund account', (tester) async {
      final api = backend('confirmed', {
        'refund_preview': {'percent': '50', 'amount': '1500000', 'tier': 'x'},
      });
      await pumpScreen(tester, const CancelScreen(bookingId: 'b1'), handler: api.call);
      expect(find.textContaining('IDR 1.500.000'), findsOneWidget);
      await tester.enterText(field('Alasan pembatalan'), 'Jadwal berubah');
      await tapOn(tester, button('Batalkan booking ini'));
      expect(find.text('Ya, batalkan'), findsNothing);
      await tester.enterText(field('Nama bank'), 'BCA');
      await tester.enterText(field('Nomor rekening'), '555666');
      await tester.enterText(field('Nama pemilik rekening'), 'Siti');
      await tapOn(tester, button('Batalkan booking ini'));
      await doubleTap(tester, find.text('Ya, batalkan'));
      final posts = api.to('POST /bookings/b1/cancel');
      expect(posts, hasLength(1));
      expect(posts.single.data, {
        'reason': 'Jadwal berubah',
        'refund_account': {'bank_name': 'BCA', 'account_number': '555666', 'account_holder': 'Siti'},
      });
    });

    testWidgets('a proof under review warns that no refund is automatic', (tester) async {
      final api = backend('awaiting_verification');
      await pumpScreen(tester, const CancelScreen(bookingId: 'b1'), handler: api.call);
      expect(find.textContaining('tidak ada refund otomatis'), findsOneWidget);
      expect(field('Nomor rekening'), findsNothing);
    });
  });

  group('refunds', () {
    testWidgets('a pending refund without an account stands out', (tester) async {
      final api = Backend({
        'GET /bookings': (o) => o.queryParameters['status'] == 'cancelled' ? [booking('cancelled')] : <Object>[],
        'GET /bookings/b1/refunds': (_) => [refund()],
      });
      await pumpScreen(tester, const RefundsScreen(), handler: api.call);
      expect(find.textContaining('IDR 1.500.000'), findsOneWidget);
      expect(find.textContaining('Rekening belum diisi'), findsOneWidget);
      await tapOn(tester, button('Isi rekening'));
      expect(find.text('/t/bookings/b1/refund-account'), findsOneWidget);
    });

    testWidgets('saving the account calls PUT once', (tester) async {
      final api = Backend({'PUT /bookings/b1/refund-account': (_) => {'saved': true}});
      await pumpScreen(tester, const RefundAccountScreen(bookingId: 'b1'), handler: api.call);
      await tester.enterText(field('Nama bank'), 'BCA');
      await tester.enterText(field('Nomor rekening'), '555666');
      await tester.enterText(field('Nama pemilik rekening'), 'Siti');
      await doubleTap(tester, button('Simpan rekening'));
      expect(api.to('PUT /bookings/b1/refund-account'), hasLength(1));
      expect(api.calls.single.data, {'bank_name': 'BCA', 'account_number': '555666', 'account_holder': 'Siti'});
      expect(find.text('/t/bookings/b1'), findsOneWidget);
    });
  });
  group('long text fits 400px and 1200px', () {
    final long = 'Tur keliling kota Tokyo yang judulnya panjang sekali ' * 4;
    final word = 'Pemberangkatanbersamarombongan' * 3;
    final api = Backend({
      'GET /tour-schedules/s1': (_) => {...schedule(title: long), 'meeting_point': word},
      'GET /trips': (_) => [
            {'id': 't1', 'title': long, 'status': 'planning', 'start_date': '2099-12-01', 'end_date': '2099-12-31'},
          ],
      'GET /bookings': (_) => [
            booking('awaiting_verification', {
              'schedule': schedule(title: long),
              'traveller': {'name': word},
            }),
          ],
      'GET /bookings/b1/refunds': (_) => [
            {...refund(), 'reason': long, 'reference': word},
          ],
      'GET /bookings/b1': (_) => booking('confirmed', {'schedule': schedule(title: long)}),
      'GET /bookings/b1/payment-instructions': (_) => {
            ...instructions(),
            'bank_accounts': [
              {'id': 'acc1', 'bank_name': long, 'account_number': '1234567890', 'account_holder': word},
            ],
          },
    });
    const screens = <String, Widget>{
      'book': BookScreen(scheduleId: 's1'),
      'traveller list': TravellerBookingsScreen(),
      'guide list': GuideBookingsScreen(),
      'pay': PayScreen(bookingId: 'b1'),
      'cancel': CancelScreen(bookingId: 'b1'),
      'refunds': RefundsScreen(),
    };
    for (final MapEntry(key: name, value: screen) in screens.entries) {
      for (final size in [const Size(400, 900), const Size(1200, 900)]) {
        testWidgets('$name ${size.width.toInt()}', (tester) async {
          await pumpScreen(tester, screen, handler: api.call, size: size);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
