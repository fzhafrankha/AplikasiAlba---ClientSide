import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/tokens.dart';
import '../../core/upload.dart';
import '../auth/auth.dart';

/// Tunables. Length and range limits mirror the backend's request rules.
const formWidth = 640.0;
const maxParticipants = 50;
const reasonMinLength = 3;
const reasonMaxLength = 255;
const commentMaxLength = 2000;
const maxRating = 5;
const transferDateLookback = Duration(days: 30);

/// Cancelled and refunded bookings checked for refunds, per status.
const refundScanLimit = 50;

const _zeroDecimalCurrencies = {'IDR', 'VND', 'JPY', 'KRW'};

typedef Json = Map<String, dynamic>;

String _s(Object? v) => v is String ? v : '';
int _i(Object? v) => v is num ? v.toInt() : 0;
Json _m(Object? v) => v is Map<String, dynamic> ? v : const {};
List<Json> _l(Object? v) => v is List ? v.whereType<Json>().toList() : const [];
DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v) : null;

String money(String amount, String currency) => amount.isEmpty ? '-' : formatMoney(amount, currency);

/// The transfer amount the user typed, as plain decimal text. Null when it is
/// not a positive amount or could be read two ways ("1.500" in USD).
String? amountText(String input, String currency) {
  var text = input.replaceAll(' ', '');
  if (_zeroDecimalCurrencies.contains(currency)) {
    if (RegExp(r'^\d{1,3}([.,]\d{3})+$').hasMatch(text)) text = text.replaceAll(RegExp('[.,]'), '');
    if (!RegExp(r'^\d+$').hasMatch(text)) return null;
  } else {
    text = text.replaceAll(',', '.');
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) return null;
  }
  return RegExp('[1-9]').hasMatch(text) ? text : null;
}

class Schedule {
  Schedule.fromJson(Json j)
      : id = _s(j['id']),
        title = _s(j['title']),
        destination = _s(j['destination_name']),
        guideName = _s(_m(j['guide'])['name']),
        date = _s(j['date']),
        startTime = _s(j['start_time']),
        endTime = _s(j['end_time']),
        timezone = _s(j['timezone']),
        startsAt = _time(j['starts_at']),
        meetingPoint = _s(j['meeting_point']),
        price = _s(j['price']),
        currency = _s(j['currency']),
        remaining = _i(j['remaining']),
        status = _s(j['status']);

  final String id, title, destination, guideName, date, startTime, endTime, timezone;
  final String meetingPoint, price, currency, status;
  final DateTime? startsAt;
  final int remaining;

  /// Date and time are the destination's local time, so they are shown as sent.
  String get when {
    final day = DateTime.tryParse(date);
    final hours = startTime.isEmpty ? '' : ', $startTime–$endTime';
    return '${day == null ? date : formatDate(day)}$hours${timezone.isEmpty ? '' : ' ($timezone)'}';
  }
}

class Booking {
  Booking.fromJson(Json j)
      : id = _s(j['id']),
        status = _s(j['status']),
        paymentStatus = _s(j['payment_status']),
        participants = _i(j['participant_count']),
        unitPrice = _s(j['unit_price']),
        totalPrice = _s(j['total_price']),
        currency = _s(j['currency']),
        payBefore = _time(j['hold_expires_at']),
        cancelledReason = _s(j['cancelled_reason']),
        schedule = Schedule.fromJson(_m(j['schedule'])),
        travellerName = _s(_m(j['traveller'])['name']),
        canReview = j['can_review'] == true,
        refundPreview = j['refund_preview'] is Map
            ? (percent: _s(_m(j['refund_preview'])['percent']), amount: _s(_m(j['refund_preview'])['amount']))
            : null;

  final String id, status, paymentStatus, unitPrice, totalPrice, currency, cancelledReason, travellerName;
  final int participants;
  final DateTime? payBefore;
  final Schedule schedule;
  final bool canReview;
  final ({String percent, String amount})? refundPreview;

