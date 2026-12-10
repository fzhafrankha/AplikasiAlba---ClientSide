import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/tokens.dart';

const adminNotice = 'Akun admin pakai dashboard admin.';

enum UserRole {
  traveller('traveller'),
  tourGuide('tour_guide'),
  admin('admin');

  const UserRole(this.wire);
  final String wire;
}

class User {
  const User({
    required this.id,
    required this.email,
    required this.name,
    required this.profilePhotoUrl,
    required this.role,
    required this.emailVerified,
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as String,
        email: j['email'] as String,
        name: j['name'] as String,
        profilePhotoUrl: (j['profile_photo_url'] as String?) ?? '',
        role: UserRole.values.firstWhere((r) => r.wire == j['role']),
        emailVerified: j['email_verified'] as bool,
      );

  final String id;
  final String email;
  final String name;
  final String profilePhotoUrl;
  final UserRole role;
  final bool emailVerified;
}

(User, Tokens) _session(Object? data) {
  final m = data as Map<String, dynamic>;
  // Only admins have MFA, and this app has no admin screens.
  if (m['mfa_required'] == true) throw const ApiException('ADMIN_ACCOUNT');
  return (
    User.fromJson(m['user'] as Map<String, dynamic>),
    Tokens.fromJson(m['tokens'] as Map<String, dynamic>),
  );
}

class AuthRepository {
  AuthRepository(this._api);
  final ApiClient _api;

  Future<(User, Tokens)> login(String identifier, String password) async => _session(
      await _api.post('/auth/login', body: {'identifier': identifier, 'password': password}, public: true));

  Future<(User, Tokens)> register({
    required UserRole role,
    required String name,
    required String email,
    required String password,
  }) async =>
      _session(await _api.post('/auth/register',
          body: {'role': role.wire, 'name': name, 'email': email, 'password': password}, public: true));

  Future<User> me() async => User.fromJson(await _api.get('/me') as Map<String, dynamic>);

  Future<void> logout(String refreshToken) => _api.post('/auth/logout', body: {'refresh_token': refreshToken});

  Future<void> sendVerification() => _api.post('/auth/email/send-verification');

  Future<void> verifyEmail(String code) => _api.post('/auth/email/verify', body: {'code': code});

  Future<void> forgotPassword(String email) =>
      _api.post('/auth/forgot-password', body: {'email': email}, public: true);

  Future<void> resetPassword({required String email, required String code, required String newPassword}) => _api.post(
      '/auth/reset-password',
      body: {'email': email, 'code': code, 'new_password': newPassword},
      public: true);
}

Dio _newDio() => Dio(BaseOptions(
      baseUrl: appConfig.apiRoot.toString(),
      connectTimeout: AppConfig.requestTimeout,
      receiveTimeout: AppConfig.requestTimeout,
    ));

final tokenStoreProvider = Provider<TokenStore>((_) => SecureTokenStore());

final tokenManagerProvider = Provider<TokenManager>((ref) {
  final plain = ApiClient(_newDio());
  return TokenManager(
    ref.watch(tokenStoreProvider),
    (refreshToken) async =>
        _session(await plain.post('/auth/refresh', body: {'refresh_token': refreshToken}, public: true)).$2,
    onSessionLost: (e) => ref.read(sessionProvider.notifier).sessionLost(e),
  );
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final dio = _newDio()..interceptors.add(AuthInterceptor(ref.watch(tokenManagerProvider), _newDio()));
  return ApiClient(dio);
});

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(apiClientProvider)));

sealed class SessionState {
  const SessionState();
}

class SessionLoading extends SessionState {
  const SessionLoading();
}

class SignedOut extends SessionState {
  const SignedOut([this.notice]);
  final String? notice;
}

class SignedIn extends SessionState {
  const SignedIn(this.user);
  final User user;
}

/// The session exists but the server could not be reached.
class SessionError extends SessionState {
  const SessionError(this.error);
  final ApiException error;
}

/// Reads its dependencies lazily: the token manager calls back into this notifier.
class SessionController extends Notifier<SessionState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);
  TokenManager get _tokens => ref.read(tokenManagerProvider);

  @override
  SessionState build() => const SessionLoading();

  Future<void> restore() async {
    state = const SessionLoading();
    if (!await _tokens.hasSession) {
      state = const SignedOut();
      return;
    }
    try {
      await reloadUser();
    } on ApiException catch (e) {
      if (state is SignedOut) return;
      if (e.status == 401) {
        await _tokens.clear();
        state = SignedOut(messageFor(e));
      } else {
        state = SessionError(e);
      }
    }
  }

  Future<void> reloadUser() async => _enter(await _repo.me());

  Future<void> login(String identifier, String password) => _start(() => _repo.login(identifier, password));

  Future<void> register({
    required UserRole role,
    required String name,
    required String email,
    required String password,
  }) =>
      _start(() => _repo.register(role: role, name: name, email: email, password: password));

  Future<void> logout() async {
    try {
      // A refresh here rotates the refresh token, so read it afterwards.
      await _tokens.accessToken();
      final refreshToken = await _tokens.refreshToken;
      if (refreshToken != null) await _repo.logout(refreshToken);
    } on ApiException {
      // Signing out locally must work offline.
    }
    await _tokens.clear();
    state = const SignedOut();
  }

  void sessionLost(ApiException e) => state = SignedOut(messageFor(e));

  /// Another tab changed the stored session. No [SessionLoading] for a signed-in
  /// tab: this also fires on every routine refresh.
  Future<void> syncWithStore() async {
    if (state is SessionLoading) return;
    if (!await _tokens.hasSession) {
      if (state is! SignedOut) state = const SignedOut();
    } else if (state is SignedIn) {
      try {
        await reloadUser();
      } on ApiException {
        // Offline or revoked: the next request of this tab reports it.
      }
    } else {
      await restore();
    }
  }

  Future<void> _start(Future<(User, Tokens)> Function() call) async {
    try {
      final (user, tokens) = await call();
      await _tokens.set(tokens);
      await _enter(user);
    } on ApiException catch (e) {
      if (e.code != 'ADMIN_ACCOUNT') rethrow;
      state = const SignedOut(adminNotice);
    }
  }

  Future<void> _enter(User user) async {
    if (user.role == UserRole.admin) {
      await _tokens.clear();
      state = const SignedOut(adminNotice);
    } else {
      state = SignedIn(user);
    }
  }
}

final sessionProvider = NotifierProvider<SessionController, SessionState>(SessionController.new);
