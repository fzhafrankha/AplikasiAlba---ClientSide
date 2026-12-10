/// One process, one `TokenManager`: its in-flight future is already the lock.
Future<T> withRefreshLock<T>(Future<T> Function() body) => body();

/// There are no other tabs outside the browser.
void onStorageChange(String key, void Function() onChange) {}
