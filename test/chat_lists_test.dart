import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/realtime.dart';
import 'package:trevora/features/auth/auth.dart';
import 'package:trevora/features/chat/models.dart';
import 'package:trevora/features/chat/notifications_screen.dart';
import 'package:trevora/features/chat/rooms_screen.dart';

import 'chat_room_test.dart' show ChatBackend, FakeRealtime, FakeSession, message, room;
import 'support.dart';

Map<String, dynamic> notification(String id, {String type = 'chat_message', Map<String, String>? data, String? readAt}) => {
      'id': id,
      'type': type,
      'title': 'Judul $id',
      'body': 'Isi notifikasi yang panjang sekali supaya turun ke baris berikutnya $id',
      'data': data,
      'read_at': readAt,
      'created_at': '2026-12-01T00:00:00Z',
    };

Future<void> pump(WidgetTester tester, Widget screen, ResponseBody Function(RequestOptions) handler,
        {FakeRealtime? realtime}) =>
    pumpScreen(tester, screen, handler: handler, overrides: [
      sessionProvider.overrideWith(FakeSession.new),
      realtimeProvider.overrideWithValue(realtime ?? FakeRealtime()),
    ]);

void main() {
  test('notification taps lead to pages of the role', () {
    String? go(String type, Map<String, String>? data, {UserRole role = UserRole.traveller, String title = ''}) =>
        notificationTarget(role, AppNotification.fromJson({'type': type, 'data': data, 'title': title}));
    const guide = UserRole.tourGuide;

    expect(go('chat_message', {'chat_room_id': 'r'}), '/t/chats/r');
    expect(go('chat_message', {'chat_room_id': 'r'}, role: guide), '/g/chats/r');
    expect(go('booking_confirmation', {'booking_id': 'b', 'tour_schedule_id': 's'}), '/t/bookings/b');
    expect(go('booking_confirmation', {'booking_id': 'b', 'tour_schedule_id': 's'}, role: guide), '/g/bookings/b');
    expect(go('refund_update', {'booking_id': 'b'}), '/t/refunds');
    expect(go('document_reminder', {'document_id': 'd'}), '/t/documents/d');
    expect(go('document_reminder', {'trip_id': 't'}), '/t/checklist/t');
    expect(go('visa_reminder', {'trip_id': 't'}), '/t/visa');
    expect(go('schedule_change', {'tour_schedule_id': 's'}), '/t/bookings');
    expect(go('schedule_reminder', {'tour_schedule_id': 's'}, role: guide), '/g/schedules/s');
    expect(go('account', null, role: guide), '/g/guide-profile');
    expect(go('account', null, role: guide, title: 'Pembayaran pendapatan dikirim'), '/g/earnings');
    expect(go('announcement', {'broadcast_id': 'x'}), isNull);
    expect(go('baru', null), isNull);
  });

  testWidgets('room list shows unread, previews and null fields', (tester) async {
    final backend = ChatBackend()
      ..rooms = [
        room(unread: 3, last: message(1, type: 'image')),
        {'id': 'r2', 'type': 'traveller_admin', 'counterpart': null, 'last_message': null},
      ];
    await pump(tester, const ChatRoomsScreen(), backend.call);

    expect(tester.takeException(), isNull);
    expect(find.text('Alex Tanaka'), findsOneWidget);
    expect(find.text('Trevora Support'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Gambar'), findsOneWidget);

    await tester.tap(find.text('Alex Tanaka'));
    await tester.pumpAndSettle();
    expect(find.text('/t/chats/r1'), findsOneWidget);
  });

  testWidgets('empty room list offers support chat', (tester) async {
    await pump(tester, const ChatRoomsScreen(), (ChatBackend()..rooms = []).call);
    expect(find.textContaining('Belum ada chat'), findsOneWidget);
    await tester.tap(find.text('Chat bantuan'));
    await tester.pumpAndSettle();
    expect(find.text('/t/chats/support'), findsOneWidget);
  });

  testWidgets('room list error retries, and a new message refreshes it', (tester) async {
    var down = true;
    final backend = ChatBackend()..rooms = [];
    final realtime = FakeRealtime();
    await pump(tester, const ChatRoomsScreen(), (o) => down ? apiFail('NETWORK') : backend.call(o), realtime: realtime);

    down = false;
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belum ada chat'), findsOneWidget);

    backend.rooms = [room(unread: 1)];
    realtime.emit('message:new', message(1));
    await tester.pumpAndSettle();
    expect(find.text('Alex Tanaka'), findsOneWidget);
  });

  group('notifications', () {
    late List<Map<String, dynamic>> items;
    late List<String> posts;

    ResponseBody handler(RequestOptions o) {
      if (o.method == 'POST') {
        posts.add(o.path);
        return ok({'read': true});
      }
      if (o.path == '/notifications/unread-count') {
        return ok({'unread': items.where((n) => n['read_at'] == null).length});
      }
      return ok(items);
    }

    setUp(() {
      posts = [];
      items = [
        notification('n1', data: {'chat_room_id': 'r9'}),
        notification('n2', type: 'announcement', readAt: '2026-12-01T00:00:00Z'),
      ];
    });

    testWidgets('tap marks read and opens the page', (tester) async {
      await pump(tester, const NotificationsScreen(), handler);
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp('Belum dibaca')), findsOneWidget);

      await tester.tap(find.text('Judul n1'));
      await tester.pumpAndSettle();

      expect(posts, ['/notifications/n1/read']);
      expect(find.text('/t/chats/r9'), findsOneWidget);
    });

    testWidgets('mark all read', (tester) async {
      await pump(tester, const NotificationsScreen(), handler);
      await tester.tap(find.text('Tandai semua dibaca'));
      await tester.pumpAndSettle();
      expect(posts, ['/notifications/read-all']);
    });

    testWidgets('a live notification appears', (tester) async {
      final realtime = FakeRealtime();
      await pump(tester, const NotificationsScreen(), handler, realtime: realtime);
      items = [notification('n3'), ...items];
      realtime.emit('notification:new', items.first);
      await tester.pumpAndSettle();
      expect(find.text('Judul n3'), findsOneWidget);
    });

    testWidgets('fits a wide screen', (tester) async {
      await pumpScreen(tester, const NotificationsScreen(), handler: handler, size: const Size(1200, 900), overrides: [
        sessionProvider.overrideWith(FakeSession.new),
        realtimeProvider.overrideWithValue(FakeRealtime()),
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty state', (tester) async {
      items = [];
      await pump(tester, const NotificationsScreen(), handler);
      expect(find.text('Belum ada notifikasi.'), findsOneWidget);
    });
  });
}