  String get title => schedule.title.isEmpty ? 'Booking' : schedule.title;
  bool get isPaid => status == 'paid' || status == 'confirmed';
  bool get cancellable =>
      status == 'pending' ||
      status == 'awaiting_verification' ||
      (isPaid && (schedule.startsAt?.isAfter(DateTime.now()) ?? true));
}

class BankAccount {
  BankAccount.fromJson(Json j)
      : id = _s(j['id']),
        bank = _s(j['bank_name']),
        number = _s(j['account_number']),
        holder = _s(j['account_holder']),
        notes = _s(j['notes']);

  final String id, bank, number, holder, notes;
}

class PaymentProof {
  PaymentProof.fromJson(Json j)
      : status = _s(j['status']),
        transferred = _s(j['transferred_amount']),
        currency = _s(j['currency']),
        senderName = _s(j['sender_name']),
        senderBank = _s(j['sender_bank']),
        reviewNote = _s(j['review_note']),
        proofUrl = _s(j['proof_url']),
        submittedAt = _time(j['submitted_at']);

  final String status, transferred, currency, senderName, senderBank, reviewNote, proofUrl;
  final DateTime? submittedAt;
}

class Instructions {
  Instructions.fromJson(Json j)
      : status = _s(j['booking_status']),
        amount = _s(j['amount']),
        currency = _s(j['currency']),
        accounts = _l(j['bank_accounts']).map(BankAccount.fromJson).toList(),
        latest = j['latest_payment'] is Map ? PaymentProof.fromJson(_m(j['latest_payment'])) : null,
        steps = (j['steps'] is List ? j['steps'] as List : const []).whereType<String>().toList();

  final String status, amount, currency;
  final List<BankAccount> accounts;
  final PaymentProof? latest;
  final List<String> steps;
}

class Refund {
  Refund.fromJson(Json j)
      : bookingId = _s(j['booking_id']),
        amount = _s(j['amount']),
        currency = _s(j['currency']),
        percent = _s(j['percent']),
        status = _s(j['status']),
        reason = _s(j['reason']),
        reference = _s(j['reference']),
        proofUrl = _s(j['proof_url']),
        accountProvided = j['account_provided'] == true,
        // The server masks the number before it leaves.
        account = [
          _m(j['destination_account'])['bank_name'],
          _m(j['destination_account'])['account_number'],
          _m(j['destination_account'])['account_holder'],
        ].whereType<String>().join(' · ');

  final String bookingId, amount, currency, percent, status, reason, reference, proofUrl, account;
  final bool accountProvided;

  bool get pending => status == 'pending';
  bool get needsAccount => pending && !accountProvided;
}

/// Refetches the data when another account signs in on this tab.
ApiClient _api(Ref ref) {
  ref.watch(sessionProvider.select((s) => s is SignedIn ? s.user.id : null));
  return ref.watch(apiClientProvider);
}

Future<Booking> _booking(Ref ref, String id) async =>
    Booking.fromJson(_m(await _api(ref).get('/bookings/$id')));

Future<Instructions> _instructions(Ref ref, String id) async =>
    Instructions.fromJson(_m(await _api(ref).get('/bookings/$id/payment-instructions')));

final bookingProvider = FutureProvider.autoDispose.family<Booking, String>(_booking);

/// The cancel page reads its own copy: the refund preview ages, and a refresh
/// from elsewhere must not rebuild a half-filled form.
final cancelBookingProvider = FutureProvider.autoDispose.family<Booking, String>(_booking);

final instructionsProvider = FutureProvider.autoDispose.family<Instructions, String>(_instructions);

/// Same reason as [cancelBookingProvider]: the proof form keeps its file and key.
final payInstructionsProvider = FutureProvider.autoDispose.family<Instructions, String>(_instructions);

