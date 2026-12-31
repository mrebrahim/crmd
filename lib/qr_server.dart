import 'dart:io';

import 'words.dart';

/// Shows the linking QR code on another screen in the same Wi-Fi: a phone
/// cannot scan itself. Runs only while the linking screen is open, and serves
/// nothing but the code.
class QrServer {
  QrServer(this.qr);

  /// The current code as an image data URL, null while there is none.
  final String? Function() qr;
  HttpServer? _server;

  /// Returns the address to open, or null without a local network.
  Future<String?> start() async {
    final ip = await _localIp();
    if (ip == null) return null;
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 8080);
    } on SocketException {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = server;
    server.listen((request) async {
      final response = request.response;
      response.headers.set('cache-control', 'no-store');
      switch (request.uri.path) {
        case '/':
          response.headers.contentType = ContentType.html;
          response.write(_page);
        case '/qr':
          response.headers.contentType = ContentType.text;
          response.write(qr() ?? '');
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });
    return 'http://$ip:${server.port}';
  }

  Future<void> stop() async => _server?.close(force: true);

  static Future<String?> _localIp() async {
    final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
    // Wi-Fi before anything else: mobile data has private addresses too.
    all.sort((a, b) => _rank(a.name).compareTo(_rank(b.name)));
    for (final i in all) {
      if (_rank(i.name) > 1) continue;
      for (final a in i.addresses) {
        if (!a.isLoopback && !a.isLinkLocal) return a.address;
      }
    }
    return null;
  }

  static int _rank(String name) => name.startsWith('wlan')
      ? 0
      : RegExp('^(ap|swlan|eth|en)').hasMatch(name)
      ? 1
      : 2;
}

String get _page =>
    '''
<!doctype html><html dir="${tr('rtl', 'ltr')}" lang="${language.value.name}"><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>${tr('زبونك', 'Zabonak')}</title>
<style>body{font:22px sans-serif;text-align:center;background:#fff;color:#111;margin:32px}
img{width:min(70vh,85vw);image-rendering:pixelated;padding:24px}</style>
<p id="t"></p><img id="q" hidden>
<script>
const q = document.getElementById('q'), t = document.getElementById('t');
let changed = 0;
async function tick() {
  let text = '';
  try {
    const src = await (await fetch('/qr', {signal: AbortSignal.timeout(3000)})).text();
    if (src && src !== q.src) { q.src = src; changed = Date.now(); }
    q.hidden = !src;
    text = src ? "${tr('امسح الكود ده من الواتساب: الأجهزة المرتبطة، ربط جهاز', 'Scan this code from WhatsApp: Linked devices, Link a device')}"
      : "${tr('مفيش QR دلوقتي. بص على الـ CRM في الموبايل', 'No QR code right now. Check the app on your phone')}";
  } catch (_) {
    // Out of reach: what is on screen stays good only for a little while.
    if (Date.now() - changed > 20000) q.hidden = true;
    text = q.hidden ? "${tr('الموبايل مش بيرد. افتح الـ CRM على تبويب واتساب', 'The phone isn’t responding. Open the WhatsApp tab in the app')}"
      : "${tr('امسح الكود ده من الواتساب: الأجهزة المرتبطة، ربط جهاز', 'Scan this code from WhatsApp: Linked devices, Link a device')}";
  }
  t.textContent = text;
  setTimeout(tick, 1000);
}
tick();
</script></html>
''';
