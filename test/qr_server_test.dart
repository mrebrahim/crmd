import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sales_crm/qr_server.dart';

void main() {
  test('serves the current code and nothing else', () async {
    String? qr;
    final server = QrServer(() => qr);
    final address = await server.start();
    if (address == null) return markTestSkipped('no local network');
    final client = HttpClient();
    Future<(int, String)> get(String path) async {
      final r = await (await client.getUrl(Uri.parse('$address$path'))).close();
      return (r.statusCode, await utf8.decodeStream(r));
    }

    expect((await get('/')).$2, contains('/qr'));
    expect(await get('/qr'), (200, ''));
    qr = 'data:image/png;base64,AA==';
    expect(await get('/qr'), (200, qr));
    expect((await get('/x')).$1, 404);
    await server.stop();
    client.close();
  });
}
