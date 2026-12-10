import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api.dart';
import '../../core/realtime.dart';
import '../../core/upload.dart';
import '../auth/auth.dart';
import 'config.dart';
import 'models.dart';

/// Subscribes straight to the socket service: Riverpod pauses the listeners of
/// covered screens, which would drop events.
void onRealtime(Ref ref, void Function(RealtimeEvent event) handle) {
  final subscription = ref.watch(realtimeProvider).events.listen(handle);
  ref.onDispose(subscription.cancel);
}

/// Runs [refresh] now and then while there is no live socket.
void pollWhileOffline(Ref ref, void Function() refresh) {
  final realtime = ref.watch(realtimeProvider);
  final timer = Timer.periodic(ChatConfig.offlinePoll, (_) {
    if (!realtime.send('ping', {})) refresh();
  });
  ref.onDispose(timer.cancel);
}

void _refetchOn(Ref ref, Set<String> events) {
  ref.watch(myIdProvider);
  onRealtime(ref, (e) {
    if (events.contains(e.event)) ref.invalidateSelf();
  });
  pollWhileOffline(ref, ref.invalidateSelf);
}

final myIdProvider = Provider.autoDispose<String>(
  (ref) => ref.watch(sessionProvider.select((s) => s is SignedIn ? s.user.id : '')),
);

typedef Listing<T> = ({List<T> items, bool hasMore});

class PageCount extends Notifier<int> {
  @override
  int build() => 1;

  void next() => state++;
}

/// The first [pages] pages of [path]. A full last page means there may be more.
Future<Listing<T>> _pages<T>(
  Ref ref,
  String path,
  int pages,
  int size,
  T Function(Map<String, dynamic>) parse,
  String Function(T) idOf,
) async {
  final api = ref.watch(apiClientProvider);
  final byId = <String, T>{};
  var hasMore = true;
  for (var page = 1; page <= pages && hasMore; page++) {
    final data = await api.get(path, query: {'page': page, 'per_page': size}) as List? ?? const [];
    for (final json in data) {
      final item = parse(json as Map<String, dynamic>);
      byId[idOf(item)] = item;
    }
    hasMore = data.length == size;
  }
  return (items: byId.values.toList(), hasMore: hasMore);
}

final roomPagesProvider = NotifierProvider.autoDispose<PageCount, int>(PageCount.new);

final roomsProvider = FutureProvider.autoDispose<Listing<ChatRoom>>((ref) {
  _refetchOn(ref, const {'connected', 'message:new'});
  return _pages(ref, '/chat-rooms', ref.watch(roomPagesProvider), ChatConfig.roomPageSize, ChatRoom.fromJson,
      (r) => r.id);
});

final notificationPagesProvider = NotifierProvider.autoDispose<PageCount, int>(PageCount.new);

final notificationsProvider = FutureProvider.autoDispose<Listing<AppNotification>>((ref) {
  _refetchOn(ref, const {'connected', 'notification:new'});
  return _pages(ref, '/notifications', ref.watch(notificationPagesProvider), ChatConfig.notificationPageSize,
      AppNotification.fromJson, (n) => n.id);
});

final unreadNotificationsProvider = FutureProvider.autoDispose<int>((ref) async {
  _refetchOn(ref, const {'connected', 'notification:new'});
  final data = await ref.watch(apiClientProvider).get('/notifications/unread-count');
  return ((data as Map?)?['unread'] as num?)?.toInt() ?? 0;
});

/// Get-or-create: the support room, or the room with the other side of a booking.
final openRoomProvider = FutureProvider.autoDispose.family<ChatRoom, String?>((ref, bookingId) async {
  ref.watch(myIdProvider);
  final data = await ref.watch(apiClientProvider).post('/chat-rooms',
      body: bookingId == null ? {'kind': 'support'} : {'kind': 'guide', 'booking_id': bookingId});
  return ChatRoom.fromJson(data as Map<String, dynamic>);
});

/// The little of a booking that a chat card shows.
class BookingBrief {
  const BookingBrief({required this.id, required this.title, required this.date, required this.status});

  factory BookingBrief.fromJson(Map<String, dynamic> j) {
    final schedule = j['schedule'] is Map ? j['schedule'] as Map : const {};
    return BookingBrief(
      id: '${j['id'] ?? ''}',
      title: '${schedule['title'] ?? 'Tour'}',
      date: DateTime.tryParse('${schedule['date'] ?? ''}'),
      status: '${j['status'] ?? ''}',
    );
  }

  final String id;
  final String title;
  final DateTime? date;
  final String status;

  /// The server's booking status in Indonesian; unknown ones are shown as sent.
  String get statusLabel => const {
        'pending': 'Menunggu pembayaran',
        'awaiting_verification': 'Menunggu verifikasi',
        'paid': 'Dibayar',
        'confirmed': 'Terkonfirmasi',
        'completed': 'Selesai',
        'cancelled': 'Dibatalkan',
        'refunded': 'Dana dikembalikan',
        'failed': 'Gagal',
      }[status] ??
      status;
}

final bookingBriefProvider = FutureProvider.autoDispose.family<BookingBrief, String>((ref, id) async {
  ref.watch(myIdProvider);
  final data = await ref.watch(apiClientProvider).get('/bookings/${Uri.encodeComponent(id)}');
  return BookingBrief.fromJson(data as Map<String, dynamic>);
});

// shortcut: only the newest bookings are offered; add paging when someone has more.
final myBookingsProvider = FutureProvider.autoDispose<List<BookingBrief>>((ref) async {
  ref.watch(myIdProvider);
  final page = await ref.watch(apiClientProvider).getPage('/bookings', query: {'per_page': ChatConfig.bookingPickerSize});
  return page.items.map(BookingBrief.fromJson).toList();
});

/// Replaced in tests, which have no file dialog or location service.
final chatPickFileProvider =
    Provider<Future<PickedFile?> Function()>((_) => () => pickFile(UploadPurpose.chatAttachment));

final chatLocationProvider = Provider<Future<({double lat, double lng})> Function()>((_) => _currentPosition);

/// One position, asked only when the user chooses to send it.
Future<({double lat, double lng})> _currentPosition() async {
  try {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw const ApiException('LOCATION_DENIED', serverMessage: 'Izin lokasi ditolak. Aktifkan dulu di pengaturan.');
    }
    final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: ChatConfig.locationTimeout));
    return (lat: position.latitude, lng: position.longitude);
  } on ApiException {
    rethrow;
  } on Exception {
    throw const ApiException('LOCATION_UNAVAILABLE', serverMessage: 'Lokasimu belum bisa diambil.');
  }
}
