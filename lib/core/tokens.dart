import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'config.dart';
import 'refresh_lock_io.dart' if (dart.library.js_interop) 'refresh_lock_web.dart';

class Tokens {
  const Tokens({required this.accessToken, required this.refreshToken, required this.accessExpiresAt});

  factory Tokens.fromJson(Map<String, dynamic> j) => Tokens(
        accessToken: j['access_token'] as String,
        refreshToken: j['refresh_token'] as String,
        accessExpiresAt: DateTime.parse(j['access_token_expires_at'] as String),
      );

  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAt;

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'access_token_expires_at': accessExpiresAt.toUtc().toIso8601String(),
      };
}

abstract interface class TokenStore {
  Future<Tokens?> read();
  Future<void> write(Tokens t);
  Future<void> clear();
}

/// On web this is browser storage, readable by injected script (accepted in the design doc).
class SecureTokenStore implements TokenStore {
  static const _key = 'trevora.tokens';

  /// Calls [onChange] when another browser tab writes or removes the session.
  static void watch(void Function() onChange) => onStorageChange(_key, onChange);
  final _storage = const FlutterSecureStorage();

  @override
  Future<Tokens?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      return raw == null ? null : Tokens.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // Unreadable or corrupt storage means signed out, not a crash.
      return null;
    }
  }

  @override
  Future<void> write(Tokens t) => _storage.write(key: _key, value: jsonEncode(t.toJson()));

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// The only place that refreshes. The backend rotates refresh tokens with no grace
/// window, so two refreshes with the same token end every session.
class TokenManager {
  TokenManager(this._store, this._refresh, {this.onSessionLost});

  final TokenStore _store;
  final Future<Tokens> Function(String refreshToken) _refresh;
  final void Function(ApiException)? onSessionLost;
  Future<String?>? _inflight;

  bool _stale(Tokens t) => !t.accessExpiresAt.subtract(AppConfig.refreshLeeway).isAfter(DateTime.now());

  Future<String?> accessToken() async {
    final t = await _store.read();
    if (t == null) return null;
    return _stale(t) ? _refreshOnce(t.accessToken) : t.accessToken;
  }

  Future<String?> refreshAfter401(String usedAccessToken) => _refreshOnce(usedAccessToken);

  Future<void> set(Tokens t) => _store.write(t);

  Future<void> clear() => _store.clear();

  Future<bool> get hasSession async => await _store.read() != null;

  Future<String?> get refreshToken async => (await _store.read())?.refreshToken;

  Future<String?> _refreshOnce(String used) =>
      _inflight ??= withRefreshLock(() => _doRefresh(used)).whenComplete(() => _inflight = null);

  Future<String?> _doRefresh(String used) async {
    // Re-read inside the lock: another tab may have refreshed already.
    final t = await _store.read();
    if (t == null) return null;
    if (t.accessToken != used && !_stale(t)) return t.accessToken;
    try {
      final next = await _refresh(t.refreshToken);
      await _store.write(next);
      return next.accessToken;
    } on ApiException catch (e) {
      if (e.code != 'INVALID_REFRESH_TOKEN' && e.code != 'TOKEN_REVOKED') rethrow;
      await _store.clear();
      onSessionLost?.call(e);
      return null;
    }
  }
}

class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._tokens, this._retry);

  final TokenManager _tokens;
  final Dio _retry;

  /// Other 401s (a wrong password, say) must not rotate the refresh token.
  static const _expired = {null, 'UNAUTHENTICATED', 'INVALID_TOKEN', 'TOKEN_REVOKED'};

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (options.extra['public'] != true) {
      try {
        final t = await _tokens.accessToken();
        if (t != null) options.headers['Authorization'] = 'Bearer $t';
      } on ApiException catch (e) {
        return handler.reject(DioException(requestOptions: options, error: e));
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final sent = options.headers['Authorization'] as String?;
    if (err.response?.statusCode != 401 || sent == null || !_expired.contains(apiExceptionCode(err))) {
      return handler.next(err);
    }
    try {
      final t = await _tokens.refreshAfter401(sent.substring('Bearer '.length));
      if (t == null) return handler.next(err);
      options.headers['Authorization'] = 'Bearer $t';
      handler.resolve(await _retry.fetch(options));
    } on ApiException catch (e) {
      handler.reject(DioException(requestOptions: options, error: e));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  static String? apiExceptionCode(DioException e) {
    final body = e.response?.data;
    final error = body is Map ? body['error'] : null;
    return error is Map ? error['code'] as String? : null;
  }
}
