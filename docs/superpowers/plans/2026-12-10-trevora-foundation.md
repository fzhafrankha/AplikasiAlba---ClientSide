# Trevora App Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Flutter web app that registers, logs in, verifies email, resets a password and lands each role in its own navigation shell, against the real Trevora backend.

**Architecture:** Feature folders (`lib/features/<area>/{data,application,ui}`) over a small `lib/core`. One `dio` client with an auth interceptor that routes every refresh through one `TokenManager`. Riverpod for state, `go_router` with a single redirect function for role guards.

**Tech Stack:** Flutter 3.50.2 / Dart 3.14.2, flutter_riverpod, go_router, dio, flutter_secure_storage, web (Web Locks), flutter_svg. Versions are whatever `flutter pub add` resolves; keep `pubspec.lock`.

**Spec:** `docs/superpowers/specs/2026-12-10-trevora-app-design.md` (§6, §9, §10, §11 step 1). This is plan 1; §11 steps 2-8 each get their own plan.

## Global Constraints

- Prerequisite: Flutter 3.50.2 is installed. The owner must approve the 2.15 GB download first.
- Project root is this folder; Dart package name `trevora`; Android id `my.id.fzhafran.trevora`; platforms `web,android` only.
- API base URL comes only from `--dart-define=TREVORA_API_BASE_URL` (default `http://localhost:8080`); prefix `/api/v1`.
- Response envelope: `{success, data, meta}` or `{success:false, error:{code, message, details}}`; branch on `error.code`, never on message text.
- All user-facing text is casual Indonesian.
- Colors: surface `#FBF7EE`, primary `#12A8A0`, accent `#FF6B57`, warning `#F2B33D`; light mode only. Card radius 24, chips pill-shaped. Touch targets at least 48 dp. Text contrast WCAG AA.
- Fonts are bundled assets, never fetched from a CDN.
- No numeric or URL literals in widgets: `AppConfig` for behaviour, `theme.dart` for design tokens.
- Refresh is single-flight, across browser tabs too. The backend rotates refresh tokens with no grace window.
- No git commits unless the owner asks.

## Review Focus

- Two tabs refresh at once: exactly one `/auth/refresh` call is made and neither tab is logged out. (Task 3)
- The refresh response is lost or the network is down: network failure keeps the session and shows "periksa koneksi"; only `INVALID_REFRESH_TOKEN` or `TOKEN_REVOKED` logs out. (Task 3)
- A non-JSON body (Caddy 502 HTML during redeploy) becomes a readable `ApiException`, not a type error. (Task 2)
- An admin account logs into the app: session is dropped with "Akun admin pakai dashboard admin". (Task 4)
- A browser reload on a deep link restores the session before the router decides, without flashing the login screen. (Task 5)

## File Map

```
lib/main.dart                         bootstrap, ProviderScope
lib/app.dart                          MaterialApp.router
lib/core/config/app_config.dart       AppConfig
lib/core/theme/theme.dart             tokens + ThemeData
lib/core/network/api_exception.dart   ApiException, messageFor
lib/core/network/api_client.dart      ApiClient (envelope)
lib/core/network/auth_interceptor.dart
lib/core/auth/tokens.dart             Tokens
lib/core/auth/token_store.dart        TokenStore, SecureTokenStore
lib/core/auth/token_manager.dart      TokenManager
lib/core/auth/refresh_lock.dart       conditional export: _io.dart / _web.dart
lib/features/auth/data/user.dart      User, UserRole
lib/features/auth/data/auth_repository.dart
lib/features/auth/application/session.dart
lib/features/auth/ui/{login,register,verify_email,forgot_password}_screen.dart
lib/shell/{router.dart,role_shell.dart,splash_screen.dart}
assets/splash/trevora_wordmark.svg
assets/fonts/
```

---

### Task 1: Scaffold, config, theme

**Files:** Create the project, `lib/core/config/app_config.dart`, `lib/core/theme/theme.dart`, `lib/main.dart`, `lib/app.dart`. Test: `test/core/app_config_test.dart`.

