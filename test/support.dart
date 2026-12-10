// Shared helpers for feature tests. Owned by the lead; features import, never edit.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trevora/core/api.dart';
import 'package:trevora/core/theme.dart';
import 'package:trevora/features/auth/auth.dart';

class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async => handler(o);

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(Object body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });

ResponseBody ok(Object? data, {Map<String, Object?>? meta}) =>
    jsonBody({'success': true, 'data': data, 'meta': ?meta});

ResponseBody apiFail(String code, [int status = 400]) => jsonBody({
      'success': false,
      'error': {'code': code},
    }, status);

ApiClient fakeApi(ResponseBody Function(RequestOptions) handler) =>
    ApiClient(Dio()..httpClientAdapter = FakeAdapter(handler));

/// Pumps [screen] inside the app theme, a router and a ProviderScope whose API
/// answers with [handler]. Navigating elsewhere renders the target path as text,
/// so a test can check where a button goes.
Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  required ResponseBody Function(RequestOptions) handler,
  List<Override> overrides = const [],
  ApiClient? api,
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => Scaffold(body: screen))],
    errorBuilder: (_, state) => Scaffold(body: Text(state.uri.toString())),
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [apiClientProvider.overrideWithValue(api ?? fakeApi(handler)), ...overrides],
    child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
  ));
  await tester.pumpAndSettle();
}
