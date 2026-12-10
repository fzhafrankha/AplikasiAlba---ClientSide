// Models, providers and wording for trips, itinerary and the AI planner.
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../auth/auth.dart';

/// Server `AI_TIMEOUT` is 120s, far above the app's normal request timeout.
const aiTimeout = Duration(seconds: 150);

/// Backend limits.
const maxTripDays = 60;
const maxTravellers = 50;
const maxChatLength = 4000;
const maxNotesLength = 500;
const maxTitleLength = 150;

const conversationsShown = 50;

/// shortcut: one page of 100 (the server maximum); paginate if a country or destination ever has more.
const catalogPageSize = 100;

/// How far ahead the date picker goes.
const planningHorizon = Duration(days: 730);

/// Same text as the backend's `ai.Disclaimer`, for history and stored AI itineraries,
/// which come without one.
const aiDisclaimer = 'Rekomendasi AI bersifat asisten perencanaan, bukan sumber hukum resmi untuk visa, '
    'imigrasi, atau keabsahan dokumen. Selalu cek kembali ke sumber resmi.';

const tripStatuses = {
  'planning': 'Rencana',
  'upcoming': 'Akan datang',
  'ongoing': 'Berlangsung',
  'completed': 'Selesai',
  'cancelled': 'Dibatalkan',
};

const budgetLevels = {'low': 'Hemat', 'medium': 'Sedang', 'high': 'Nyaman', 'luxury': 'Mewah'};

const interests = {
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

const travelPurposes = {
  'tourism': 'Liburan',
  'business': 'Bisnis',
  'study': 'Belajar',
  'work': 'Kerja',
  'transit': 'Transit',
  'family': 'Keluarga',
};

const currencies = ['IDR', 'USD', 'EUR', 'SGD', 'MYR', 'JPY', 'KRW', 'CNY', 'THB', 'SAR', 'AUD', 'GBP'];

const _messages = {
  'AI_NOT_CONFIGURED': 'Asisten AI belum diaktifkan di server ini.',
  'AI_UNAVAILABLE': 'Asisten AI lagi sibuk. Coba lagi sebentar.',
  'AI_REFUSED': 'Asisten AI nggak bisa memproses permintaan ini. Coba ubah kalimatnya.',
  'AI_INCOMPLETE': 'Jawaban AI terpotong. Coba minta yang lebih singkat.',
  'TRIP_NOT_FOUND': 'Trip ini nggak ditemukan.',
  'TRIP_CLOSED': 'Trip sudah selesai atau dibatalkan.',
  'TRIP_IN_PAST': 'Tanggal mulai nggak boleh di masa lalu.',
  'INVALID_TRIP_STATUS': 'Status trip sudah berubah. Muat ulang dulu.',
  'TRIP_HAS_ACTIVE_BOOKINGS': 'Masih ada booking aktif di trip ini. Batalkan dulu di Booking saya.',
  'TRIP_NOT_DELETABLE': 'Hanya trip rencana atau batal yang bisa dihapus.',
  'DESTINATION_COUNTRY_MISMATCH': 'Destinasi itu bukan di negara yang dipilih.',
  'ITINERARY_ITEM_NOT_FOUND': 'Kegiatan ini sudah nggak ada. Muat ulang dulu.',
  'CONVERSATION_NOT_FOUND': 'Percakapan ini sudah nggak ada.',
};

String tripError(Object error) => (error is ApiException ? _messages[error.code] : null) ?? errorText(error);

String? _text(Object? value) => value is String && value.isNotEmpty ? value : null;

int _int(Object? value) => value is num ? value.toInt() : 0;

DateTime? _date(Object? value) => value is String ? DateTime.tryParse(value) : null;

List<Map<String, dynamic>> _maps(Object? value) =>
    [if (value is List) ...value.whereType<Map<String, dynamic>>()];

class Trip {
  Trip(Map<String, dynamic> j)
      : id = '${j['id']}',
        title = _text(j['title']) ?? 'Trip tanpa judul',
        countryId = _text(j['country_id']) ?? '',
        countryName = _text(j['country_name']) ?? '',
        destinationId = _text(j['destination_id']),
        destinationName = _text(j['destination_name']),
        start = _date(j['start_date']),
        end = _date(j['end_date']),
        days = _int(j['duration_days']),
        travellers = _int(j['traveller_count']),
        budgetLevel = _text(j['budget_level']),
        budgetAmount = j['budget_amount']?.toString(),
        budgetCurrency = _text(j['budget_currency']),
        preferences = [if (j['preferences'] is List) ...(j['preferences'] as List).whereType<String>()],
        purpose = _text(j['travel_purpose']),
        status = _text(j['status']) ?? '',
        itinerary = [for (final d in _maps(j['itinerary'])) ItineraryDay(d)];

  final String id, title, countryId, countryName, status;
  final String? destinationId, destinationName, budgetLevel, budgetAmount, budgetCurrency, purpose;
  final DateTime? start, end;
  final int days, travellers;
  final List<String> preferences;

  /// Only filled by `GET /trips/:id`.
  final List<ItineraryDay> itinerary;

  String get place => [?destinationName, if (countryName.isNotEmpty) countryName].join(', ');
  String get statusLabel => tripStatuses[status] ?? status;

  // What the server accepts per status (trip/service.go).
  bool get canEdit => status == 'planning' || status == 'upcoming';
  bool get canPlan => canEdit || status == 'ongoing';
  bool get canConfirm => status == 'planning';
  bool get canCancel => canEdit;
  bool get canDelete => status == 'planning' || status == 'cancelled';
}

class ItineraryDay {
  ItineraryDay(Map<String, dynamic> j)
      : number = _int(j['day_number']),
        date = _date(j['date']),
        byAi = j['generated_by'] == 'ai',
        items = [for (final i in _maps(j['items'])) ItineraryItem(i)];

  final int number;
  final DateTime? date;
  final bool byAi;
  final List<ItineraryItem> items;
}

class ItineraryItem {
  ItineraryItem(Map<String, dynamic> j)
      : id = '${j['id']}',
        title = _text(j['title']) ?? 'Tanpa judul',
        start = _text(j['start_time']),
        end = _text(j['end_time']),
        notes = _text(j['notes']),
        travelMinutes = _int(j['travel_minutes_from_prev']),
        edited = j['edited_by_user'] == true,
        directionsUrl = _text(j['directions_url']);

  final String id, title;
  final String? start, end, notes, directionsUrl;
  final int travelMinutes;
  final bool edited;
}

/// An id with a name: countries, destinations, tourist places.
typedef Named = ({String id, String name});

List<Named> _named(Object? list) =>
    [for (final j in _maps(list)) (id: '${j['id']}', name: _text(j['name']) ?? '-')];

/// Refetches when another account signs in on this tab.
void _perAccount(Ref ref) => ref.watch(sessionProvider.select((s) => s is SignedIn ? s.user.id : null));

typedef TripList = ({List<Trip> trips, int page, bool hasMore});

class TripsController extends AsyncNotifier<TripList> {
  TripsController(this.status);
  final String? status;

  @override
  Future<TripList> build() {
    _perAccount(ref);
    return _fetch(1, const []);
  }

  Future<TripList> _fetch(int page, List<Trip> before) async {
    final res = await ref.read(apiClientProvider).getPage('/trips', query: {
      'status': ?status,
      'page': page,
      'per_page': AppConfig.pageSize,
    });
    return (trips: [...before, ...res.items.map(Trip.new)], page: res.page, hasMore: res.hasMore);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore) return;
    final next = await _fetch(current.page + 1, current.trips);
    if (ref.mounted) state = AsyncData(next);
  }
}

