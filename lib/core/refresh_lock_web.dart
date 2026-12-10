import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Web Locks, so that two tabs never spend the same refresh token.
Future<T> withRefreshLock<T>(Future<T> Function() body) async {
  // Web Locks exists only in secure contexts (https, localhost).
  if (!web.window.isSecureContext) return body();
  late T result;
  Object? error;
  StackTrace? stack;
  Future<void> run() async {
    try {
      result = await body();
    } catch (e, s) {
      error = e;
      stack = s;
    }
  }

  await web.window.navigator.locks.request('trevora-refresh', ((web.Lock? _) => run().toJS).toJS).toDart;
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return result;
}

/// The `storage` event fires only in the tabs that did not make the change.
void onStorageChange(String key, void Function() onChange) {
  web.window.addEventListener(
    'storage',
    ((web.StorageEvent e) {
      // A null key means the whole storage was cleared.
      if (e.key?.endsWith('.$key') ?? true) onChange();
    }).toJS,
  );
}