**Interfaces — Produces:**
- `class AppConfig { const AppConfig({required this.apiBaseUrl}); final String apiBaseUrl; Uri get apiRoot; Uri wsUri(String ticket); static const requestTimeout = Duration(seconds: 20); static const refreshLeeway = Duration(seconds: 30); }`, `const appConfig = AppConfig(...)` reading `String.fromEnvironment('TREVORA_API_BASE_URL', defaultValue: 'http://localhost:8080')`.
- `abstract final class AppColors`, `AppRadius`, `AppSpace`; `abstract final class Breakpoints { static const wide = 840.0; static const maxContent = 1120.0; }`; `ThemeData buildTheme()`.

- [ ] **Step 1:** Run `flutter create . --project-name trevora --org my.id.fzhafran --platforms web,android`, then `flutter pub add flutter_riverpod go_router dio flutter_secure_storage web flutter_svg`.
  Expected: `docs/` is untouched; `flutter analyze` reports no issues.
- [ ] **Step 2:** Write the failing test:
```dart
test('derives api root and websocket url', () {
  const c = AppConfig(apiBaseUrl: 'https://api.fzhafran.my.id');
  expect(c.apiRoot.toString(), 'https://api.fzhafran.my.id/api/v1');
  expect(c.wsUri('a b').toString(), 'wss://api.fzhafran.my.id/api/v1/ws?ticket=a+b');
});
```
  Check the real socket path in `AplikasiAlba-Backend/docs/06-realtime-chat.md` and use that in the test and code.
- [ ] **Step 3:** `flutter test test/core` — Expected: FAIL, `AppConfig` undefined.
- [ ] **Step 4:** Implement `AppConfig` and the theme (`ColorScheme.fromSeed(seedColor: AppColors.primary, surface: AppColors.surface)`); bundle Plus Jakarta Sans (OFL; keep its license file in `assets/fonts/`).
- [ ] **Step 5:** `flutter test && flutter analyze` — Expected: PASS, no issues.

### Task 2: API client and errors

**Files:** Create `lib/core/network/{api_exception,api_client}.dart`. Test: `test/core/api_client_test.dart`.

**Interfaces — Produces:**
- `class ApiException implements Exception { final String code; final int? status; final String? serverMessage; final List<FieldError> fields; final Duration? retryAfter; }`; `typedef FieldError = ({String field, String rule});`
- `String messageFor(ApiException e)`
- `class ApiClient { ApiClient(Dio dio); Future<Object?> get(String path, {Map<String, Object?>? query}); Future<Object?> post(String path, {Object? body, Map<String, String>? headers, bool public}); Future<Object?> patch(String path, {Object? body}); Future<Object?> delete(String path); }` — each returns `data`, throws `ApiException`.

- [ ] **Step 1:** Write failing tests with a fake `HttpClientAdapter`: success returns `data`; `401 {"error":{"code":"INVALID_CREDENTIALS"}}` throws with that code; `429` with `Retry-After: 42` sets `retryAfter == Duration(seconds: 42)` and `messageFor` contains `42`; HTML `502` throws `code == 'BAD_RESPONSE'`; connection error throws `code == 'NETWORK'`; `VALIDATION_ERROR` with `details: [{"field":"email","rule":"email"}]` exposes `fields.single.field == 'email'`.
- [ ] **Step 2:** Run — Expected: FAIL, undefined.
- [ ] **Step 3:** Implement. `messageFor` covers `NETWORK, BAD_RESPONSE, INVALID_CREDENTIALS, EMAIL_ALREADY_REGISTERED, PHONE_ALREADY_REGISTERED, INVALID_OTP, OTP_COOLDOWN, OTP_LIMIT, TOO_MANY_ATTEMPTS, TOO_MANY_LOGIN_ATTEMPTS, RATE_LIMITED, ACCOUNT_INACTIVE, EMAIL_ALREADY_VERIFIED, INVALID_REFRESH_TOKEN, TOKEN_REVOKED, UNAUTHENTICATED, VALIDATION_ERROR, FORBIDDEN, INVALID_PASSWORD, INVALID_COUNTRY`; otherwise `serverMessage`, otherwise a generic line.
- [ ] **Step 4:** Run — Expected: PASS.

### Task 3: Tokens, single-flight refresh, interceptor

**Files:** Create `lib/core/auth/{tokens,token_store,token_manager,refresh_lock,refresh_lock_io,refresh_lock_web}.dart`, `lib/core/network/auth_interceptor.dart`. Test: `test/core/token_manager_test.dart`, `test/core/auth_interceptor_test.dart`.

