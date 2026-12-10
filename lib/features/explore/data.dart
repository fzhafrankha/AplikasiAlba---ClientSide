/// Models, labels and providers of the explore area and the traveller home.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../auth/auth.dart';

// Tunables.
const locationTimeout = Duration(seconds: 15);
const priceCurrencies = ['IDR', 'USD', 'SGD', 'MYR', 'THB', 'JPY', 'KRW', 'CNY', 'AUD', 'EUR', 'GBP', 'SAR'];
const guideLanguages = {
  'id': 'Indonesia',
  'en': 'Inggris',
  'ja': 'Jepang',
  'ko': 'Korea',
  'zh': 'Mandarin',
  'ar': 'Arab',
  'fr': 'Prancis',
  'de': 'Jerman',
  'es': 'Spanyol',
  'th': 'Thai',
};
const ratingOptions = ['3', '4', '4.5'];

/// The backend's fixed preference list.
const interestLabels = {
  'nature': 'Alam',
  'culture': 'Budaya',
  'shopping': 'Belanja',
  'food': 'Kuliner',
  'adventure': 'Petualangan',
  'history': 'Sejarah',
  'family': 'Keluarga',
  'luxury': 'Mewah',
  'budget': 'Hemat',
  'photography': 'Fotografi',
};

const crowdLevels = {'low': 'Sepi', 'medium': 'Sedang', 'high': 'Ramai', 'very_high': 'Sangat ramai'};

