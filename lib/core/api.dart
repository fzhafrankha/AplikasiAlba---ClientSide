import 'package:dio/dio.dart';

typedef FieldError = ({String field, String rule});

class ApiException implements Exception {
  const ApiException(this.code, {this.status, this.serverMessage, this.fields = const [], this.retryAfter});

  final String code;
  final int? status;
  final String? serverMessage;
  final List<FieldError> fields;
  final Duration? retryAfter;

  @override
  String toString() => 'ApiException($code, $status)';
}

const _messages = {
  'NETWORK': 'Nggak bisa terhubung. Periksa koneksi internetmu.',
  'BAD_RESPONSE': 'Server lagi bermasalah. Coba lagi sebentar.',
  'INVALID_CREDENTIALS': 'Email atau kata sandi salah.',
  'EMAIL_ALREADY_REGISTERED': 'Email ini sudah terdaftar. Coba masuk.',
  'PHONE_ALREADY_REGISTERED': 'Nomor ini sudah terdaftar.',
  'INVALID_OTP': 'Kode salah atau sudah kedaluwarsa.',
  'OTP_COOLDOWN': 'Kode baru saja dikirim. Tunggu sebentar.',
  'OTP_LIMIT': 'Terlalu sering minta kode. Coba lagi nanti.',
  'TOO_MANY_ATTEMPTS': 'Terlalu banyak percobaan. Coba lagi nanti.',
  'TOO_MANY_LOGIN_ATTEMPTS': 'Terlalu banyak percobaan masuk. Coba lagi nanti.',
  'RATE_LIMITED': 'Terlalu cepat. Tunggu sebentar ya.',
  'ACCOUNT_INACTIVE': 'Akun ini nggak aktif.',
  'EMAIL_ALREADY_VERIFIED': 'Emailmu sudah terverifikasi.',
  'INVALID_REFRESH_TOKEN': 'Sesimu sudah habis. Masuk lagi ya.',
  'TOKEN_REVOKED': 'Sesimu sudah diakhiri. Masuk lagi ya.',
  'UNAUTHENTICATED': 'Kamu perlu masuk dulu.',
  'VALIDATION_ERROR': 'Ada isian yang belum pas.',
  'FORBIDDEN': 'Kamu nggak punya akses ke ini.',
  'INVALID_PASSWORD': 'Kata sandinya salah.',
  'INVALID_COUNTRY': 'Negara yang dipilih nggak dikenal.',
  'MAPS_UNAVAILABLE': 'Layanan peta belum tersedia.',
  'ROUTE_NOT_FOUND': 'Rute nggak ditemukan.',
  'UPLOAD_FAILED': 'Unggahan gagal. Coba lagi.',
  'FILE_TOO_LARGE': 'Filenya terlalu besar.',
  'UNSUPPORTED_FILE_TYPE': 'Jenis file ini belum didukung.',
};

String messageFor(ApiException e) {
  final text = _messages[e.code] ?? e.serverMessage ?? 'Ada yang salah. Coba lagi.';
  final wait = e.retryAfter?.inSeconds;
  return wait == null ? text : '$text Coba lagi dalam $wait detik.';
}

ApiException apiExceptionFrom(DioException e) {
  final inner = e.error;
  if (inner is ApiException) return inner;
  final res = e.response;
  if (res == null) return const ApiException('NETWORK');
  final body = res.data;
  final error = body is Map ? body['error'] : null;
  if (error is! Map || error['code'] is! String) {
    return ApiException('BAD_RESPONSE', status: res.statusCode);
  }
  final details = error['details'];
  final retry = int.tryParse(res.headers.value('retry-after') ?? '');
  return ApiException(
    error['code'] as String,
    status: res.statusCode,
    serverMessage: error['message'] as String?,
    fields: [
      if (details is List)
        for (final d in details)
          if (d is Map && d['field'] is String) (field: d['field'] as String, rule: '${d['rule'] ?? ''}'),
    ],
    retryAfter: retry == null ? null : Duration(seconds: retry),
  );
}

/// One page of a list endpoint.
typedef Paged = ({List<Map<String, dynamic>> items, int page, int perPage, int total});

extension PagedX on Paged {
  bool get hasMore => page * perPage < total;
}

/// Unwraps the `{success, data, meta}` envelope.
class ApiClient {
  ApiClient(this._dio);
  final Dio _dio;

  Future<Object?> get(String path, {Map<String, Object?>? query}) =>
      _send(() => _dio.get(path, queryParameters: query));

  /// [receiveTimeout] is for endpoints slower than the default, such as AI.
  Future<Object?> post(String path,
          {Object? body, Map<String, String>? headers, bool public = false, Duration? receiveTimeout}) =>
      _send(() => _dio.post(path,
          data: body,
          options: Options(headers: headers, receiveTimeout: receiveTimeout, extra: {'public': public})));

  Future<Object?> put(String path, {Object? body}) => _send(() => _dio.put(path, data: body));

  Future<Object?> patch(String path, {Object? body}) => _send(() => _dio.patch(path, data: body));

  Future<Object?> delete(String path) => _send(() => _dio.delete(path));

  Future<Paged> getPage(String path, {Map<String, Object?>? query}) async {
    final body = await _envelope(() => _dio.get(path, queryParameters: query));
    final meta = body['meta'] is Map ? body['meta'] as Map : const {};
    int number(String key, int fallback) => (meta[key] as num?)?.toInt() ?? fallback;
    final items = [for (final item in (body['data'] as List? ?? const [])) item as Map<String, dynamic>];
    return (
      items: items,
      page: number('page', 1),
      perPage: number('per_page', items.length),
      total: number('total', items.length),
    );
  }

  Future<Object?> _send(Future<Response<dynamic>> Function() request) async =>
      (await _envelope(request))['data'];

  Future<Map<dynamic, dynamic>> _envelope(Future<Response<dynamic>> Function() request) async {
    try {
      final res = await request();
      final body = res.data;
      if (body is Map && body['success'] == true) return body;
      throw ApiException('BAD_RESPONSE', status: res.statusCode);
    } on DioException catch (e) {
      throw apiExceptionFrom(e);
    }
  }
}