final bookingsProvider =
    FutureProvider.autoDispose.family<({List<Booking> items, bool hasMore}), ({String? status, int page})>(
        (ref, q) async {
  final page = await _api(ref).getPage('/bookings',
      query: {'status': ?q.status, 'page': q.page, 'per_page': AppConfig.pageSize});
  return (items: page.items.map(Booking.fromJson).toList(), hasMore: page.hasMore);
});

final scheduleProvider = FutureProvider.autoDispose.family<Schedule, String>(
    (ref, id) async => Schedule.fromJson(_m(await _api(ref).get('/tour-schedules/$id'))));

/// Open trips that cover a tour date (`YYYY-MM-DD`).
final tripOptionsProvider = FutureProvider.autoDispose.family<List<({String id, String title})>, String>(
    (ref, date) async {
  final page = await _api(ref).getPage('/trips', query: {'per_page': AppConfig.pageSize});
  return [
    for (final t in page.items)
      if (const {'planning', 'upcoming', 'ongoing'}.contains(t['status']) &&
          _s(t['start_date']).compareTo(date) <= 0 &&
          _s(t['end_date']).compareTo(date) >= 0)
        (id: _s(t['id']), title: _s(t['title'])),
  ];
});

final refundPolicyProvider = FutureProvider.autoDispose.family<List<({int hours, num percent})>, String>(
    (ref, id) async {
  final summary = _m(await _api(ref).get('/bookings/$id/order-summary'));
  return [
    for (final t in _l(_m(summary['refund_policy'])['tiers']))
      (hours: _i(t['min_hours_before']), percent: t['percent'] is num ? t['percent'] as num : 0),
  ];
});

final proofsProvider = FutureProvider.autoDispose.family<List<PaymentProof>, String>(
    (ref, id) async => _l(await _api(ref).get('/bookings/$id/payments')).map(PaymentProof.fromJson).toList());

Future<List<Refund>> _refundsOf(ApiClient api, String id) async =>
    _l(await api.get('/bookings/$id/refunds')).map(Refund.fromJson).toList();

final refundsProvider =
    FutureProvider.autoDispose.family<List<Refund>, String>((ref, id) => _refundsOf(_api(ref), id));

/// The backend has no list of all my refunds.
// shortcut: one request per cancelled/refunded booking; ask for `GET /me/refunds` when this gets slow.
// A direct admin refund on a still-active booking shows on that booking only.
final allRefundsProvider =
    FutureProvider.autoDispose<({List<({Booking booking, Refund refund})> items, bool partial})>((ref) async {
  final api = _api(ref);
  final pages = await Future.wait([
    for (final status in const ['cancelled', 'refunded'])
      api.getPage('/bookings', query: {'status': status, 'per_page': refundScanLimit}),
  ]);
  final bookings = [for (final p in pages) ...p.items.map(Booking.fromJson)];
  final refunds = await Future.wait([for (final b in bookings) _refundsOf(api, b.id)]);
  final items = [
    for (var i = 0; i < bookings.length; i++)
      for (final r in refunds[i]) (booking: bookings[i], refund: r),
  ];
  // The ones the traveller has to act on come first.
  return (
    items: [...items.where((e) => e.refund.needsAccount), ...items.where((e) => !e.refund.needsAccount)],
    partial: pages.any((p) => p.hasMore),
  );
});

final proofPickerProvider =
    Provider<Future<PickedFile?> Function()>((_) => () => pickFile(UploadPurpose.paymentProof));

/// `ApiClient` has no `put`, which the refund account endpoint needs: this Dio
/// carries the same auth until core offers one.
final putDioProvider = Provider<Dio>((ref) {
  Dio build() => Dio(BaseOptions(
        baseUrl: appConfig.apiRoot.toString(),
        connectTimeout: AppConfig.requestTimeout,
        receiveTimeout: AppConfig.requestTimeout,
      ));
  return build()..interceptors.add(AuthInterceptor(ref.watch(tokenManagerProvider), build()));
});
