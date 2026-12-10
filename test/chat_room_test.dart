import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/realtime.dart';
import 'package:trevora/core/upload.dart';
import 'package:trevora/features/auth/auth.dart';
import 'package:trevora/features/chat/config.dart';
import 'package:trevora/features/chat/data.dart';
import 'package:trevora/features/chat/room_screen.dart';

import 'session_test.dart' show user;
import 'support.dart';

// Fakes below are also used by chat_lists_test.dart.
class FakeRealtime extends RealtimeService {
  FakeRealtime({this.online = true})
      : super(
          getTicket: () async => '',
          connect: (_) async => throw UnimplementedError(),
          uriFor: (_) => Uri(),
          onRevoked: () {},
        );

  final _controller = StreamController<RealtimeEvent>.broadcast(sync: true);
  final sent = <(String, Map<String, Object?>)>[];
  bool online;

  @override
  Stream<RealtimeEvent> get events => _controller.stream;

  @override
  bool send(String event, Map<String, Object?> payload) {
    if (!online) return false;
    if (event != 'ping') sent.add((event, payload));
    return true;
  }

  void emit(String event, [Map<String, dynamic> payload = const {}]) =>
      _controller.add((event: event, payload: payload));

  List<Map<String, Object?>> frames(String event) => [
        for (final (name, payload) in sent)
          if (name == event) payload,
      ];
}

class FakeSession extends SessionController {
  FakeSession([this.role = UserRole.traveller]);
  final UserRole role;

  @override
  SessionState build() => SignedIn(user(role));
}

class FakeUploader implements Uploader {
  @override
  Future<String> upload(UploadPurpose purpose, PickedFile file) async => 'private/chat/1/foto.jpg';
}

const roomId = 'r1';

/// The signed-in test user has id `1`.
Map<String, dynamic> message(
  int n, {
  String sender = '2',
  String type = 'text',
  String? content,
  Map<String, dynamic>? metadata,
  String? fileUrl,
  String? readAt,
}) =>
    {
      'id': 'm${'$n'.padLeft(3, '0')}',
      'chat_room_id': roomId,
      'sender_id': sender,
      'type': type,
      'content': type == 'text' ? content ?? 'pesan $n' : null,
      'file_url': ?fileUrl,
      'metadata': metadata,
      'read_at': readAt,
      'created_at': DateTime.utc(2026, 12, 1).add(Duration(minutes: n)).toIso8601String(),
    };

Map<String, dynamic> room({String id = roomId, String type = 'traveller_guide', int unread = 0, Object? last}) => {
      'id': id,
      'type': type,
      'booking_id': type == 'traveller_guide' ? 'b1' : null,
      'subject': null,
      'counterpart': {'id': '2', 'name': 'Alex Tanaka', 'role': 'tour_guide', 'profile_photo_url': ''},
      'last_message_at': null,
      'last_message': last,
      'unread_count': unread,
      'created_at': '2026-12-01T00:00:00Z',
    };

/// An in-memory chat backend. [history] is oldest first.
class ChatBackend {
  ChatBackend([List<Map<String, dynamic>>? history]) : history = history ?? [];

  final List<Map<String, dynamic>> history;
  List<Map<String, dynamic>> rooms = [room()];
  final posts = <(String, Object?)>[];

  /// Set to make sending fail; the message is still stored when [storeFailedSends].
  String? sendFailure;
  bool storeFailedSends = false;
  var _next = 500;

  List<Object?> get sends => [
        for (final (path, body) in posts)
          if (path.endsWith('/messages')) body,
      ];

