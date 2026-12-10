import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/api.dart';
import 'package:trevora/features/trips/ai_chat_screen.dart';
import 'package:trevora/features/trips/data.dart';
import 'package:trevora/features/trips/recommendations_screen.dart';
import 'package:trevora/features/trips/trip_detail_screen.dart';
import 'package:trevora/features/trips/trip_form_screen.dart';
import 'package:trevora/features/trips/trips_screen.dart';

import 'support.dart';

const long = 'Perjalanan keliling Jepang bersama keluarga besar sambil mencoba semua jajanan pinggir jalan';

Map<String, dynamic> trip([Map<String, dynamic> more = const {}]) => {
      'id': 't1',
      'title': 'Liburan Jepang',
      'country_id': 'c1',
      'country_name': 'Japan',
      'destination_id': 'd1',
      'destination_name': 'Tokyo',
      'start_date': '2027-01-10',
      'end_date': '2027-01-12',
      'duration_days': 3,
      'traveller_count': 2,
      'budget_level': 'medium',
      'budget_amount': '15000000',
      'budget_currency': 'IDR',
      'preferences': ['food'],
      'travel_purpose': 'tourism',
      'status': 'planning',
      'bookings': [],
      'itinerary': [
        {
          'id': 'day2',
          'day_number': 2,
          'date': '2027-01-11',
          'generated_by': 'manual',
          'items': [
            {
              'id': 'i1',
              'title': 'Makan siang',
              'start_time': '12:00',
              'end_time': '13:00',
              'notes': null,
              'edited_by_user': true,
              'directions_url': 'https://www.google.com/maps/dir/?api=1&destination=1,2',
            },
          ],
        },
      ],
      ...more,
    };

/// A server with a delay on every POST, for the "disabled while pending" checks.
class GatedAdapter implements HttpClientAdapter {
  GatedAdapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  Completer<void> gate = Completer<void>();
  int posts = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    if (o.method == 'POST') {
      posts++;
      await gate.future;
    }
    return handler(o);
  }

  @override
  void close({bool force = false}) {}
}

/// [ai], when given, replaces the client so a test can hold POSTs back.
Future<List<RequestOptions>> pump(
  WidgetTester tester,
  Widget screen,
  ResponseBody Function(RequestOptions) handler, {
  ApiClient? ai,
  Size size = const Size(400, 900),
}) async {
  final calls = <RequestOptions>[];
  ResponseBody record(RequestOptions o) {
    calls.add(o);
    return handler(o);
  }

  await pumpScreen(tester, screen, handler: record, size: size, api: ai);
  return calls;
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextFormField, label);

String two(int n) => '$n'.padLeft(2, '0');

