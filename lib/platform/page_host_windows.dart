import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_win_floating/webview_win_floating.dart';

import '../words.dart';
import 'page_host.dart';

/// Edge's WebView2. Its window floats above everything Flutter draws, so a page
/// is either all there is in its place, or it is outside the window.
class WindowsPages extends PageHost {
  const WindowsPages();

  @override
  bool get narrow => false;

  @override
  Future<WebViewController> create(String profile) async {
    // Not the roaming folder: this belongs to one computer.
    final folder = await getApplicationCacheDirectory();
    final web = WebViewController.fromPlatformCreationParams(
      WindowsWebViewControllerCreationParams(
        userDataFolder: '${folder.path}\\pages',
        profileName: profile,
        // A suspended page hears of no new message.
        suspendDuringDeactive: false,
      ),
    );
    // Creation goes on by itself; this is the first to hear that it failed.
    await web.setJavaScriptMode(JavaScriptMode.unrestricted);
    return web;
  }

  @override
  Future<void> allow(WebViewController web) =>
      web.platform.setOnPlatformPermissionRequest((request) {
        final only = (request as WinWebViewPermissionRequest).kind;
        if (only == WinWebViewPermissionResourceType.microphone) {
          request.grant();
        } else {
          request.deny();
        }
      });

  @override
  Future<void> setFullPage(WebViewController web, bool full) async {}

  @override
  Widget behind(WebViewController web) => Positioned(
    key: ObjectKey(web),
    left: -5000,
    top: 0,
    width: 1100,
    height: 760,
    child: WebViewWidget(controller: web),
  );

  @override
  String failure(PlatformException e) => tr(
    'مقدرتش أفتح صفحة الواتساب. ثبّت البرنامج من جديد من ملف التثبيت، '
        'وهو هيثبّت الجزء الناقص من ويندوز.',
    "Couldn't open the WhatsApp page. Run the installer again and "
        "it will add the missing Windows part.",
  );
}
