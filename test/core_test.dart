import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/api.dart';
import 'package:trevora/core/format.dart';
import 'package:trevora/core/realtime.dart';
import 'package:trevora/core/upload.dart';
import 'package:trevora/core/widgets.dart';

import 'support.dart';

class FakeSocket implements Socket {
  final incoming = StreamController<String>();
  final sent = <String>[];
  bool closed = false;
  @override
  int? closeCode;
  @override
  Stream<String> get messages => incoming.stream;
  @override
  void add(String data) => sent.add(data);
  @override
  Future<void> close() async {
    closed = true;
    if (!incoming.isClosed) unawaited(incoming.close());
  }

  void drop(int code) {
    closeCode = code;
    unawaited(incoming.close());
  }
}

void main() {
  test('money is formatted from the string, never through a double', () {
    expect(formatMoney('1500000.00', 'IDR'), 'IDR 1.500.000');
    expect(formatMoney('25.5', 'USD'), 'USD 25,50');
    expect(formatMoney('-1234.05', 'USD'), '-USD 1.234,05');
    expect(formatMoney('90071992547409931.07', 'IDR'), 'IDR 90.071.992.547.409.931,07');
    expect(formatMoney('', 'IDR'), 'IDR 0');
  });

  test('dates read in Indonesian', () {
    expect(formatDate(DateTime(2026, 12, 3)), '3 Des 2026');
    expect(formatDateTime(DateTime(2026, 8, 9, 7, 5)), '9 Agu 2026, 07.05');
    expect(apiDate(DateTime(2026, 3, 4, 23)), '2026-03-04');
  });

  test('idempotency keys are 32 hex characters and differ', () {
    final a = newIdempotencyKey();
    expect(a, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(newIdempotencyKey(), isNot(a));
  });

  test('getPage keeps the paging meta', () async {
    final api = fakeApi((o) {
      expect(o.queryParameters, {'page': 2});
      return ok([
        {'id': 'x'},
      ], meta: {'page': 2, 'per_page': 20, 'total': 21});
    });
    final page = await api.getPage('/things', query: {'page': 2});
    expect(page.items.single['id'], 'x');
    expect((page.total, page.hasMore), (21, false));
  });

  test('put and a per-request receive timeout reach dio', () async {
    final seen = <(String, Duration?)>[];
    final api = fakeApi((o) {
      seen.add((o.method, o.receiveTimeout));
      return ok(null);
    });
    await api.put('/x', body: {'a': 1});
    await api.post('/ai', receiveTimeout: const Duration(seconds: 130));
    expect(seen.map((e) => e.$1), ['PUT', 'POST']);
    expect(seen.last.$2, const Duration(seconds: 130));
  });

  test('maps errors have their own words', () {
    expect(messageFor(const ApiException('MAPS_UNAVAILABLE')), contains('peta'));
    expect(messageFor(const ApiException('ROUTE_NOT_FOUND')), contains('Rute'));
  });

  group('upload', () {
    PickedFile file(String type, int size) =>
        PickedFile(name: 'a', contentType: type, bytes: Uint8List(size));

    test('presigns, puts the bytes to storage and returns the key', () async {
      RequestOptions? put;
      final api = fakeApi((o) {
        expect(o.data, {'purpose': 'payment_proof', 'content_type': 'image/png', 'size_bytes': 3});
        return ok({'file_key': 'private/k.png', 'upload_url': 'https://s3.test/k', 'method': 'PUT'});
      });
      final storage = Dio()
        ..httpClientAdapter = FakeAdapter((o) {
          put = o;
          return ResponseBody.fromString('', 200);
        });
      final key = await Uploader(api, storage).upload(UploadPurpose.paymentProof, file('image/png', 3));
      expect(key, 'private/k.png');
      expect(put!.uri.toString(), 'https://s3.test/k');
      expect(put!.headers.containsKey('Authorization'), isFalse);
    });

    test('rejects an oversized or unsupported file before any request', () async {
      final uploader = Uploader(fakeApi((_) => throw StateError('no request')), Dio());
      await expectLater(uploader.upload(UploadPurpose.profilePhoto, file('image/png', 5 * 1024 * 1024 + 1)),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FILE_TOO_LARGE')));
      await expectLater(uploader.upload(UploadPurpose.profilePhoto, file('application/pdf', 1)),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'UNSUPPORTED_FILE_TYPE')));
    });

    test('a storage failure is an upload error', () async {
      final api = fakeApi((_) => ok({'file_key': 'k', 'upload_url': 'https://s3.test/k'}));
      final storage = Dio()..httpClientAdapter = FakeAdapter((_) => ResponseBody.fromString('', 403));
      await expectLater(Uploader(api, storage).upload(UploadPurpose.document, file('image/png', 1)),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'UPLOAD_FAILED')));
    });
  });

  group('realtime', () {
    late List<FakeSocket> sockets;
    late List<String> uris;
    var revoked = 0;
    var tickets = 0;

    RealtimeService service() {
      sockets = [];
      uris = [];
      revoked = 0;
      tickets = 0;
      return RealtimeService(
        getTicket: () async => 't${++tickets}',
        connect: (uri) async {
          uris.add('$uri');
          final s = FakeSocket();
          sockets.add(s);
          return s;
        },
        uriFor: (ticket) => Uri.parse('ws://x/ws?ticket=$ticket'),
        onRevoked: () => revoked++,
      );
    }

    testWidgets('delivers events, pings, and reconnects with a new ticket', (tester) async {
      final rt = service();
      final got = <String>[];
      final sub = rt.events.listen((e) => got.add('${e.event}:${e.payload['a']}'));
      rt.start();
      await tester.pump();
      expect(uris, ['ws://x/ws?ticket=t1']);

      sockets.last.incoming.add('{"event":"message:new","payload":{"a":1}}');
      sockets.last.incoming.add('not json');
      await tester.pump();
      expect(got, ['message:new:1']);

      await tester.pump(const Duration(seconds: 30));
      expect(sockets.last.sent.single, contains('"event":"ping"'));

      sockets.last.drop(1012);
      await tester.pump(const Duration(seconds: 2));
      expect(uris.last, 'ws://x/ws?ticket=t2');
      expect(revoked, 0);

      rt.stop();
      expect(sockets.last.closed, isTrue);
      expect(rt.send('typing', {}), isFalse);
      unawaited(sub.cancel());
    });

    testWidgets('close code 1008 ends the session and never reconnects', (tester) async {
      final rt = service()..start();
      await tester.pump();
      sockets.last.drop(1008);
      await tester.pump(const Duration(minutes: 2));
      expect(sockets, hasLength(1));
      expect(revoked, 1);
      rt.stop();
    });
  });

  testWidgets('AsyncView shows the error message with a retry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(MaterialApp(
      home: AsyncView<int>(
        value: AsyncValue.error(const ApiException('NETWORK'), StackTrace.empty),
        onRetry: () => retries++,
        builder: (n) => Text('$n'),
      ),
    ));
    expect(find.text('Nggak bisa terhubung. Periksa koneksi internetmu.'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    expect(retries, 1);
  });
}