  ResponseBody call(RequestOptions o) {
    final path = o.path;
    if (o.method == 'POST') posts.add((path, o.data));
    if (path == '/chat-rooms' && o.method == 'GET') return ok(rooms);
    if (path == '/chat-rooms') return ok(room(type: o.data['kind'] == 'support' ? 'traveller_admin' : 'traveller_guide'));
    if (path.endsWith('/messages/read')) return ok({'read': true});
    if (path.endsWith('/messages') && o.method == 'POST') {
      final body = o.data as Map;
      final stored = message(
        _next++,
        sender: '1',
        type: body['type'] as String,
        content: body['content'] as String?,
        metadata: (body['metadata'] as Map?)?.cast<String, dynamic>(),
        fileUrl: const {'image', 'document'}.contains(body['type'])
            ? 'http://s3.test/bucket/${body['content']}?sig=1'
            : null,
      );
      if (sendFailure == null || storeFailedSends) history.add(stored);
      return sendFailure == null ? ok(stored) : apiFail(sendFailure!, 500);
    }
    if (path.endsWith('/messages')) {
      final before = o.queryParameters['before'];
      final limit = o.queryParameters['limit'] as int;
      final end = before == null ? history.length : history.indexWhere((m) => m['id'] == before);
      return ok(history.sublist(0, end).reversed.take(limit).toList());
    }
    if (path == '/notifications/unread-count') return ok({'unread': 0});
    if (path == '/bookings/b1') {
      return ok({
        'id': 'b1',
        'status': 'awaiting_verification',
        'schedule': {'title': 'Tokyo City Tour', 'date': '2026-12-29'},
      });
    }
    return apiFail('NOT_FOUND', 404);
  }
}

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  await tester.tap(find.byTooltip('Kirim'));
  await tester.pumpAndSettle();
}

Future<void> pumpRoom(
  WidgetTester tester,
  ChatBackend backend,
  FakeRealtime realtime, {
  Widget screen = const ChatRoomScreen(roomId: roomId),
}) =>
    pumpScreen(tester, screen, handler: backend.call, overrides: [
      sessionProvider.overrideWith(FakeSession.new),
      realtimeProvider.overrideWithValue(realtime),
      uploaderProvider.overrideWithValue(FakeUploader()),
      chatPickFileProvider.overrideWithValue(
          () async => PickedFile(name: 'foto.jpg', contentType: 'image/jpeg', bytes: Uint8List(4))),
      chatLocationProvider.overrideWithValue(() async => (lat: -6.2, lng: 106.8)),
    ]);