final tripsProvider =
    AsyncNotifierProvider.autoDispose.family<TripsController, TripList, String?>(TripsController.new);

final tripProvider = FutureProvider.autoDispose.family<Trip, String>((ref, id) async {
  _perAccount(ref);
  return Trip(await ref.watch(apiClientProvider).get('/trips/$id') as Map<String, dynamic>);
});

final countriesProvider = FutureProvider.autoDispose<List<Named>>(
  (ref) async => _named(await ref.watch(apiClientProvider).get('/countries')),
);

final destinationsProvider = FutureProvider.autoDispose.family<List<Named>, String>(
  (ref, countryId) async => _named((await ref
          .watch(apiClientProvider)
          .getPage('/countries/$countryId/destinations', query: {'per_page': catalogPageSize}))
      .items),
);

final placesProvider = FutureProvider.autoDispose.family<List<Named>, String>(
  (ref, destinationId) async => _named((await ref
          .watch(apiClientProvider)
          .getPage('/destinations/$destinationId/tourist-places', query: {'per_page': catalogPageSize}))
      .items),
);

/// Same session and token manager as [apiClientProvider], with a receive timeout long
/// enough for the AI. For AI calls only.
final aiApiProvider = Provider<ApiClient>((ref) {
  Dio dio() => Dio(BaseOptions(
        baseUrl: appConfig.apiRoot.toString(),
        connectTimeout: AppConfig.requestTimeout,
        receiveTimeout: aiTimeout,
      ));
  return ApiClient(dio()..interceptors.add(AuthInterceptor(ref.watch(tokenManagerProvider), dio())));
});

typedef Conversation = ({String id, String title, DateTime? updatedAt});

final conversationsProvider = FutureProvider.autoDispose<List<Conversation>>((ref) async {
  _perAccount(ref);
  final data = await ref
      .watch(apiClientProvider)
      .get('/ai/conversations', query: {'per_page': conversationsShown});
  return [
    for (final j in _maps(data))
      (id: '${j['id']}', title: _text(j['title']) ?? 'Percakapan', updatedAt: _date(j['updated_at'])),
  ];
});

typedef ChatMessage = ({bool mine, String text});

final messagesProvider = FutureProvider.autoDispose.family<List<ChatMessage>, String>((ref, id) async {
  _perAccount(ref);
  final data = await ref.watch(apiClientProvider).get('/ai/conversations/$id/messages');
  return [for (final j in _maps(data)) (mine: j['role'] == 'user', text: _text(j['content']) ?? '')];
});

/// `fresh: true` makes the server skip its 6 hour cache.
final recommendationProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, ({String tripId, bool fresh})>((ref, arg) async {
  _perAccount(ref);
  return await ref.watch(aiApiProvider).post('/ai/recommendations', body: {
    'trip_id': arg.tripId,
    'fresh': arg.fresh,
  }) as Map<String, dynamic>;
});
