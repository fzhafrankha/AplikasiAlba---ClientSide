/// Behaviour knobs. Design tokens live in `theme.dart`.
class AppConfig {
  const AppConfig({required this.apiBaseUrl});

  final String apiBaseUrl;

  Uri get apiRoot => Uri.parse('$apiBaseUrl/api/v1');

  Uri wsUri(String ticket) => apiRoot.replace(
        scheme: apiRoot.scheme == 'https' ? 'wss' : 'ws',
        path: '${apiRoot.path}/ws',
        queryParameters: {'ticket': ticket},
      );

  static const requestTimeout = Duration(seconds: 20);

  /// The backend waits up to 120s for the AI provider.
  static const aiTimeout = Duration(seconds: 130);

  /// Refresh this long before the access token expires.
  static const refreshLeeway = Duration(seconds: 30);

  /// Backend limit between two verification mails.
  static const otpResendCooldown = Duration(seconds: 60);

  static const splashMinimum = Duration(milliseconds: 1200);
  static const splashAnimation = Duration(milliseconds: 700);

  static const passwordMinLength = 8;
  static const passwordMaxLength = 72;
  static const otpLength = 6;

  /// Upload limits, mirrored from the backend presign rules.
  static const maxPhotoBytes = 5 * 1024 * 1024;
  static const maxFileBytes = 10 * 1024 * 1024;
  static const uploadTimeout = Duration(minutes: 2);

  static const socketPing = Duration(seconds: 30);
  static const socketRetryMin = Duration(seconds: 1);
  static const socketRetryMax = Duration(seconds: 30);

  static const pageSize = 20;
}

const appConfig = AppConfig(
  apiBaseUrl: String.fromEnvironment('TREVORA_API_BASE_URL', defaultValue: 'http://localhost:8080'),
);
