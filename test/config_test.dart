import 'package:flutter_test/flutter_test.dart';
import 'package:trevora/core/config.dart';

void main() {
  test('derives api root and websocket url', () {
    const c = AppConfig(apiBaseUrl: 'https://api.fzhafran.my.id');
    expect(c.apiRoot.toString(), 'https://api.fzhafran.my.id/api/v1');
    expect(c.wsUri('a b').toString(), 'wss://api.fzhafran.my.id/api/v1/ws?ticket=a+b');
  });
}
