import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/features/auth/auth.dart';
import 'package:trevora/features/explore/data.dart';
import 'package:trevora/features/explore/detail_screens.dart';
import 'package:trevora/features/explore/explore_screen.dart';
import 'package:trevora/features/explore/guide_screens.dart';
import 'package:trevora/features/explore/home_screen.dart';

import 'support.dart';

const longName = 'Raden Mas Bambang Wicaksono Hadiningrat Kusumawardhani Suryaningprang';

Map<String, Object?> schedule({String id = 's1', int remaining = 2}) => {
      'id': id,
      'title': 'Tur Kota Tokyo yang sangat panjang sekali judulnya sampai ke mana-mana',
      'destination_name': 'Tokyo',
      'date': '2026-12-29',
      'start_time': '09:00',
      'end_time': '17:00',
      'timezone': 'Asia/Tokyo',
      'starts_at': '2026-12-29T00:00:00Z',
      'remaining': remaining,
      'price': '1500000',
      'currency': 'IDR',
      'meeting_point': 'Stasiun Shibuya',
    };

Map<String, Object?> guide({List<Object?>? schedules, List<Object?> reviews = const []}) => {
      'id': 'g1',
      'name': longName,
      'photo_url': '',
      'bio': null,
      'experience_years': null,
      'languages': ['id', 'ja'],
      'certifications': null,
      'rating_avg': '0',
      'rating_count': 0,
      'min_price': '1500000',
      'min_price_currency': 'IDR',
      'upcoming_schedules': schedules,
      'reviews': reviews,
    };

const emptyHome = <String, Object?>{
  'upcoming_trip': null,
  'document_status': null,
  'visa_status': null,
  'recommended_destinations': null,
  'recommended_tour_guides': null,
  'unread_notifications': 0,
};

class FakeSession extends SessionController {
  @override
  SessionState build() => SignedIn(_user('a'));

  void switchTo(String id) => state = SignedIn(_user(id));
}

