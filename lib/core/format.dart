import 'dart:math';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];

/// Formats the backend's decimal string. Digits are grouped as text: money is
/// never turned into a `double`.
String formatMoney(String amount, String currency) {
  final negative = amount.startsWith('-');
  final parts = (negative ? amount.substring(1) : amount).split('.');
  final whole = parts.first.isEmpty ? '0' : parts.first;
  final grouped = whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  var fraction = parts.length > 1 ? parts[1] : '';
  fraction = RegExp(r'^0*$').hasMatch(fraction) ? '' : ',${fraction.padRight(2, '0')}';
  return '${negative ? '-' : ''}$currency $grouped$fraction';
}

String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String formatDateTime(DateTime d) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${formatDate(d)}, ${two(d.hour)}.${two(d.minute)}';
}

/// `YYYY-MM-DD`, the form the API takes for calendar dates.
String apiDate(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// Value for the `Idempotency-Key` header. Make one per user action and reuse it
/// when that same action is retried.
String newIdempotencyKey() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
