import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trevora/core/api.dart';
import 'package:trevora/core/tokens.dart';
import 'package:trevora/features/auth/auth.dart';

import 'support.dart' show apiFail, fakeApi;
import 'tokens_test.dart' show MemoryStore, tokens;

User user([UserRole role = UserRole.traveller, bool verified = true]) =>
    User(id: '1', email: 'a@b.test', name: 'Ana', profilePhotoUrl: '', role: role, emailVerified: verified);

class FakeRepo implements AuthRepository {
  User current = user();
  ApiException? error;
  final calls = <String>[];
  Completer<void>? gate;

  Future<T> _do<T>(String call, T value) async {
    calls.add(call);
    await gate?.future;
    if (error != null) throw error!;
    return value;
  }

  @override
  Future<(User, Tokens)> login(String identifier, String password) => _do('login $identifier', (current, tokens('new')));
  @override
  Future<(User, Tokens)> register(
          {required UserRole role, required String name, required String email, required String password}) =>
      _do('register ${role.wire} $email', (user(role, false), tokens('new')));
  @override
  Future<User> me() => _do('me', current);
  @override
  Future<void> logout(String refreshToken) => _do('logout $refreshToken', null);
  @override
  Future<void> sendVerification() => _do('sendVerification', null);
  @override
  Future<void> verifyEmail(String code) => _do('verifyEmail $code', null);
  @override
  Future<void> forgotPassword(String email) => _do('forgotPassword $email', null);
  @override
  Future<void> resetPassword({required String email, required String code, required String newPassword}) =>
      _do('resetPassword $email $code', null);
}

(ProviderContainer, FakeRepo, MemoryStore) setUpSession([Tokens? stored]) {
  final repo = FakeRepo();
  final store = MemoryStore(stored);
  final c = ProviderContainer(retry: (_, _) => null, overrides: [
    // Screens behind the shells must never reach a real server in tests.
    apiClientProvider.overrideWithValue(fakeApi((_) => apiFail('NETWORK'))),
    tokenStoreProvider.overrideWithValue(store),
    authRepositoryProvider.overrideWithValue(repo),
  ]);
  addTearDown(c.dispose);
  return (c, repo, store);
}

void main() {
  test('parses backend user json', () {
    final u = User.fromJson({'id': '1', 'email': 'e', 'name': 'n', 'role': 'tour_guide', 'email_verified': true});
    expect((u.role, u.emailVerified, u.profilePhotoUrl), (UserRole.tourGuide, true, ''));
  });

  test('no stored tokens is signed out', () async {
    final (c, repo, _) = setUpSession();
    await c.read(sessionProvider.notifier).restore();
    expect(c.read(sessionProvider), isA<SignedOut>());
    expect(repo.calls, isEmpty);
  });

  test('stored tokens restore the user', () async {
    final (c, _, _) = setUpSession(tokens('a'));
    await c.read(sessionProvider.notifier).restore();
    expect(c.read(sessionProvider), isA<SignedIn>());
  });

  test('network failure on restore keeps tokens', () async {
    final (c, repo, store) = setUpSession(tokens('a'));
    repo.error = const ApiException('NETWORK');
    await c.read(sessionProvider.notifier).restore();
    expect(c.read(sessionProvider), isA<SessionError>());
    expect(store.value, isNotNull);
  });

  test('admin account is turned away', () async {
    final (c, repo, store) = setUpSession();
    repo.current = user(UserRole.admin);
    await c.read(sessionProvider.notifier).login('x@y.test', 'pw');
    expect((c.read(sessionProvider) as SignedOut).notice, 'Akun admin pakai dashboard admin.');
    expect(store.value, isNull);
  });

  test('lost session returns to signed out with a notice', () {
    final (c, _, _) = setUpSession();
    c.read(sessionProvider.notifier).sessionLost(const ApiException('TOKEN_REVOKED'));
    expect((c.read(sessionProvider) as SignedOut).notice, contains('Masuk lagi'));
  });

  test('logout clears tokens even when the server call fails', () async {
    final (c, repo, store) = setUpSession(tokens('a'));
    repo.error = const ApiException('NETWORK');
    await c.read(sessionProvider.notifier).logout();
    expect(store.value, isNull);
    expect(c.read(sessionProvider), isA<SignedOut>());
    expect(repo.calls, ['logout r-a']);
  });

  group('another tab changed the stored session', () {
    Future<(ProviderContainer, FakeRepo, MemoryStore)> signedIn() async {
      final t = setUpSession(tokens('a'));
      await t.$1.read(sessionProvider.notifier).restore();
      return t;
    }

    test('signed out there signs out here', () async {
      final (c, _, store) = await signedIn();
      store.value = null;
      await c.read(sessionProvider.notifier).syncWithStore();
      expect(c.read(sessionProvider), isA<SignedOut>());
    });

    test('signed in there restores this one', () async {
      final (c, _, store) = setUpSession();
      await c.read(sessionProvider.notifier).restore();
      store.value = tokens('b');
      await c.read(sessionProvider.notifier).syncWithStore();
      expect(c.read(sessionProvider), isA<SignedIn>());
    });

    test('another account replaces the user without a loading flash', () async {
      final (c, repo, _) = await signedIn();
      final seen = <SessionState>[];
      c.listen(sessionProvider, (_, next) => seen.add(next));
      repo.current = user(UserRole.tourGuide);
      await c.read(sessionProvider.notifier).syncWithStore();
      expect((c.read(sessionProvider) as SignedIn).user.role, UserRole.tourGuide);
      expect(seen.whereType<SessionLoading>(), isEmpty);
    });

    test('an unreachable server keeps this tab signed in', () async {
      final (c, repo, _) = await signedIn();
      repo.error = const ApiException('NETWORK');
      await c.read(sessionProvider.notifier).syncWithStore();
      expect(c.read(sessionProvider), isA<SignedIn>());
    });
  });
}