**Interfaces — Produces:**
- `class Tokens { final String accessToken, refreshToken; final DateTime accessExpiresAt; factory Tokens.fromJson(Map<String, dynamic>); Map<String, dynamic> toJson(); }` (JSON keys as the backend sends them: `access_token`, `access_token_expires_at`, `refresh_token`)
- `abstract interface class TokenStore { Future<Tokens?> read(); Future<void> write(Tokens t); Future<void> clear(); }`, `SecureTokenStore`
- `Future<T> withRefreshLock<T>(Future<T> Function() body)`
- `class TokenManager { TokenManager(TokenStore store, Future<Tokens> Function(String refreshToken) refresh, {void Function(ApiException)? onSessionLost}); Future<String?> accessToken(); Future<String?> refreshAfter401(String usedAccessToken); Future<void> set(Tokens t); Future<void> clear(); }`
- `class AuthInterceptor extends Interceptor { AuthInterceptor(TokenManager m, Dio retry); }` — requests with `extra['public'] == true` are untouched.

- [ ] **Step 1:** Write failing tests with an in-memory store and a counting fake refresh:
  - 10 concurrent `accessToken()` calls on an expired token → refresh count 1, all get the new token.
  - Two `TokenManager`s sharing one store (two tabs) → refresh count 1.
  - `refreshAfter401(old)` when the store already holds a newer token → returns it, count 0.
  - refresh throws `NETWORK` → store keeps the old tokens, `onSessionLost` not called, the call throws.
  - refresh throws `INVALID_REFRESH_TOKEN` or `TOKEN_REVOKED` → store cleared, `onSessionLost` called once, returns null.
  - interceptor: a `401` request is retried exactly once; a second `401` is passed through.
- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement. Inside `withRefreshLock`, re-read the store first and skip the refresh if the stored token differs and is not expired. In-process: one shared `Future`. Web lock: `navigator.locks.request('trevora-refresh', …)` via `package:web`; IO: run the body directly. Select with `export 'refresh_lock_io.dart' if (dart.library.js_interop) 'refresh_lock_web.dart';`.
- [ ] **Step 4:** `flutter test && flutter build web` — Expected: PASS and a successful build (this proves the web lock compiles).

### Task 4: Auth repository and session

**Files:** Create `lib/features/auth/data/{user,auth_repository}.dart`, `lib/features/auth/application/session.dart`. Test: `test/features/auth/session_test.dart`.

**Interfaces — Consumes:** `ApiClient`, `TokenManager`. **Produces:**
- `enum UserRole { traveller, tourGuide, admin }`; `class User { final String id, email, name, profilePhotoUrl; final UserRole role; final bool emailVerified; factory User.fromJson(Map<String, dynamic>); }`
- `class AuthRepository { Future<(User, Tokens)> login(String identifier, String password); Future<(User, Tokens)> register({required UserRole role, required String name, required String email, required String password}); Future<User> me(); Future<void> logout(); Future<void> sendVerification(); Future<void> verifyEmail(String code); Future<void> forgotPassword(String email); Future<void> resetPassword({required String email, required String code, required String newPassword}); }`
- `sealed class SessionState`: `SessionLoading`, `SignedOut(String? notice)`, `SignedIn(User user)`, `SessionError(ApiException e)`
- `sessionProvider` (`NotifierProvider<SessionController, SessionState>`) with `restore()`, `login`, `register`, `logout`, `reloadUser()`; plus `apiClientProvider`, `authRepositoryProvider`.

Wire names: `role` is `traveller` or `tour_guide`; user JSON has `profile_photo_url`, `email_verified`; auth response is `{user, tokens, mfa_required}`; login field is `identifier`; reset field is `new_password`; paths are `/auth/{register,login,refresh,logout,forgot-password,reset-password,email/send-verification,email/verify}` and `/me`. Public (no token): register, login, refresh, forgot-password, reset-password.

- [ ] **Step 1:** Failing tests with a fake repository: no stored tokens → `SignedOut`; stored tokens → `restore()` yields `SignedIn` from `me()`; `me()` network failure → `SessionError`, tokens kept; admin user (or `mfa_required`) → `SignedOut('Akun admin pakai dashboard admin.')`, tokens cleared; `onSessionLost` → `SignedOut` with notice; `logout()` clears tokens even when the server call fails.
- [ ] **Step 2:** Run — Expected: FAIL. **Step 3:** Implement. **Step 4:** Run — Expected: PASS.

