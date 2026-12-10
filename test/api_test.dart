import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trevora/core/api.dart';

class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async => handler(o);

  @override
  void close({bool force = false}) {}
}

ResponseBody json(Object body, [int status = 200, Map<String, List<String>> headers = const {}]) =>
    ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...headers,
    });

ApiClient client(ResponseBody Function(RequestOptions) handler) =>
    ApiClient(Dio()..httpClientAdapter = FakeAdapter(handler));

Future<ApiException> failure(ResponseBody Function(RequestOptions) handler) async {
  try {
    await client(handler).get('/x');
  } on ApiException catch (e) {
    return e;
  }
  throw StateError('expected ApiException');
}

void main() {
  test('success returns data', () async {
    final data = await client((_) => json({'success': true, 'data': {'a': 1}})).get('/x');
    expect(data, {'a': 1});
  });

  test('error envelope keeps code and status', () async {
    final e = await failure((_) => json({'success': false, 'error': {'code': 'INVALID_CREDENTIALS'}}, 401));
    expect(e.code, 'INVALID_CREDENTIALS');
    expect(e.status, 401);
  });

  test('429 exposes Retry-After', () async {
    final e = await failure((_) => json({'success': false, 'error': {'code': 'RATE_LIMITED'}}, 429, {
          'retry-after': ['42'],
        }));
    expect(e.retryAfter, const Duration(seconds: 42));
    expect(messageFor(e), contains('42'));
  });

  test('HTML gateway page becomes BAD_RESPONSE', () async {
    final e = await failure((_) => ResponseBody.fromString('<html>bad gateway</html>', 502, headers: {
          Headers.contentTypeHeader: ['text/html'],
        }));
    expect(e.code, 'BAD_RESPONSE');
  });

  test('connection failure becomes NETWORK', () async {
    final e = await failure((o) => throw DioException.connectionError(requestOptions: o, reason: 'down'));
    expect(e.code, 'NETWORK');
    expect(messageFor(e), contains('koneksi'));
  });

  test('validation details become field errors', () async {
    final e = await failure((_) => json({
          'success': false,
          'error': {
            'code': 'VALIDATION_ERROR',
            'details': [
              {'field': 'email', 'rule': 'email'},
            ],
          },
        }, 422));
    expect(e.fields.single.field, 'email');
    expect(e.fields.single.rule, 'email');
  });
}
