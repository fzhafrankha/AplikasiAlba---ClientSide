import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/tokens.dart';
import '../../core/upload.dart';
import '../auth/auth.dart';

// Tunables. Currencies mirror the backend default `supported_currencies`; the server has the last word.
const guideCurrencies = ['IDR', 'USD', 'SGD', 'MYR', 'PHP', 'THB', 'VND'];
const defaultCurrency = 'IDR';
const zeroDecimalCurrencies = {'IDR', 'VND', 'JPY', 'KRW'};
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
  'vi': 'Vietnam',
};
const scheduleHorizonDays = 730;
const defaultStartHour = 9;
const maxCapacity = 500;
const maxKycDocuments = 10;
const maxCertifications = 20;
const destinationPageSize = 100;

const verificationLabels = {
  'unsubmitted': 'Belum diverifikasi',
  'pending': 'Menunggu verifikasi admin',
  'verified': 'Terverifikasi',
  'rejected': 'Verifikasi ditolak',
};
const scheduleStatusLabels = {
  'draft': 'Draf',
  'published': 'Terbit',
  'full': 'Penuh',
  'cancelled': 'Dibatalkan',
  'completed': 'Selesai',
};
const bookingStatusLabels = {
  'pending': 'Menunggu pembayaran',
  'awaiting_verification': 'Menunggu verifikasi',
  'paid': 'Dibayar',
  'confirmed': 'Terkonfirmasi',
  'completed': 'Selesai',
  'cancelled': 'Dibatalkan',
  'refunded': 'Dana dikembalikan',
  'failed': 'Gagal',
};
const earningStatusLabels = {
  'pending': 'Tertahan',
  'available': 'Siap dicairkan',
  'paid_out': 'Sudah dicairkan',
  'reversed': 'Dibatalkan',
};
const payoutStatusLabels = {'pending': 'Diproses', 'paid': 'Sudah ditransfer', 'cancelled': 'Dibatalkan'};

/// An unknown status from a newer server is shown as sent.
String label(Map<String, String> labels, Object? status) => labels[status] ?? '${status ?? '-'}';

String text(Object? value) => value?.toString() ?? '';

Map<String, dynamic> map(Object? value) => value is Map ? value.cast<String, dynamic>() : {};

List<Map<String, dynamic>> maps(Object? value) => [
      if (value is List)
        for (final item in value)
          if (item is Map) item.cast<String, dynamic>(),
    ];

List<String> strings(Object? value) => [if (value is List) for (final item in value) '$item'];

class GuideProfile {
  GuideProfile.fromJson(Map<String, dynamic> j)
      : bio = text(j['bio']),
        experienceYears = text(j['experience_years']),
        languages = strings(j['languages']),
        certifications = strings(j['certifications']),
        basePricePerDay = text(j['base_price_per_day']),
        currency = (j['currency'] as String?) ?? defaultCurrency,
        ratingAvg = text(j['rating_avg']),
        ratingCount = (j['rating_count'] as num?)?.toInt() ?? 0,
        status = (j['verification_status'] as String?) ?? 'unsubmitted',
        note = text(j['verification_note']),
        bankMasked = text(j['bank_account_masked']);

  final String bio, experienceYears, basePricePerDay, currency, ratingAvg, status, note, bankMasked;
  final List<String> languages, certifications;
  final int ratingCount;

  bool get verified => status == 'verified';
}

/// Date and times are the destination's local strings, never converted.
class Schedule {
  Schedule.fromJson(Map<String, dynamic> j)
      : id = text(j['id']),
        destinationId = text(j['destination_id']),
        destinationName = text(j['destination_name']),
        title = text(j['title']),
        description = text(j['description']),
        category = text(j['category']),
        date = text(j['date']),
        startTime = text(j['start_time']),
        endTime = text(j['end_time']),
        timezone = text(j['timezone']),
        capacity = (j['capacity'] as num?)?.toInt() ?? 0,
        bookedCount = (j['booked_count'] as num?)?.toInt() ?? 0,
        price = text(j['price']),
        currency = (j['currency'] as String?) ?? defaultCurrency,
        meetingPoint = text(j['meeting_point']),
        lat = text(j['meeting_point_lat']),
        lng = text(j['meeting_point_lng']),
        mapsUrl = text(j['meeting_point_maps_url']),
        status = text(j['status']),
        cancelledReason = text(j['cancelled_reason']);