void main() {
  group('list', () {
    testWidgets('shows the server status and filters by it', (tester) async {
      final calls = await pump(
          tester,
          const TripsScreen(),
          (o) => ok([trip({'status': 'upcoming', 'title': long})], meta: {'page': 1, 'per_page': 20, 'total': 1}));
      expect(find.text(long), findsOneWidget);
      expect(find.descendant(of: find.byType(Card), matching: find.text('Akan datang')), findsOneWidget);
      expect(find.text('10 Jan 2027 – 12 Jan 2027'), findsOneWidget);
      expect(calls.single.queryParameters.containsKey('status'), isFalse);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Selesai'));
      expect(calls.last.queryParameters['status'], 'completed');
    });

    testWidgets('loads the next page', (tester) async {
      await pump(
          tester,
          const TripsScreen(),
          (o) => ok([trip({'id': 't${o.queryParameters['page']}', 'title': 'Trip ${o.queryParameters['page']}'})],
              meta: {'page': o.queryParameters['page'], 'per_page': 1, 'total': 2}),
          size: const Size(1200, 900));
      await tap(tester, find.text('Muat lagi'));
      expect(find.text('Trip 1'), findsOneWidget);
      expect(find.text('Trip 2'), findsOneWidget);
      expect(find.text('Muat lagi'), findsNothing);
    });

    testWidgets('empty, then error with retry', (tester) async {
      var fail = true;
      await pump(tester, const TripsScreen(), (o) => fail ? apiFail('BAD_RESPONSE', 500) : ok([]));
      expect(find.text('Coba lagi'), findsOneWidget);
      fail = false;
      await tap(tester, find.text('Coba lagi'));
      expect(find.textContaining('Belum ada trip'), findsOneWidget);
    });

    testWidgets('renders a trip with nothing but an id', (tester) async {
      await pump(tester, const TripsScreen(), (o) => ok([{'id': 't1'}]));
      expect(find.text('Trip tanpa judul'), findsOneWidget);
    });
  });

  group('form', () {
    testWidgets('needs a country and dates before calling the server', (tester) async {
      final calls = await pump(tester, const TripFormScreen(), (o) => ok([{'id': 'c1', 'name': 'Japan'}]));
      await tap(tester, find.text('Simpan trip'));
      expect(find.text('Pilih negara dulu'), findsOneWidget);
      expect(find.text('Pilih tanggal dulu'), findsOneWidget);
      expect(calls.where((c) => c.method == 'POST'), isEmpty);
    });

    testWidgets('creates a trip and opens it', (tester) async {
      final calls = await pump(tester, const TripFormScreen(), (o) {
        if (o.method == 'POST') return ok(trip({'id': 'new1'}));
        if (o.path == '/countries') return ok([{'id': 'c1', 'name': 'Japan'}]);
        return ok([{'id': 'd1', 'name': 'Tokyo'}]);
        // Wider than a phone: the framework's date picker header overflows with the test font.
      }, size: const Size(600, 1000));
      await tap(tester, find.byIcon(Icons.arrow_drop_down).first);
      await tap(tester, find.text('Japan').last);

      final from = DateTime.now().add(const Duration(days: 30));
      final to = from.add(const Duration(days: 2));
      String typed(DateTime d) => '${two(d.month)}/${two(d.day)}/${d.year}';
      await tap(tester, find.text('Pilih tanggal'));
      await tap(tester, find.byIcon(Icons.edit_outlined));
      final inputs = find.descendant(of: find.byType(DateRangePickerDialog), matching: find.byType(TextField));
      await tester.enterText(inputs.at(0), typed(from));
      await tester.enterText(inputs.at(1), typed(to));
      await tap(tester, find.text('OK'));

      await tester.enterText(field('Budget (opsional)'), '5000000');
      await tap(tester, find.widgetWithText(FilterChip, 'Kuliner'));
      await tap(tester, find.text('Simpan trip'));

      final body = calls.singleWhere((c) => c.method == 'POST').data as Map;
      String iso(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
      expect(body, {
        'country_id': 'c1',
        'start_date': iso(from),
        'end_date': iso(to),
        'traveller_count': 1,
        'budget_amount': 5000000,
        'budget_currency': 'IDR',
        'preferences': ['food'],
        'travel_purpose': 'tourism',
      });
      expect(find.text('/t/trips/new1'), findsOneWidget);
    });

    testWidgets('edit survives choices this app does not know', (tester) async {
      await pump(tester, const TripFormScreen(tripId: 't1'),
          (o) => o.path == '/trips/t1' ? ok(trip({'budget_level': 'royal', 'travel_purpose': 'space'})) : ok([]));
      expect(find.text('Simpan perubahan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit sends only what changed and shows the server rule', (tester) async {
      final calls = await pump(tester, const TripFormScreen(tripId: 't1'), (o) {
        if (o.method == 'PATCH') return apiFail('TRIP_CLOSED', 422);
        if (o.path == '/trips/t1') return ok(trip());
        return ok([{'id': 'd1', 'name': 'Tokyo'}]);
      });
      await tester.enterText(field('Jumlah orang'), '4');
      await tap(tester, find.text('Simpan perubahan'));
      final patch = calls.singleWhere((c) => c.method == 'PATCH');
      expect(patch.path, '/trips/t1');
      expect(patch.data, {'traveller_count': 4});
      expect(find.text('Trip sudah selesai atau dibatalkan.'), findsOneWidget);
    });
  });

  group('detail', () {
    testWidgets('lays out every day of the trip', (tester) async {
      await pump(tester, const TripDetailScreen(id: 't1'), (o) => ok(trip({'title': long})));
      expect(find.text(long), findsOneWidget);
      expect(find.text('IDR 15.000.000'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Hari 3 · 12 Jan 2027'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Belum ada kegiatan.'), findsWidgets);
    });

    testWidgets('a completed trip is read only', (tester) async {
      await pump(tester, const TripDetailScreen(id: 't1'), (o) => ok(trip({'status': 'completed'})),
          size: const Size(1200, 2000));
      expect(find.text('Makan siang'), findsOneWidget);
      for (final label in ['Ubah', 'Konfirmasi', 'Batalkan trip', 'Hapus', 'Tambah']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(find.byTooltip('Hapus kegiatan'), findsNothing);
      expect(find.textContaining('dengan AI'), findsNothing);
    });

    testWidgets('confirm posts, cancel explains active bookings', (tester) async {
      final calls = await pump(tester, const TripDetailScreen(id: 't1'), (o) {
        if (o.path == '/trips/t1/cancel') return apiFail('TRIP_HAS_ACTIVE_BOOKINGS', 422);
        if (o.method == 'POST') return ok(trip({'status': 'upcoming'}));
        return ok(trip());
      });
      await tap(tester, find.text('Konfirmasi'));
      expect(calls.where((c) => c.path == '/trips/t1/confirm'), hasLength(1));
      await tap(tester, find.text('Batalkan trip'));
      await tap(tester, find.text('Ya, batalkan'));
      expect(find.textContaining('Masih ada booking aktif'), findsOneWidget);
    });

    testWidgets('adds an item to a day after checking the times', (tester) async {
      final calls = await pump(tester, const TripDetailScreen(id: 't1'), (o) => ok(trip()),
          size: const Size(400, 2000));
      await tap(tester, find.text('Tambah').first);
      await tester.enterText(field('Nama kegiatan'), 'Sarapan');
      await tester.enterText(field('Jam mulai (JJ:MM)'), '9:00');
      await tester.enterText(field('Jam selesai (JJ:MM)'), '08:00');
      await tap(tester, find.text('Simpan'));
      expect(find.text('Harus setelah jam mulai'), findsOneWidget);
      expect(calls.where((c) => c.method == 'POST'), isEmpty);
      await tester.enterText(field('Jam selesai (JJ:MM)'), '10:00');
      await tap(tester, find.text('Simpan'));
      final post = calls.singleWhere((c) => c.method == 'POST');
      expect(post.path, '/trips/t1/itinerary/items');
      expect(post.data, {'day_number': 1, 'title': 'Sarapan', 'start_time': '09:00', 'end_time': '10:00'});
    });

    testWidgets('edits and deletes an item', (tester) async {
      final calls = await pump(tester, const TripDetailScreen(id: 't1'), (o) => ok(trip()),
          size: const Size(400, 2000));
      await tap(tester, find.byTooltip('Ubah kegiatan'));
      await tester.enterText(field('Jam mulai (JJ:MM)'), '');
      await tap(tester, find.text('Simpan'));
      expect(find.text('Jam nggak bisa dikosongkan'), findsOneWidget);
      await tester.enterText(field('Jam mulai (JJ:MM)'), '11:00');
      await tap(tester, find.text('Simpan'));
      expect(calls.singleWhere((c) => c.method == 'PATCH').path, '/itinerary-items/i1');
      await tap(tester, find.byTooltip('Hapus kegiatan'));
      await tap(tester, find.text('Ya, hapus'));
      expect(calls.singleWhere((c) => c.method == 'DELETE').path, '/itinerary-items/i1');
    });

    testWidgets('adds a tourist place to a day', (tester) async {
      final calls = await pump(tester, const TripDetailScreen(id: 't1'), (o) {
        if (o.path == '/destinations/d1/tourist-places') return ok([{'id': 'p1', 'name': 'Shibuya'}]);
        return ok(trip());
      }, size: const Size(400, 2000));
      await tap(tester, find.text('Dari tempat wisata').first);
      await tap(tester, find.text('Shibuya'));
      final post = calls.singleWhere((c) => c.method == 'POST');
      expect(post.path, '/tourist-places/p1/add-to-trip');
      expect(post.data, {'trip_id': 't1', 'day_number': 1});
    });

    testWidgets('AI itinerary: one request while pending, then summary and disclaimer', (tester) async {
      final server = GatedAdapter((o) => o.method == 'GET'
          ? ok(trip())
          : ok({
              'itinerary': [],
              'summary': 'Tiga hari santai.',
              'disclaimer': 'Cek sumber resmi ya.',
            }));
      await pump(tester, const TripDetailScreen(id: 't1'), (o) => ok(trip()),
          ai: ApiClient(Dio()..httpClientAdapter = server), size: const Size(400, 2000));
      final generate = find.widgetWithText(FilledButton, 'Buat itinerary dengan AI');
      await tap(tester, generate);
      await tester.tap(find.text('Ya, buat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<FilledButton>(find.ancestor(
          of: find.text('AI lagi menyusun…'), matching: find.byType(FilledButton))).onPressed, isNull);
      server.gate.complete();
      await tester.pumpAndSettle();
      expect(server.posts, 1);
      expect(find.text('Tiga hari santai.'), findsOneWidget);
      expect(find.text('Cek sumber resmi ya.'), findsOneWidget);
    });

    testWidgets('AI not configured is said plainly', (tester) async {
      await pump(tester, const TripDetailScreen(id: 't1'),
          (o) => o.method == 'POST' ? apiFail('AI_NOT_CONFIGURED', 503) : ok(trip()),
          size: const Size(400, 2000));
      await tap(tester, find.text('Buat itinerary dengan AI'));
      await tap(tester, find.text('Ya, buat'));
      expect(find.text('Asisten AI belum diaktifkan di server ini.'), findsOneWidget);
    });
  });

  group('recommendations', () {
    final rec = {
      'summary': 'Rencana kuliner.',
      'recommended_places': [{'tourist_place_id': 'p1', 'reason': 'Ramai jajanan'}],
      'recommended_tour_guides': [{'tourguide_id': 'g1', 'match_reason': 'Bisa bahasa Indonesia'}],
      'activities': [long],
      'itinerary_draft': [
        {'day': 1, 'items': [{'start_time': '09:00', 'title': 'Pasar pagi'}]},
      ],
      'estimated_budget': {'currency': 'IDR', 'total': 12500000, 'breakdown': {'food': 3000000}},
      'checklist': ['passport'],
      'disclaimer': 'Cek sumber resmi ya.',
    };

    testWidgets('shows places by name, budget and disclaimer', (tester) async {
      final calls = await pump(tester, const RecommendationsScreen(tripId: 't1'), (o) {
        if (o.path == '/ai/recommendations') return ok(rec);
        if (o.path == '/trips/t1') return ok(trip());
        return ok([{'id': 'p1', 'name': 'Shibuya'}]);
      }, size: const Size(400, 4000));
      expect(find.text('Cek sumber resmi ya.'), findsOneWidget);
      expect(find.text('Shibuya'), findsOneWidget);
      expect(find.textContaining('IDR 12.500.000'), findsOneWidget);
      await tap(tester, find.text('Minta ulang'));
      expect(calls.where((c) => c.path == '/ai/recommendations').last.data, {'trip_id': 't1', 'fresh': true});
      await tap(tester, find.text('Lihat pemandu'));
      expect(find.text('/t/guides/g1'), findsOneWidget);
    });

    testWidgets('refusal offers a retry', (tester) async {
      await pump(tester, const RecommendationsScreen(tripId: 't1'),
          (o) => o.path == '/ai/recommendations' ? apiFail('AI_REFUSED', 422) : ok(trip()));
      expect(find.textContaining('nggak bisa memproses'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
    });
  });

  group('chat', () {
    Future<void> send(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pump();
    }

    testWidgets('keeps the conversation and shows the disclaimer', (tester) async {
      final server = GatedAdapter((o) => o.method == 'GET'
          ? ok([])
          : ok({'conversation_id': 'v1', 'reply': 'Coba ramen halal.', 'disclaimer': 'Cek sumber resmi ya.'}));
      final bodies = <Object?>[];
      server.gate.complete();
      final client = ApiClient(Dio()
        ..httpClientAdapter = server
        ..interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
          bodies.add(o.data);
          h.next(o);
        })));
      await pump(tester, const AiChatScreen(tripId: 't1'), (o) => ok([]), ai: client);
      expect(find.text(aiDisclaimer), findsOneWidget);

      server.gate = Completer<void>();
      await send(tester, 'Makan apa?');
      expect(find.text('Makan apa?'), findsOneWidget);
      expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send_rounded)).onPressed, isNull);
      server.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Coba ramen halal.'), findsOneWidget);
      expect(find.text('Cek sumber resmi ya.'), findsOneWidget);

      await send(tester, 'Lagi');
      await tester.pumpAndSettle();
      expect(bodies, [
        {'message': 'Makan apa?', 'trip_id': 't1'},
        {'message': 'Lagi', 'conversation_id': 'v1'},
      ]);
    });

    testWidgets('a failed send gives the text back', (tester) async {
      await pump(tester, const AiChatScreen(),
          (o) => o.method == 'POST' ? apiFail('AI_UNAVAILABLE', 503) : ok([]));
      await send(tester, 'Halo');
      await tester.pumpAndSettle();
      expect(find.textContaining('lagi sibuk'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Halo');
    });

    testWidgets('opens and deletes a past conversation', (tester) async {
      var deleted = false;
      final calls = await pump(tester, const AiChatScreen(), (o) {
        if (o.method == 'DELETE') {
          deleted = true;
          return ok({'deleted': true});
        }
        if (o.path == '/ai/conversations') {
          return ok(deleted ? [] : [{'id': 'v1', 'title': long}]);
        }
        return ok([
          {'role': 'user', 'content': 'Halo'},
          {'role': 'assistant', 'content': 'Hai juga.'},
        ]);
      });
      await tap(tester, find.byTooltip('Riwayat chat'));
      await tap(tester, find.text(long));
      expect(find.text('Hai juga.'), findsOneWidget);
      await tap(tester, find.byTooltip('Riwayat chat'));
      await tap(tester, find.byTooltip('Hapus percakapan'));
      await tap(tester, find.text('Ya, hapus'));
      expect(calls.singleWhere((c) => c.method == 'DELETE').path, '/ai/conversations/v1');
      expect(find.text('Hai juga.'), findsNothing);
      expect(find.text('Belum ada percakapan.'), findsOneWidget);
    });
  });
}