// The server sends null (or leaves out) any of these.
String? _text(Object? v) => v is String && v.isNotEmpty ? v : null;
String? _decimal(Object? v) => v == null ? null : '$v';
int _int(Object? v) => v is num ? v.toInt() : 0;
double? _number(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');
Map<String, dynamic>? _object(Object? v) => v is Map<String, dynamic> ? v : null;
List<Object?> _list(Object? v) => v is List ? v : const [];
List<String> _strings(Object? v) => [for (final s in _list(v)) '$s'];
List<T> _items<T>(Object? v, T Function(Map<String, dynamic>) parse) =>
    [for (final item in _list(v)) if (item is Map<String, dynamic>) parse(item)];
Map<String, String> _pairs(Object? v) => {if (v is Map) for (final e in v.entries) '${e.key}': '${e.value}'};
DateTime? _date(Object? v) => DateTime.tryParse('${v ?? ''}');

class Destination {
  Destination.fromJson(Map<String, dynamic> j)
      : id = '${j['id'] ?? ''}',
        name = _text(j['name']) ?? 'Tanpa nama',
        photoUrl = _text(j['photo_url']),
        tags = _strings(j['tags']),
        description = _text(j['description']),
        transportation = _text(j['transportation_info']),
        weather = _pairs(j['weather_info']),
        countryId = _text(_object(j['country'])?['id']),
        countryName = _text(_object(j['country'])?['name']),
        mapsUrl = _text(j['maps_url']);

  final String id, name;
  final String? photoUrl, description, transportation, countryId, countryName, mapsUrl;
  final List<String> tags;
  final Map<String, String> weather;
}

class Crowd {
  Crowd.fromJson(Map<String, dynamic>? j)
      : source = _text(j?['source']),
        level = _text(j?['current_level']),
        percent = j?['current_percent'] is num ? _int(j?['current_percent']) : null,
        typical = _items(j?['typical_busyness'], (p) => (hour: '${p['hour'] ?? ''}', percent: _int(p['percent'])));

  final String? source, level;
  final int? percent;
  final List<({String hour, int percent})> typical;
}

/// The three honest states. No data is never shown as a level.
String crowdText(Crowd c) {
  final level = crowdLevels[c.level];
  return switch (c.source) {
    'estimated' => level == null ? 'Perkiraan' : 'Perkiraan: $level',
    'actual' when level != null => 'Saat ini: $level',
    _ => 'Data Tidak Tersedia',
  };
}

class Place {
  Place.fromJson(Map<String, dynamic> j)
      : id = '${j['id'] ?? ''}',
        name = _text(j['name']) ?? 'Tanpa nama',
        category = _text(j['category']),
        photoUrl = _text(j['photo']),
        rating = _decimal(j['rating']),
        description = _text(j['description']),
        address = _text(j['address']),
        openingHours = _pairs(j['opening_hours']),
        website = _text(j['website']),
        phone = _text(j['contact_phone']),
        cost = _decimal(j['estimated_cost']),
        currency = _text(j['cost_currency']),
        lat = _number(j['latitude']),
        lng = _number(j['longitude']),
        mapsUrl = _text(j['maps_url']) ?? _text(j['google_maps_url']),
        directionsUrl = _text(j['directions_url']),
        crowd = Crowd.fromJson(_object(j['crowd']));

  final String id, name;
  final String? category, photoUrl, rating, description, address, website, phone, cost, currency, mapsUrl, directionsUrl;
  final Map<String, String> openingHours;
  final double? lat, lng;
  final Crowd crowd;
}

class Visa {
  Visa.fromJson(Map<String, dynamic> j)
      : status = _text(j['status']),
        type = _text(j['visa_type']),
        maxStayDays = j['max_stay_days'] is num ? _int(j['max_stay_days']) : null,
        sourceUrl = _text(j['official_source_url']),
        lastVerified = _date(j['last_verified_at']),
        disclaimer = _text(j['disclaimer']);

  final String? status, type, sourceUrl, disclaimer;
  final int? maxStayDays;
  final DateTime? lastVerified;
}

class Country {
  Country.fromJson(Map<String, dynamic> j)
      : id = '${j['id'] ?? ''}',
        name = _text(j['name']) ?? 'Tanpa nama',
        flag = _text(j['flag_emoji']) ?? '',
        facts = {
          'Nama resmi': ?_text(j['official_name']),
          'Kode telepon': ?_text(j['calling_code']),
          'Bahasa': ?(_strings(j['languages']).isEmpty ? null : _strings(j['languages']).join(', ')),
          'Mata uang': ?_text(j['currency']),
          'Zona waktu': ?_text(j['timezone']),
          'Iklim': ?_text(j['climate_info']),
          'Budaya': ?_text(j['culture_notes']),
          'Transportasi': ?_text(j['transportation_info']),
          'Aturan setempat': ?_text(j['local_regulations']),
          'Keamanan': ?_text(j['safety_info']),
        },
        emergencyNumbers = _pairs(j['emergency_numbers']),
        visa = _object(j['visa_info']) == null ? null : Visa.fromJson(_object(j['visa_info'])!),
        popular = _items(j['popular_destinations'], Destination.fromJson);

  final String id, name, flag;
  final Map<String, String> facts, emergencyNumbers;
  final Visa? visa;
  final List<Destination> popular;
}

class Schedule {
  Schedule.fromJson(Map<String, dynamic> j)
      : id = '${j['id'] ?? ''}',
        title = _text(j['title']) ?? 'Tur tanpa judul',
        description = _text(j['description']),
        destinationName = _text(j['destination_name']),
        date = _date(j['date']),
        startTime = _text(j['start_time']),
        endTime = _text(j['end_time']),
        timezone = _text(j['timezone']),
        remaining = _int(j['remaining']),
        price = _decimal(j['price']),
        currency = _text(j['currency']),
        meetingPoint = _text(j['meeting_point']),
        meetingPointUrl = _text(j['meeting_point_maps_url']);

  final String id, title;
  final String? description, destinationName, startTime, endTime, timezone, price, currency, meetingPoint, meetingPointUrl;

  /// Calendar date and times are local to the destination; never converted.
  final DateTime? date;
  final int remaining;
}

class Review {
  Review.fromJson(Map<String, dynamic> j)
      : name = _text(j['traveller_name']) ?? 'Traveller',
        rating = _int(j['rating']),
        comment = _text(j['comment']),
        createdAt = _date(j['created_at'])?.toLocal();

  final String name;
  final int rating;
  final String? comment;
  final DateTime? createdAt;
}

class Guide {
  Guide.fromJson(Map<String, dynamic> j)
      : id = '${j['id'] ?? ''}',
        name = _text(j['name']) ?? 'Pemandu',
        photoUrl = _text(j['photo_url']),
        bio = _text(j['bio']),
        experienceYears = j['experience_years'] is num ? _int(j['experience_years']) : null,
        languages = _strings(j['languages']),
        certifications = _strings(j['certifications']),
        rating = _decimal(j['rating_avg']),
        ratingCount = _int(j['rating_count']),
        minPrice = _decimal(j['min_price']),
        minPriceCurrency = _text(j['min_price_currency']),
        schedules = _items(j['upcoming_schedules'], Schedule.fromJson),
        reviews = _items(j['reviews'], Review.fromJson);

  final String id, name;
  final String? photoUrl, bio, rating, minPrice, minPriceCurrency;
  final int? experienceYears;
  final int ratingCount;
  final List<String> languages, certifications;
  final List<Schedule> schedules;
  final List<Review> reviews;
}

class HomeData {
  HomeData.fromJson(Map<String, dynamic> j)
      : trip = _trip(_object(j['upcoming_trip'])),
        documents = _object(j['document_status']) == null
            ? null
            : (
                done: _int(_object(j['document_status'])!['completed_count']),
                total: _int(_object(j['document_status'])!['total_count']),
              ),
        visa = _object(j['visa_status']) == null ? null : Visa.fromJson(_object(j['visa_status'])!),
        destinations = _items(j['recommended_destinations'], Destination.fromJson),
        guides = _items(j['recommended_tour_guides'], Guide.fromJson),
        unread = _int(j['unread_notifications']);

  static HomeTrip? _trip(Map<String, dynamic>? t) => t == null
      ? null
      : (
          id: '${t['id'] ?? ''}',
          title: _text(t['title']) ?? 'Trip kamu',
          place: [?_text(t['destination_name']), ?_text(t['country_name'])].join(', '),
          start: _date(t['start_date']),
          end: _date(t['end_date']),
          status: _text(t['status']),
        );

  final HomeTrip? trip;
  final ({int done, int total})? documents;
  final Visa? visa;
  final List<Destination> destinations;
  final List<Guide> guides;
  final int unread;
}

typedef HomeTrip = ({String id, String title, String place, DateTime? start, DateTime? end, String? status});

String? currentUserId(WidgetRef ref) => ref.watch(sessionProvider.select((s) => s is SignedIn ? s.user.id : null));

Future<Map<String, dynamic>> _getObject(Ref ref, String path) async =>
    await ref.watch(apiClientProvider).get(path) as Map<String, dynamic>;

/// Keyed by user id, so another account starts empty instead of reusing data.
final homeProvider = FutureProvider.autoDispose
    .family<HomeData, String?>((ref, _) async => HomeData.fromJson(await _getObject(ref, '/home')));

/// The visa block depends on the account's nationality, hence the user in the key.
final countryProvider = FutureProvider.autoDispose.family<Country, ({String id, String? userId})>(
    (ref, key) async => Country.fromJson(await _getObject(ref, '/countries/${key.id}')));

final countriesProvider = FutureProvider.autoDispose.family<List<Country>, String>((ref, search) async =>
    _items(await ref.watch(apiClientProvider).get('/countries', query: {if (search.isNotEmpty) 'search': search}), Country.fromJson));

final destinationProvider = FutureProvider.autoDispose
    .family<Destination, String>((ref, id) async => Destination.fromJson(await _getObject(ref, '/destinations/$id')));

final placeProvider = FutureProvider.autoDispose
    .family<Place, String>((ref, id) async => Place.fromJson(await _getObject(ref, '/tourist-places/$id')));

final guideProvider = FutureProvider.autoDispose
    .family<Guide, String>((ref, id) async => Guide.fromJson(await _getObject(ref, '/tour-guides/$id')));

/// For the destination dropdown of the guide filter (100 is the server's page cap).
final destinationOptionsProvider = FutureProvider.autoDispose<List<Destination>>((ref) async =>
    [for (final d in (await ref.watch(apiClientProvider).getPage('/destinations', query: {'per_page': 100})).items) Destination.fromJson(d)]);

/// Core has no text for the maps codes, so it travels as the server message.
ApiException mapsError(ApiException e) => switch (e.code) {
      'MAPS_UNAVAILABLE' => const ApiException('MAPS_UNAVAILABLE', serverMessage: 'Layanan peta belum tersedia.'),
      'ROUTE_NOT_FOUND' => const ApiException('ROUTE_NOT_FOUND', serverMessage: 'Rute nggak ditemukan.'),
      _ => e,
    };

final mapSearchProvider = FutureProvider.autoDispose.family<List<Place>, String>((ref, q) async {
  try {
    return _items(await ref.watch(apiClientProvider).get('/maps/places/search', query: {'q': q, 'lang': 'id'}), Place.fromJson);
  } on ApiException catch (e) {
    throw mapsError(e);
  }
});

/// A paginated list that grows with "Muat lagi". The key is the path with its filters.
class PagedNotifier extends AsyncNotifier<Paged> {
  PagedNotifier(this.url);
  final String url;

  @override
  Future<Paged> build() => _page(1);

  Future<Paged> _page(int page) =>
      ref.read(apiClientProvider).getPage(url, query: {'page': page, 'per_page': AppConfig.pageSize});

  Future<void> loadMore() async {
    final current = state.value!;
    final next = await _page(current.page + 1);
    if (!ref.mounted || !identical(state.value, current)) return;
    state = AsyncData(
        (items: [...current.items, ...next.items], page: next.page, perPage: next.perPage, total: next.total));
  }
}

final pagedProvider = AsyncNotifierProvider.autoDispose.family<PagedNotifier, Paged, String>(PagedNotifier.new);

final linkOpenerProvider =
    Provider<Future<bool> Function(Uri)>((_) => (url) => launchUrl(url, mode: LaunchMode.externalApplication));

typedef Coordinates = ({double lat, double lng});

/// Asks for the device position, only when the user taps for a travel time.
final positionProvider = Provider<Future<Coordinates> Function()>((_) => () async {
      if (await Geolocator.checkPermission() == LocationPermission.denied) await Geolocator.requestPermission();
      final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(timeLimit: locationTimeout));
      return (lat: p.latitude, lng: p.longitude);
    });
