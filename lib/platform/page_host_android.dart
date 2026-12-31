import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../words.dart';
import 'page_host.dart';

class AndroidPages extends PageHost {
  const AndroidPages();

  static const _native = MethodChannel('sales_crm/native');

  @override
  bool get narrow => true;

  static AndroidWebViewController _of(WebViewController web) =>
      web.platform as AndroidWebViewController;

  @override
  Future<WebViewController> create(String profile) async {
    final web = WebViewController();
    // Has to come first: a used web view cannot change its profile.
    await _native.invokeMethod<void>('prepareWebView', {
      'id': _of(web).webViewIdentifier,
      'profile': profile,
    });
    return web;
  }

  @override
  Future<void> allow(WebViewController web) async {
    await web.platform.setOnPlatformPermissionRequest((request) async {
      final voiceOnly = request.types.every(
        (t) => t == WebViewPermissionResourceType.microphone,
      );
      if (voiceOnly && await _native.invokeMethod<bool>('microphone') == true) {
        await request.grant();
      } else {
        await request.deny();
      }
    });
    await _of(web).setMediaPlaybackRequiresUserGesture(false);
    await _of(web).setOnShowFileSelector((params) async {
      final files = params.mode == FileSelectorMode.openMultiple
          ? await FilePicker.pickFiles()
          : [?await FilePicker.pickFile()];
      return [for (final f in files) f.uri.toString()];
    });
  }

  @override
  Future<void> setFullPage(WebViewController web, bool full) =>
      _of(web).setUseWideViewPort(full);

  @override
  Widget behind(WebViewController web) =>
      WebViewWidget(key: ObjectKey(web), controller: web);

  @override
  String failure(PlatformException e) => e.message == 'outdated'
      ? tr(
          'حدّث "Android System WebView" و Chrome من جوجل بلاي وجرب تاني',
          'Update "Android System WebView" and Chrome from Google Play, '
              'then try again',
        )
      : tr(
          'مقدرتش أفتح الواتساب. جرب تاني',
          "Couldn't open WhatsApp. Try again",
        );
}
