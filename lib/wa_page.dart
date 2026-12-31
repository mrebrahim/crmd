import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'chats.dart';
import 'platform/page_host.dart';
import 'wa_hub.dart';
import 'whatsapp_page.dart';
import 'words.dart';

/// Starts the WhatsApp page of [s] and connects the two. [onMade] is called when
/// there is a page to put somewhere, before it loads anything.
Future<void> openPage(
  WaSession s,
  PageHost host, {
  required void Function() onMade,
}) async {
  s.forget();
  s.setStatus(LinkStatus.starting);
  try {
    final web = await _createPage(s, host);
    s.web = web;
    s.run = web.runJavaScript;
    onMade();
    await web.loadRequest(Uri.https('web.whatsapp.com', '/'));
  } on PlatformException catch (e) {
    debugPrint('$e');
    s.setStatus(LinkStatus.failed, host.failure(e));
  }
}

Future<WebViewController> _createPage(WaSession s, PageHost host) async {
  final web = await host.create('account-${s.accountId}');
  final library = lighter(
    await rootBundle.loadString('assets/whatsapp/wa-js-4.8.6.js'),
  );
  final bridge = await rootBundle.loadString('assets/whatsapp/bridge.js');

  Future<void> inject() async {
    try {
      await web.runJavaScript(
        'window.__crmFull = ${s.fullPage || !host.narrow};$whatsAppScript',
      );
    } on PlatformException catch (e) {
      debugPrint('$e');
    }
  }

  // Only on a linked page: WhatsApp's own linking has to run untouched.
  // Once per page load. The library's own analytics and link preview
  // servers stay off: nothing goes anywhere but WhatsApp.
  Future<void> injectBridge() async {
    try {
      final had = await web.runJavaScriptReturningResult(
        '(() => { if (window.__crmBridge || !($linkedPage)) return 1; '
        'window.__crmBridge = true; return 0; })()',
      );
      if ('$had' != '0') return;
      await web.runJavaScript(
        'window.WPPConfig = {disableGoogleAnalytics: true, '
        'googleAnalyticsId: null, deviceName: false, '
        'linkPreviewApiServers: [], sendStatusToDevice: false};',
      );
      await web.runJavaScript(library);
      await web.runJavaScript(bridge);
    } on PlatformException catch (e) {
      debugPrint('$e');
    }
  }

  await web.setJavaScriptMode(JavaScriptMode.unrestricted);
  await web.addJavaScriptChannel(
    'CRM',
    onMessageReceived: (m) {
      s.receive(m.message);
      // Linking just finished, or the chat list is up.
      if (s.page.linked == true) injectBridge();
    },
  );
  await web.setNavigationDelegate(
    NavigationDelegate(
      // The page moves on by itself while loading, so ask more than once;
      // the script runs only the first time on each page.
      onPageFinished: (_) {
        s.mark('p');
        inject();
        // Time for the linking screen to show up, if there is going to be one.
        Timer(const Duration(seconds: 6), injectBridge);
      },
      onProgress: (progress) {
        if (progress > 60) inject();
      },
      onUrlChange: (_) => inject(),
      onWebResourceError: (e) {
        if (e.isForMainFrame ?? false) {
          s.setStatus(
            LinkStatus.failed,
            tr(
              'مفيش اتصال. اتأكد من النت وجرب تاني',
              'No connection. Check your internet and try again',
            ),
          );
        }
      },
      onNavigationRequest: (request) {
        final uri = Uri.parse(request.url);
        if (uri.host == 'web.whatsapp.com' ||
            uri.scheme == 'blob' ||
            uri.scheme == 'about') {
          return NavigationDecision.navigate;
        }
        if (request.isMainFrame) {
          unawaited(
            launchUrl(
              uri,
              mode: LaunchMode.externalApplication,
            ).then((_) {}, onError: (Object e) => debugPrint('$e')),
          );
        }
        return NavigationDecision.prevent;
      },
    ),
  );
  await host.allow(web);
  return web;
}