User _user(String id) => User(
    id: id, email: '$id@t.test', name: id, profilePhotoUrl: '', role: UserRole.traveller, emailVerified: true);

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('crowdText', () {
    Crowd crowd(String? source, [String? level]) =>
        Crowd.fromJson({'source': source, 'label': 'x', 'current_level': level});

    test('unavailable is never read as quiet', () {
      expect(crowdText(crowd('unavailable', 'low')), 'Data Tidak Tersedia');
      expect(crowdText(crowd(null, 'low')), 'Data Tidak Tersedia');
      expect(crowdText(crowd('something_new', 'low')), 'Data Tidak Tersedia');
      expect(crowdText(Crowd.fromJson(null)), 'Data Tidak Tersedia');
      expect(crowdText(crowd('actual')), 'Data Tidak Tersedia');
    });
    test('estimated is labelled as an estimate', () {
      expect(crowdText(crowd('estimated', 'low')), 'Perkiraan: Sepi');
      expect(crowdText(crowd('estimated', 'very_high')), 'Perkiraan: Sangat ramai');
      expect(crowdText(crowd('estimated')), 'Perkiraan');
    });
    test('actual is labelled as live', () => expect(crowdText(crowd('actual', 'high')), 'Saat ini: Ramai'));
  });

  group('home', () {
    testWidgets('renders when every card is null', (tester) async {
      await pumpScreen(tester, const TravellerHomeScreen(), handler: (_) => ok(emptyHome));
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Belum ada trip'), findsNothing);
      for (final label in ['Trip', 'Booking', 'Dokumen', 'Visa', 'Cari pemandu']) {
        expect(find.widgetWithText(ActionChip, label), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows cards, unread badge and unknown visa, and links out', (tester) async {
      await pumpScreen(tester, const TravellerHomeScreen(), size: const Size(400, 2000), handler: (_) => ok({
            ...emptyHome,
            'upcoming_trip': {
              'id': 't1',
              'title': 'Liburan $longName',
              'country_name': 'Jepang',
              'start_date': '2026-12-29',
              'end_date': '2027-01-03',
              'status': 'upcoming',
            },
            'document_status': {'completed_count': 4, 'total_count': 5, 'items': null},
            'visa_status': {'status': 'unknown', 'message': 'x'},
            'recommended_tour_guides': [guide()],
            'unread_notifications': 3,
          }));
      expect(find.text('4/5 lengkap'), findsOneWidget);
      expect(find.text('Belum ada data visa'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.textContaining('Belum ada ulasan'), findsOneWidget);
      expect(find.textContaining('Mulai IDR 1.500.000'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tapOn(tester, find.text('4/5 lengkap'));
      expect(find.text('/t/checklist/t1'), findsOneWidget);
    });

    testWidgets('visa card carries source, check date and disclaimer', (tester) async {
      await pumpScreen(tester, const TravellerHomeScreen(), size: const Size(400, 2000), handler: (_) => ok({
            ...emptyHome,
            'visa_status': {
              'status': 'visa_required',
              'official_source_url': 'https://visa.example',
              'last_verified_at': '2026-11-02',
              'disclaimer': 'Selalu konfirmasi ke kedutaan.',
            },
          }));
      expect(find.text('Perlu visa'), findsOneWidget);
      expect(find.text('Dicek 2 Nov 2026'), findsOneWidget);
      expect(find.text('Selalu konfirmasi ke kedutaan.'), findsOneWidget);
      expect(find.text('Sumber resmi'), findsOneWidget);
    });

    testWidgets('error offers a retry that refetches', (tester) async {
      var calls = 0;
      await pumpScreen(tester, const TravellerHomeScreen(),
          handler: (_) => ++calls == 1 ? apiFail('INTERNAL_ERROR', 500) : ok(emptyHome));
      await tapOn(tester, find.text('Coba lagi'));
      expect(calls, 2);
      expect(find.widgetWithText(ActionChip, 'Booking'), findsOneWidget);
    });

    testWidgets('another account in the same tab refetches', (tester) async {
      var calls = 0;
      await pumpScreen(tester, const TravellerHomeScreen(),
          handler: (_) => ok({...emptyHome, 'unread_notifications': ++calls}),
          overrides: [sessionProvider.overrideWith(FakeSession.new)]);
      final container = ProviderScope.containerOf(tester.element(find.byType(TravellerHomeScreen)));
      (container.read(sessionProvider.notifier) as FakeSession).switchTo('b');
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('wide screen does not overflow', (tester) async {
      await pumpScreen(tester, const TravellerHomeScreen(),
          size: const Size(1200, 900), handler: (_) => ok({...emptyHome, 'recommended_tour_guides': [guide(), guide()]}));
      expect(tester.takeException(), isNull);
    });
  });

  group('explore', () {
    testWidgets('search and interests are sent to the server', (tester) async {
      final queries = <Map<String, String>>[];
      await pumpScreen(tester, const ExploreScreen(), handler: (r) {
        queries.add(r.uri.queryParameters);
        return ok(<Object?>[]);
      });
      expect(find.text('Belum ada destinasi'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'tokyo');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tapOn(tester, find.widgetWithText(FilterChip, 'Kuliner'));
      expect(queries.last, containsPair('q', 'tokyo'));
      expect(queries.last, containsPair('interests', 'food'));
    });

    testWidgets('muat lagi asks for the next page and appends', (tester) async {
      Map<String, Object?> destination(String id) => {'id': id, 'name': 'Kota $id', 'photo_url': null, 'tags': null};
      await pumpScreen(tester, const ExploreScreen(), handler: (r) {
        final page = int.parse(r.uri.queryParameters['page']!);
        return ok([destination('$page')], meta: {'page': page, 'per_page': 1, 'total': 2});
      });
      await tapOn(tester, find.text('Muat lagi'));
      expect(find.text('Kota 1'), findsOneWidget);
      expect(find.text('Kota 2'), findsOneWidget);
      expect(find.text('Muat lagi'), findsNothing);
    });

    testWidgets('maps without a key says so', (tester) async {
      await pumpScreen(tester, const ExploreScreen(),
          handler: (r) => r.path.contains('/maps/') ? apiFail('MAPS_UNAVAILABLE', 503) : ok(<Object?>[]));
      await tapOn(tester, find.text('Peta'));
      await tester.enterText(find.byType(TextField), 'museum');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Layanan peta belum tersedia.'), findsOneWidget);
    });

    testWidgets('map search opens a route and shows travel time', (tester) async {
      final opened = <Uri>[];
      Map<String, String>? route;
      await pumpScreen(tester, const ExploreScreen(), overrides: [
        linkOpenerProvider.overrideWithValue((url) async {
          opened.add(url);
          return true;
        }),
        positionProvider.overrideWithValue(() async => (lat: -6.2, lng: 106.8)),
      ], handler: (r) {
        if (r.path.contains('places/search')) {
          return ok([
            {'name': 'Museum Nasional', 'address': 'Jakarta', 'latitude': -6.17, 'longitude': 106.82, 'rating': 4.6, 'directions_url': 'https://maps.example/dir'},
          ]);
        }
        if (r.path.contains('maps/route')) {
          route = r.uri.queryParameters;
          return ok({'route': {'distance_km': 4.2, 'travel_time_minutes': 15, 'mode': 'drive'}});
        }
        return ok(<Object?>[]);
      });
      await tapOn(tester, find.text('Peta'));
      await tester.enterText(find.byType(TextField), 'museum');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tapOn(tester, find.text('Buka rute'));
      expect(opened.single.toString(), 'https://maps.example/dir');
      await tapOn(tester, find.text('Waktu tempuh'));
      expect(route, containsPair('from_lat', '-6.2'));
      expect(route, containsPair('to_lng', '106.82'));
      expect(find.text('4.2 km, sekitar 15 menit'), findsOneWidget);
    });

    testWidgets('country page shows unknown visa as no data', (tester) async {
      await pumpScreen(tester, const CountryScreen(id: 'c1'), handler: (_) => ok({
            'id': 'c1',
            'name': 'Jepang',
            'languages': null,
            'emergency_numbers': null,
            'popular_destinations': null,
            'visa_info': {'status': 'unknown', 'message': 'x'},
          }));
      expect(find.text('Belum ada data visa'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('details', () {
    testWidgets('destination with missing fields renders and links to guides', (tester) async {
      await pumpScreen(tester, const DestinationScreen(id: 'd1'),
          handler: (r) => r.path.contains('tourist-places')
              ? ok(<Object?>[])
              : ok({'id': 'd1', 'name': 'Tokyo', 'tags': null, 'country': null}));
      expect(find.text('Belum ada tempat wisata'), findsOneWidget);
      expect(find.text('Buka peta'), findsNothing);
      await tapOn(tester, find.text('Cari pemandu'));
      expect(find.text('/t/guides?destination_id=d1'), findsOneWidget);
    });

    testWidgets('place without crowd data says unavailable', (tester) async {
      await pumpScreen(tester, const PlaceScreen(id: 'p1'), handler: (_) => ok({
            'id': 'p1',
            'name': 'Kuil $longName',
            'estimated_cost': '50000',
            'cost_currency': 'IDR',
            'opening_hours': null,
            'crowd': {'source': 'unavailable', 'label': 'Data Tidak Tersedia', 'current_level': null, 'typical_busyness': null},
          }));
      expect(find.text('Data Tidak Tersedia'), findsOneWidget);
      expect(find.textContaining('Sepi'), findsNothing);
      expect(find.text('IDR 50.000'), findsOneWidget);
      expect(find.text('Buka rute'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('guides', () {
    testWidgets('a price without currency sends nothing', (tester) async {
      final guideQueries = <RequestOptions>[];
      await pumpScreen(tester, const GuideSearchScreen(destinationId: 'd1'), handler: (r) {
        if (r.path.contains('/tour-guides')) guideQueries.add(r);
        return ok(<Object?>[]);
      });
      expect(guideQueries.single.uri.queryParameters, containsPair('destination_id', 'd1'));
      expect(find.text('Belum ada pemandu yang cocok'), findsOneWidget);
      await tapOn(tester, find.text('Filter'));
      await tester.enterText(find.widgetWithText(TextFormField, 'Harga maksimum'), '2000000');
      await tapOn(tester, find.text('Terapkan'));
      expect(find.text('Pilih mata uang'), findsOneWidget);
      expect(guideQueries, hasLength(1));

      await tapOn(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Mata uang'));
      await tester.tap(find.text('IDR').last);
      await tester.pumpAndSettle();
      await tapOn(tester, find.text('Terapkan'));
      expect(guideQueries.last.uri.queryParameters, containsPair('max_price', '2000000'));
      expect(guideQueries.last.uri.queryParameters, containsPair('currency', 'IDR'));
    });

    testWidgets('profile: Pesan opens the booking page of that schedule', (tester) async {
      await pumpScreen(tester, const GuideScreen(id: 'g1'),
          handler: (_) => ok(guide(
                schedules: [schedule()],
                reviews: [
                  {'id': 'r1', 'rating': 5, 'comment': null, 'traveller_name': 'Siti A.', 'created_at': '2026-11-01T10:00:00Z'},
                ],
              )));
      expect(find.text('29 Des 2026, 09:00–17:00 (Asia/Tokyo)'), findsOneWidget);
      expect(find.text('IDR 1.500.000'), findsOneWidget);
      expect(find.text('Siti A.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tapOn(tester, find.text('Pesan'));
      expect(find.text('/t/book/s1'), findsOneWidget);
    });

    testWidgets('profile: full schedule cannot be booked, empty lists explain', (tester) async {
      await pumpScreen(tester, const GuideScreen(id: 'g1'),
          handler: (_) => ok(guide(schedules: [schedule(remaining: 0)])));
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Penuh')).onPressed, isNull);
      expect(find.text('Belum ada ulasan'), findsWidgets);
    });
  });

  testWidgets('pages outside the shells fit a wide screen', (tester) async {
    const wide = Size(1200, 900);
    await pumpScreen(tester, const GuideScreen(id: 'g1'),
        size: wide, handler: (_) => ok(guide(schedules: [schedule(), schedule(id: 's2')])));
    expect(tester.takeException(), isNull);
    await pumpScreen(tester, const DestinationScreen(id: 'd1'),
        size: wide,
        handler: (r) => r.path.contains('tourist-places')
            ? ok([
                {'id': 'p1', 'name': longName},
              ])
            : ok({'id': 'd1', 'name': longName}));
    expect(tester.takeException(), isNull);
  });
}