### Task 5: Router, guards, role shells

**Files:** Create `lib/shell/{router,role_shell}.dart`; modify `lib/app.dart`. Test: `test/shell/router_test.dart`.

**Interfaces — Produces:** `String? redirectFor(SessionState s, Uri location)`; `routerProvider`; `class RoleShell extends StatelessWidget`.

Routes: `/splash`, `/login`, `/register`, `/forgot-password`, `/verify-email`, `/t/{home,explore,trips,chat,profile}`, `/g/{home,schedules,bookings,chat,profile}`. Labels: Beranda, Jelajah, Trip, Chat, Profil / Beranda, Jadwal, Booking, Chat, Profil.

- [ ] **Step 1:** Failing tests: loading on `/t/chat` → `/splash?from=%2Ft%2Fchat`; signed in traveller on that splash → `/t/chat`; signed out on `/g/home` → `/login`; traveller on `/g/home` → `/t/home`; guide on `/t/home` → `/g/home`; signed in on `/login` → role home; `from=https://evil.example` is ignored. Widget test: below 840 px a `NavigationBar`, above it a `NavigationRail`, each with the five labels of the role.
- [ ] **Step 2:** Run — FAIL. **Step 3:** Implement with `StatefulShellRoute.indexedStack`; tab bodies are friendly "Segera hadir" empty states; profile tab has logout and, when unverified, a "Verifikasi email" button. **Step 4:** Run — PASS.

### Task 6: Auth screens

**Files:** Create the four screens in `lib/features/auth/ui/`. Test: `test/features/auth/screens_test.dart`.

**Interfaces — Consumes:** `sessionProvider`, `authRepositoryProvider`, `messageFor`.

- [ ] **Step 1:** Failing widget tests: empty login submit shows field errors and calls nothing; the button is disabled while a request is pending; `INVALID_CREDENTIALS` shows its message; register sends `tour_guide` when "Aku pemandu" is selected; password shorter than 8 is rejected client-side; verify-email accepts exactly 6 digits and disables "Kirim ulang" with a countdown after `OTP_COOLDOWN`; forgot-password moves from the email step to the code + new password step.
- [ ] **Step 2:** Run — FAIL. **Step 3:** Implement. Server `fields` show under the matching input; use `AutofillGroup` with the standard hints. **Step 4:** Run — PASS.

### Task 7: Splash wordmark

**Files:** Create `assets/splash/trevora_wordmark.svg`, `lib/shell/splash_screen.dart`; modify `web/index.html`, `android/app/src/main/res/drawable*/launch_background.xml`. Test: `test/shell/splash_test.dart`.

- [ ] **Step 1:** Failing test: splash renders an image with semantic label `TREVORA`.
- [ ] **Step 2:** Draw the wordmark as hand-built SVG paths (no `<text>`): thick doodle letters, `TRE` over `VORA`, letters and lines overlapping slightly, sticker outline, palette colors. Look at the rendered PNG and adjust until all seven letters read clearly.
- [ ] **Step 3:** Entrance animation (scale and fade, skipped when `MediaQuery.disableAnimations`). `web/index.html` shows the same SVG until Flutter's first frame; title "Trevora", theme color `#12A8A0`.
- [ ] **Step 4:** Run tests — PASS.

### Task 8: End-to-end against the real backend

**Files:** Create `README.md`.

- [ ] **Step 1:** Start the local backend (`AplikasiAlbaAdminDash/scripts/dev-backend.sh start`) with `CORS_ALLOWED_ORIGINS=http://localhost:5555`.
- [ ] **Step 2:** `flutter run -d chrome --web-port 5555`; in the browser: register a traveller, read the OTP from the backend log, verify, log out, register a guide, confirm the guide shell.
  Expected: every step succeeds; no CORS errors in the console.
- [ ] **Step 3:** Set `ACCESS_TOKEN_TTL=1m` on the local backend, open two tabs, wait, act in both. Expected: one `/auth/refresh` in the backend log, both stay signed in.
- [ ] **Step 4:** `flutter analyze && flutter test && flutter build web --release` — Expected: all pass.
- [ ] **Step 5:** Write `README.md`: run, test, build commands and the `TREVORA_API_BASE_URL` define.
