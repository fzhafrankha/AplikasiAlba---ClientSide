
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trevora/core/api.dart';
import 'package:trevora/core/tokens.dart';

import 'api_test.dart' show FakeAdapter, json;

class MemoryStore implements TokenStore {
  MemoryStore([this.value]);
  Tokens? value;
  @override
  Future<Tokens?> read() async => value;
  @override
  Future<void> write(Tokens t) async => value = t;
  @override
  Future<void> clear() async => value = null;
}

Tokens tokens(String name, {bool expired = false}) => Tokens(
      accessToken: 'a-$name',
      refreshToken: 'r-$name',
      accessExpiresAt: DateTime.now().add(expired ? const Duration(minutes: -1) : const Duration(minutes: 15)),
    );

void main() {
  test('concurrent callers share one refresh', () async {
    var count = 0;
    final m = TokenManager(MemoryStore(tokens('old', expired: true)), (_) async {
      count++;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return tokens('new');
    });
    final got = await Future.wait(List.generate(10, (_) => m.accessToken()));
    expect(count, 1);
    expect(got.toSet(), {'a-new'});
  });

  test('two managers over one store refresh once', () async {
    var count = 0;
    final store = MemoryStore(tokens('old', expired: true));
    Future<Tokens> refresh(String _) async {
      count++;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return tokens('new');
    }

    final one = TokenManager(store, refresh);
    final two = TokenManager(store, refresh);
    await one.accessToken();
    expect(await two.accessToken(), 'a-new');
    expect(count, 1);
  });

  test('401 on a stale token reuses the newer stored one', () async {
    var count = 0;
    final m = TokenManager(MemoryStore(tokens('new')), (_) async {
      count++;
      return tokens('newer');
    });
    expect(await m.refreshAfter401('a-old'), 'a-new');
    expect(count, 0);
  });

  test('network failure keeps the session', () async {
    final store = MemoryStore(tokens('old', expired: true));
    var lost = 0;
    final m = TokenManager(store, (_) async => throw const ApiException('NETWORK'), onSessionLost: (_) => lost++);
    await expectLater(m.accessToken(), throwsA(isA<ApiException>()));
    expect(store.value?.refreshToken, 'r-old');
    expect(lost, 0);
  });

  for (final code in ['INVALID_REFRESH_TOKEN', 'TOKEN_REVOKED']) {
    test('$code ends the session once', () async {
      final store = MemoryStore(tokens('old', expired: true));
      var lost = 0;
      final m = TokenManager(store, (_) async => throw ApiException(code), onSessionLost: (_) => lost++);
      expect(await Future.wait([m.accessToken(), m.accessToken()]), [null, null]);
      expect(store.value, isNull);
      expect(lost, 1);
    });
  }

  test('interceptor retries a 401 exactly once', () async {
    final seen = <String?>[];
    Dio dio() => Dio()
      ..httpClientAdapter = FakeAdapter((o) {
        seen.add(o.headers['Authorization'] as String?);
        return json({'success': false, 'error': {'code': 'UNAUTHENTICATED'}}, 401);
      });
    final m = TokenManager(MemoryStore(tokens('old')), (_) async => tokens('new'));
    final main = dio();
    main.interceptors.add(AuthInterceptor(m, dio()));
    await expectLater(ApiClient(main).get('/me'), throwsA(isA<ApiException>()));
    expect(seen, ['Bearer a-old', 'Bearer a-new']);
  });

  test('public requests carry no token', () async {
    String? auth = 'unset';
    final main = Dio()
      ..httpClientAdapter = FakeAdapter((o) {
        auth = o.headers['Authorization'] as String?;
        return json({'success': true, 'data': null});
      });
    main.interceptors.add(AuthInterceptor(TokenManager(MemoryStore(tokens('old')), (_) async => tokens('new')), Dio()));
    await ApiClient(main).post('/auth/login', public: true);
    expect(auth, isNull);
  });
}