void main() {
  testWidgets('renders every message type with null fields and long text at 400px', (tester) async {
    final long = 'Perjalanan wisata ke Jepang bersama pemandu terbaik ' * 20;
    final backend = ChatBackend([
      message(1, content: long),
      message(2, type: 'image', fileUrl: 'http://s3.test/a.jpg'),
      message(3, type: 'document'),
      message(4, type: 'location', metadata: {'lat': -6, 'lng': 106.8, 'label': long.substring(0, 140)}),
      message(5, type: 'location'),
      message(6, type: 'booking_reference', metadata: {'booking_id': 'b1'}),
      message(7, type: 'booking_reference'),
      message(8, type: 'stiker_baru'),
      message(9, sender: '1', content: 'WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW'),
    ]);
    tester.view.physicalSize = const Size(400, 4000);
    await pumpScreen(tester, const ChatRoomScreen(roomId: roomId), handler: backend.call, size: const Size(400, 4000), overrides: [
      sessionProvider.overrideWith(FakeSession.new),
      realtimeProvider.overrideWithValue(FakeRealtime()),
    ]);

    expect(tester.takeException(), isNull);
    expect(find.text('Alex Tanaka'), findsOneWidget);
    expect(find.text('Dokumen'), findsOneWidget);
    expect(find.text('Buka peta'), findsOneWidget);
    expect(find.text('Tokyo City Tour'), findsOneWidget);
    expect(find.textContaining('Menunggu verifikasi'), findsOneWidget);
  });

  testWidgets('marks incoming messages read once', (tester) async {
    final realtime = FakeRealtime();
    await pumpRoom(tester, ChatBackend([message(1)]), realtime);
    expect(realtime.frames('message:read'), [
      {'chat_room_id': roomId}
    ]);
  });

  testWidgets('load failure offers retry', (tester) async {
    var down = true;
    final backend = ChatBackend([message(1)]);
    await pumpScreen(tester, const ChatRoomScreen(roomId: roomId),
        handler: (o) => down && o.path.endsWith('/messages') ? apiFail('NETWORK') : backend.call(o),
        overrides: [
          sessionProvider.overrideWith(FakeSession.new),
          realtimeProvider.overrideWithValue(FakeRealtime()),
        ]);
    expect(find.text('Coba lagi'), findsOneWidget);

    down = false;
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('pesan 1'), findsOneWidget);
  });

  testWidgets('without a socket it sends over REST, once', (tester) async {
    final backend = ChatBackend([message(1)]);
    await pumpRoom(tester, backend, FakeRealtime(online: false));

    await type(tester, '  Halo  ');

    expect(backend.sends, [
      {'type': 'text', 'content': 'Halo', 'metadata': <String, Object?>{}}
    ]);
    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('Mengirim…'), findsNothing);
    expect(find.text('Gagal terkirim'), findsNothing);
  });

  testWidgets('over the socket, ack and echo make one bubble', (tester) async {
    final backend = ChatBackend();
    final realtime = FakeRealtime();
    await pumpRoom(tester, backend, realtime);

    await type(tester, 'Halo');
    final frame = realtime.frames('message:send').single;
    expect(frame['chat_room_id'], roomId);
    expect(find.text('Mengirim…'), findsOneWidget);

    final stored = message(2, sender: '1', content: 'Halo');
    realtime
      ..emit('message:new', stored)
      ..emit('message:ack', {'client_message_id': frame['client_message_id'], 'message': stored});
    await tester.pumpAndSettle();

    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('Mengirim…'), findsNothing);
    expect(backend.sends, isEmpty);
  });

  testWidgets('two identical messages stay two', (tester) async {
    final realtime = FakeRealtime();
    await pumpRoom(tester, ChatBackend(), realtime);
    await type(tester, 'ok');
    await type(tester, 'ok');
    final ids = [for (final f in realtime.frames('message:send')) f['client_message_id']];

    final first = message(1, sender: '1', content: 'ok');
    final second = message(2, sender: '1', content: 'ok');
    realtime
      ..emit('message:ack', {'client_message_id': ids[0], 'message': first})
      ..emit('message:new', first);
    await tester.pumpAndSettle();
    expect(find.text('Mengirim…'), findsOneWidget);
    realtime
      ..emit('message:new', second)
      ..emit('message:ack', {'client_message_id': ids[1], 'message': second});
    await tester.pumpAndSettle();

    expect(find.text('ok'), findsNWidgets(2));
    expect(find.text('Mengirim…'), findsNothing);
  });

  testWidgets('socket drop: resync finds the stored message and loses none', (tester) async {
    final backend = ChatBackend([message(1)]);
    final realtime = FakeRealtime();
    await pumpRoom(tester, backend, realtime);
    await type(tester, 'Halo');

    // The ack never arrives; the server stored it and the guide answered.
    backend.history.addAll([message(2, sender: '1', content: 'Halo'), message(3, content: 'Siap')]);
    realtime.emit('connected', {'user_id': '1'});
    await tester.pumpAndSettle();
    await tester.pump(ChatConfig.ackTimeout);
    await tester.pumpAndSettle();

    expect(find.text('pesan 1'), findsOneWidget);
    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('Siap'), findsOneWidget);
    expect(find.text('Gagal terkirim'), findsNothing);
    expect(find.text('Mengirim…'), findsNothing);
    expect(backend.sends, isEmpty);
  });

  testWidgets('no ack: fails, and retry goes over REST because the socket may be dead', (tester) async {
    final backend = ChatBackend();
    final realtime = FakeRealtime();
    await pumpRoom(tester, backend, realtime);
    await type(tester, 'Halo');

    await tester.pump(ChatConfig.ackTimeout);
    await tester.pumpAndSettle();
    expect(find.text('Gagal terkirim'), findsOneWidget);

    await tester.tap(find.text('Kirim ulang'));
    await tester.pumpAndSettle();
    expect(realtime.frames('message:send').length, 1);
    expect(backend.sends.length, 1);
    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('Gagal terkirim'), findsNothing);
  });

  testWidgets('leaving the room before the ack does not lose the message', (tester) async {
    final inRoom = ValueNotifier(true);
    await pumpRoom(tester, ChatBackend(), FakeRealtime(),
        screen: ValueListenableBuilder(
            valueListenable: inRoom,
            builder: (_, open, _) => open ? const ChatRoomScreen(roomId: roomId) : const SizedBox()));
    await type(tester, 'Halo');

    inRoom.value = false;
    await tester.pumpAndSettle();
    await tester.pump(ChatConfig.ackTimeout);
    await tester.pumpAndSettle();
    inRoom.value = true;
    await tester.pumpAndSettle();

    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('Gagal terkirim'), findsOneWidget);
  });

  testWidgets('retry after a lost response does not send twice', (tester) async {
    final backend = ChatBackend()
      ..sendFailure = 'NETWORK'
      ..storeFailedSends = true;
    await pumpRoom(tester, backend, FakeRealtime(online: false));
    await type(tester, 'Halo');
    expect(find.text('Gagal terkirim'), findsOneWidget);

    await tester.tap(find.text('Kirim ulang'));
    await tester.pumpAndSettle();

    expect(backend.sends.length, 1);
    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('Gagal terkirim'), findsNothing);
  });

  testWidgets('a socket error for my message marks it failed', (tester) async {
    final realtime = FakeRealtime();
    await pumpRoom(tester, ChatBackend(), realtime);
    await type(tester, 'Halo');

    realtime.emit('error', {
      'code': 'VALIDATION_ERROR',
      'message': 'Isian tidak valid.',
      'ref': realtime.frames('message:send').single['client_message_id'],
    });
    await tester.pumpAndSettle();

    expect(find.text('Gagal terkirim'), findsOneWidget);
    expect(find.text('Isian tidak valid.'), findsOneWidget);
  });

  testWidgets('older messages load by cursor, without duplicates', (tester) async {
    final backend = ChatBackend([for (var n = 1; n <= ChatConfig.historyPageSize + 5; n++) message(n)]);
    await pumpScreen(tester, const ChatRoomScreen(roomId: roomId), handler: backend.call, size: const Size(400, 6000), overrides: [
      sessionProvider.overrideWith(FakeSession.new),
      realtimeProvider.overrideWithValue(FakeRealtime()),
    ]);
    expect(find.text('pesan 1'), findsNothing);

    await tester.tap(find.text('Muat pesan lama'));
    await tester.pumpAndSettle();

    expect(find.text('pesan 1'), findsOneWidget);
    expect(find.text('pesan ${ChatConfig.historyPageSize}'), findsOneWidget);
    expect(find.text('Muat pesan lama'), findsNothing);
  });

  testWidgets('missing more than a page while away leaves no hole', (tester) async {
    final backend = ChatBackend([message(1)]);
    final realtime = FakeRealtime();
    await pumpScreen(tester, const ChatRoomScreen(roomId: roomId), handler: backend.call, size: const Size(400, 9000), overrides: [
      sessionProvider.overrideWith(FakeSession.new),
      realtimeProvider.overrideWithValue(realtime),
    ]);

    backend.history.addAll([for (var n = 2; n <= ChatConfig.historyPageSize + 10; n++) message(n)]);
    realtime.emit('connected', {'user_id': '1'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('Muat pesan lama'));
    await tester.pumpAndSettle();

    for (var n = 1; n <= ChatConfig.historyPageSize + 10; n++) {
      expect(find.text('pesan $n'), findsOneWidget, reason: 'pesan $n');
    }
  });

  testWidgets('typing is sent throttled and shown for the other side only', (tester) async {
    final realtime = FakeRealtime();
    await pumpRoom(tester, ChatBackend(), realtime);
    await tester.enterText(find.byType(TextField), 'H');
    await tester.enterText(find.byType(TextField), 'Ha');
    expect(realtime.frames('typing').length, 1);

    realtime
      ..emit('typing', {'chat_room_id': 'other', 'user_id': '2'})
      ..emit('typing', {'chat_room_id': roomId, 'user_id': '1'});
    await tester.pump();
    expect(find.text('Sedang mengetik…'), findsNothing);

    realtime.emit('typing', {'chat_room_id': roomId, 'user_id': '2'});
    await tester.pump();
    expect(find.text('Sedang mengetik…'), findsOneWidget);
    await tester.pump(ChatConfig.typingTimeout);
    expect(find.text('Sedang mengetik…'), findsNothing);
  });

  testWidgets('read receipt marks my message', (tester) async {
    final realtime = FakeRealtime();
    await pumpRoom(tester, ChatBackend([message(1, sender: '1')]), realtime);
    expect(find.textContaining('Dibaca'), findsNothing);

    realtime.emit('message:read', {'chat_room_id': roomId, 'reader_id': '2', 'read_at': '2026-12-02T00:00:00Z'});
    await tester.pump();

    expect(find.textContaining('Dibaca'), findsOneWidget);
  });

  testWidgets('sends a picked image by its file key', (tester) async {
    final backend = ChatBackend();
    await pumpRoom(tester, backend, FakeRealtime(online: false));

    await tester.tap(find.byTooltip('Lampirkan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gambar atau dokumen'));
    await tester.pumpAndSettle();

    expect((backend.sends.single as Map)['type'], 'image');
    expect((backend.sends.single as Map)['content'], 'private/chat/1/foto.jpg');
  });

  testWidgets('location is sent only after confirming', (tester) async {
    final backend = ChatBackend();
    await pumpRoom(tester, backend, FakeRealtime(online: false));

    Future<void> choose() async {
      await tester.tap(find.byTooltip('Lampirkan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lokasi saya'));
      await tester.pumpAndSettle();
    }

    await choose();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(backend.sends, isEmpty);

    await choose();
    await tester.tap(find.text('Kirim lokasi'));
    await tester.pumpAndSettle();
    expect((backend.sends.single as Map)['metadata'], {'lat': -6.2, 'lng': 106.8});
  });

  testWidgets('support chat is opened with get-or-create', (tester) async {
    final backend = ChatBackend([message(1)]);
    await pumpRoom(tester, backend, FakeRealtime(), screen: const OpenChatScreen());

    expect(backend.posts.first.$2, {'kind': 'support'});
    expect(find.text('Trevora Support'), findsWidgets);
    expect(find.text('pesan 1'), findsOneWidget);
  });

  testWidgets('booking chat sends the booking id', (tester) async {
    final backend = ChatBackend();
    await pumpRoom(tester, backend, FakeRealtime(), screen: const OpenChatScreen(bookingId: 'b1'));
    expect(backend.posts.first.$2, {'kind': 'guide', 'booking_id': 'b1'});
  });

  testWidgets('room fits a wide screen', (tester) async {
    await pumpScreen(tester, const ChatRoomScreen(roomId: roomId),
        handler: ChatBackend([message(1, content: 'panjang ' * 100)]).call,
        size: const Size(1200, 900),
        overrides: [
          sessionProvider.overrideWith(FakeSession.new),
          realtimeProvider.overrideWithValue(FakeRealtime()),
        ]);
    expect(tester.takeException(), isNull);
  });
}