  final String id, destinationId, destinationName, title, description, category, date, startTime, endTime;
  final String timezone, price, currency, meetingPoint, lat, lng, mapsUrl, status, cancelledReason;
  final int capacity, bookedCount;
}

/// Ties cached data to the account, so another sign-in refetches.
ApiClient _api(Ref ref) {
  ref.watch(sessionProvider.select((s) => s is SignedIn ? s.user.id : null));
  return ref.watch(apiClientProvider);
}

final guidePickFileProvider = Provider<Future<PickedFile?> Function(UploadPurpose)>((_) => pickFile);

/// [ApiClient] has no `put`: this client sends its `patch` as PUT.
ApiClient guideBankClient(Dio dio) => ApiClient(dio
  ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    options.method = 'PUT';
    handler.next(options);
  })));

final guideBankClientProvider = Provider<ApiClient>((ref) {
  Dio dio() => Dio(BaseOptions(
        baseUrl: appConfig.apiRoot.toString(),
        connectTimeout: AppConfig.requestTimeout,
        receiveTimeout: AppConfig.requestTimeout,
      ));
  return guideBankClient(dio()..interceptors.add(AuthInterceptor(ref.watch(tokenManagerProvider), dio())));
});

final dashboardProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
    (ref) async => map(await _api(ref).get('/me/dashboard')));

final guideProfileProvider = FutureProvider.autoDispose<GuideProfile>(
    (ref) async => GuideProfile.fromJson(map(map(await _api(ref).get('/me'))['profile'])));

final scheduleProvider = FutureProvider.autoDispose.family<Schedule, String>(
    (ref, id) async => Schedule.fromJson(map(await _api(ref).get('/tour-schedules/$id'))));

final participantsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
    (ref, id) async => map(await _api(ref).get('/tour-schedules/$id/registered-travellers')));

class ScheduleQuery extends Notifier<({String status, int pages})> {
  @override
  ({String status, int pages}) build() => (status: '', pages: 1);

  void filter(String status) => state = (status: status, pages: 1);

  void more() => state = (status: state.status, pages: state.pages + 1);
}

final scheduleQueryProvider =
    NotifierProvider.autoDispose<ScheduleQuery, ({String status, int pages})>(ScheduleQuery.new);

final schedulesProvider = FutureProvider.autoDispose<({List<Schedule> items, bool hasMore})>((ref) async {
  final query = ref.watch(scheduleQueryProvider);
  final api = _api(ref);
  final items = <Schedule>[];
  var hasMore = true;
  for (var page = 1; page <= query.pages && hasMore; page++) {
    final result = await api.getPage('/me/tour-schedules', query: {
      if (query.status.isNotEmpty) 'status': query.status,
      'page': page,
      'per_page': AppConfig.pageSize,
    });
    items.addAll(result.items.map(Schedule.fromJson));
    hasMore = result.hasMore;
  }
  return (items: items, hasMore: hasMore);
});

class EarningsPages extends Notifier<int> {
  @override
  int build() => 1;

  void more() => state++;
}

final earningsPagesProvider = NotifierProvider.autoDispose<EarningsPages, int>(EarningsPages.new);

typedef Earnings = ({
  List<Map<String, dynamic>> summary,
  List<Map<String, dynamic>> ledger,
  List<Map<String, dynamic>> payouts,
  bool hasMore,
});

/// `data` is an object here, so `getPage` cannot read it; a full page means there may be more.
final earningsProvider = FutureProvider.autoDispose<Earnings>((ref) async {
  final pages = ref.watch(earningsPagesProvider);
  final api = _api(ref);
  final ledger = <Map<String, dynamic>>[];
  var data = <String, dynamic>{};
  var hasMore = true;
  for (var page = 1; page <= pages && hasMore; page++) {
    data = map(await api.get('/me/earnings', query: {'page': page, 'per_page': AppConfig.pageSize}));
    final rows = maps(data['earnings']);
    ledger.addAll(rows);
    hasMore = rows.length == AppConfig.pageSize;
  }
  return (summary: maps(data['summary']), ledger: ledger, payouts: maps(data['payouts']), hasMore: hasMore);
});

String? requiredText(String? v) => (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

/// Prices stay text until they are encoded into the request.
String? moneyError(String? v, String currency) {
  final value = v?.trim() ?? '';
  if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(value)) return 'Angka saja, misalnya 1500000';
  if (value.contains('.') && zeroDecimalCurrencies.contains(currency)) return '$currency tidak memakai desimal';
  if (RegExp(r'^[0.]+$').hasMatch(value)) return 'Harus lebih dari 0';
  return null;
}
