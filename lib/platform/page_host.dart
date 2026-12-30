import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'page_host_android.dart';
import 'page_host_windows.dart';

/// What the app needs of the system it runs on to keep a WhatsApp page. The
/// rest of the app never learns which one it is.
abstract class PageHost {
  const PageHost();

  /// Null where WhatsApp cannot run.
  static final PageHost? current = kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => const AndroidPages(),
          TargetPlatform.windows => const WindowsPages(),
          _ => null,
        };

  /// Whether the page has to be fitted to a phone's screen.
  bool get narrow;

  /// A new page, with cookies and storage of its own that outlive the app.
  Future<WebViewController> create(String profile);

  /// The microphone, files and sound, for a page made by [create].
  Future<void> allow(WebViewController web);

  /// Between the phone's layout and WhatsApp's own.
  Future<void> setFullPage(WebViewController web, bool full);

  /// Keeps a page running with a size of its own, out of sight and reach.
  Widget behind(WebViewController web);

  /// What to tell the user when [create] failed.
  String failure(PlatformException e);
}
