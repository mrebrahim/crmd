import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'models.dart';
import 'store.dart';
import 'text_utils.dart';
import 'whatsapp_page.dart';

DateTime _time(Object? seconds) => DateTime.fromMillisecondsSinceEpoch(
  ((seconds as num?) ?? 0).toInt() * 1000,
);

/// A one-to-one WhatsApp chat, as shown in a list.
class WaChat {
  WaChat.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      phone = switch (m['phone']) {
        final String p => normalizePhone('+$p'),
        _ => null,
      },
      name = switch ((m['name'] as String?)?.trim()) {
        '' => null,
        final name => name,
      },
      time = _time(m['t']),
      unread = (m['unread'] as num?)?.toInt() ?? 0,
      preview = switch (m['last']) {
        final Map<String, dynamic> l =>
          '${l['fromMe'] == true ? 'انت: ' : ''}'
              '${l['text'] ?? WaKind.of(l['kind']).label}',
        _ => null,
      };

  final String id;
  final String? phone;
  final String? name;
  final DateTime time;
  final int unread;
  final String? preview;
}

enum WaKind {
  chat(''),
  image('📷 صورة'),
  video('🎬 فيديو'),
  ptt('🎤 فويس'),
  audio('🎵 صوت'),
  document('📄 ملف'),
  sticker('ستيكر'),
  location('📍 مكان'),
  vcard('👤 جهة اتصال'),
  // ignore: constant_identifier_names
  multi_vcard('👤 جهات اتصال'),
  // ignore: constant_identifier_names
  call_log('📞 مكالمة واتساب'),
  revoked('🚫 رسالة اتمسحت'),
  other('رسالة تتفتح من الواتساب');

  const WaKind(this.label);
  final String label;

  static WaKind of(Object? name) => values.asNameMap()[name] ?? other;
}

class WaMessage {
  WaMessage.fromMap(Map<String, dynamic> m, {int? ack})
    : map = m,
      id = m['id'] as String,
      fromMe = m['fromMe'] == true,
      kind = WaKind.of(m['kind']),
      text = m['text'] as String?,
      time = _time(m['t']),
      ack = ack ?? (m['ack'] as num?)?.toInt() ?? 0;

  final Map<String, dynamic> map;
  final String id;
  final bool fromMe;
  final WaKind kind;
  final String? text;
  final DateTime time;

  /// 0 waiting, 1 sent, 2 delivered, 3 and up read.
  final int ack;
}

enum WaStatus { starting, needsLink, syncing, ready, failed }

/// One sales account's linked WhatsApp. The page lives in a web view that is
/// usually not on screen; this is the app's side of the conversation with it.
class WaSession extends ChangeNotifier {
  WaSession(this.accountId, {this.run});

  final String accountId;

  /// Runs JavaScript in the page.
  Future<void> Function(String script)? run;

  WebViewController? web;
  ChatState page = const ChatState();
  WaStatus status = WaStatus.starting;
  String? error;
  bool fullPage = false;

  final Map<String, WaChat> chats = {};
  final Map<String, List<WaMessage>> _messages = {};
  final _requests = <int, Completer<Object?>>{};
  final _played = StreamController<String>.broadcast();
  int _next = 0;

  /// Called with the chats that changed.
  void Function(List<WaChat> chats)? onChats;

  Stream<String> get played => _played.stream;
  List<WaMessage>? messages(String chatId) => _messages[chatId];

  WaChat? chatOf(Contact c) =>
      chats[c.waId] ??
      (c.phone == null
          ? null
          : chats.values.where((x) => x.phone == c.phone).firstOrNull);

  void receive(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    switch (m['type']) {
      case null:
        page = ChatState.parse(json);
        if (page.linked == false) status = WaStatus.needsLink;
        if (page.linked == true && status != WaStatus.ready) {
          status = WaStatus.syncing;
        }
      case 'ready':
        status = WaStatus.ready;
      case 'logout':
        status = WaStatus.needsLink;
        chats.clear();
        _messages.clear();
      case 'chats':
        final changed = [
          for (final c in m['chats'] as List)
            WaChat.fromMap(c as Map<String, dynamic>),
        ];
        for (final c in changed) {
          chats[c.id] = c;
        }
        onChats?.call(changed);
      case 'message':
        final list = _messages[m['chat']];
        if (list == null) return;
        final x = WaMessage.fromMap(m['message'] as Map<String, dynamic>);
        _messages[m['chat'] as String] = [
          ...list.where((y) => y.id != x.id),
          x,
        ];
      case 'ack':
        final ids = (m['ids'] as List).toSet();
        final ack = (m['ack'] as num?)?.toInt() ?? 0;
        for (final e in _messages.entries) {
          if (!e.value.any((x) => ids.contains(x.id))) continue;
          _messages[e.key] = [
            for (final x in e.value)
              ids.contains(x.id) ? WaMessage.fromMap(x.map, ack: ack) : x,
          ];
        }
      case 'played':
        _played.add(m['id'] as String);
        return;
      case 'reply':
        final waiting = _requests.remove(m['request']);
        if (m['error'] case final String e) {
          waiting?.completeError(WaFailure(e));
        } else {
          waiting?.complete(m['value']);
        }
        return;
      case 'error':
        debugPrint('WhatsApp: ${m['message']}');
        return;
    }
    notifyListeners();
  }

  Future<Object?> _ask(
    String action,
    Map<String, Object?> args, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (status != WaStatus.ready || run == null) {
      throw const WaFailure('not ready');
    }
    final id = _next++;
    final reply = Completer<Object?>();
    _requests[id] = reply;
    // jsonEncode leaves these two, which end a line in JavaScript.
    final json = jsonEncode(args)
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');
    try {
      await run!("__bridge.call($id, '$action', $json)");
      return await reply.future.timeout(timeout);
    } finally {
      _requests.remove(id);
    }
  }

  /// Loads the newest messages of a chat and keeps them up to date.
  Future<void> open(String chatId, {int count = 40}) async {
    final list = await _ask('open', {'chat': chatId, 'count': count}) as List;
    _messages[chatId] = [
      for (final m in list) WaMessage.fromMap(m as Map<String, dynamic>),
    ]..sort((a, b) => a.time.compareTo(b.time));
    notifyListeners();
  }

  Future<void> markRead(String chatId) => _ask('read', {'chat': chatId});

  Future<void> send(String chatId, String text) =>
      _ask('send', {'chat': chatId, 'text': text});

  /// The file goes into the page in pieces: one huge script would stall it.
  Future<void> sendFile(
    String chatId, {
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    const size = 384 * 1024; // divisible by 3, so the pieces join up
    final upload = _next;
    for (var i = 0; i < bytes.length; i += size) {
      final end = i + size < bytes.length ? i + size : bytes.length;
      await _ask('part', {
        'upload': upload,
        'data': base64Encode(Uint8List.sublistView(bytes, i, end)),
      });
    }
    await _ask('file', {
      'chat': chatId,
      'upload': upload,
      'name': name,
      'mime': mime,
    }, timeout: const Duration(minutes: 5));
  }

  Future<Uint8List> image(String messageId) async =>
      base64Decode(await _ask('image', {'id': messageId}) as String);

  Future<void> play(String messageId) => _ask('play', {'id': messageId});
  Future<void> stop() => _ask('stop', {});

  void setStatus(WaStatus value, [String? message]) {
    status = value;
    error = message;
    notifyListeners();
  }
}

class WaFailure implements Exception {
  const WaFailure(this.message);
  final String message;

  @override
  String toString() => 'WhatsApp: $message';
}

/// JavaScript: whether this page belongs to a linked account. The chat list is
/// the sure sign; the stored id tells it earlier, when the page opened linked.
const linkedPage =
    "document.getElementById('side') || (!window.__crmLinking && "
    "(localStorage.getItem('last-wid-md') || localStorage.getItem('last-wid')))";

/// Keeps every account's session running and feeds the customers from them.
class WhatsAppHub extends ChangeNotifier {
  WhatsAppHub(this.crm, {bool? supported})
    : supported =
          supported ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    crm.addListener(_follow);
  }

  static const _native = MethodChannel('sales_crm/native');

  final Crm crm;
  final Map<String, WaSession> _sessions = {};

  final bool supported;
  bool _starting = false;

  List<WaSession> get sessions => _sessions.values.toList();
  WaSession? session(String? accountId) => _sessions[accountId];

  void add(WaSession session) {
    _sessions[session.accountId] = session;
    session.onChats = (_) => _import(session);
    session.addListener(notifyListeners);
  }

  /// The session and chat to talk to [contact] in, own account first.
  ({WaSession session, String chatId, WaChat? chat})? chatWith(
    Contact contact,
  ) {
    final own = _sessions[contact.accountId];
    for (final s in [?own, ..._sessions.values]) {
      if (s.chatOf(contact) case final chat?) {
        return (session: s, chatId: chat.id, chat: chat);
      }
    }
    final s = own ?? _sessions.values.firstOrNull;
    if (s == null) return null;
    final id = s == own && contact.waId != null
        ? contact.waId
        : contact.phone == null
        ? null
        : '${contact.phone}@c.us';
    return id == null ? null : (session: s, chatId: id, chat: null);
  }

  /// Offers every chat each time, so nothing a failed save missed gets lost.
  Future<void> _import(WaSession session) async {
    try {
      await crm.importChats(session.accountId, session.chats.values.toList());
    } catch (e) {
      debugPrint('Import: $e');
      Timer(const Duration(seconds: 30), () async {
        if (_sessions[session.accountId] != session) return;
        // Another phone may have added them meanwhile.
        await crm.load().catchError((Object e) => debugPrint('$e'));
        await _import(session);
      });
    }
  }

  /// Sessions follow the accounts, and end when the user signs out.
  void _follow() {
    if (!crm.loaded) {
      if (_sessions.isNotEmpty) _stop(sessions);
      return;
    }
    final gone = sessions.where((s) => crm.account(s.accountId) == null);
    if (gone.isNotEmpty) _stop(gone.toList());
    if (crm.accounts.any((a) => !_sessions.containsKey(a.id))) start();
  }

  /// Tries again whatever failed, for example because there was no internet.
  Future<void> resume() async {
    for (final s in sessions) {
      if (s.status == WaStatus.failed) await _boot(s);
    }
  }

  /// Starts what is not running yet, one after the other: each page is heavy.
  Future<void> start() async {
    if (!supported || _starting) return;
    _starting = true;
    try {
      while (true) {
        final next = crm.accounts
            .where((a) => !_sessions.containsKey(a.id))
            .firstOrNull;
        if (next == null) return;
        final session = WaSession(next.id);
        add(session);
        await _boot(session);
      }
    } finally {
      _starting = false;
    }
  }

  void _stop(List<WaSession> ended) {
    for (final s in ended) {
      _sessions.remove(s.accountId);
      s.removeListener(notifyListeners);
      s.web?.loadRequest(Uri.parse('about:blank'));
    }
    notifyListeners();
  }

  Future<void> retry(WaSession s) => _boot(s);

  Future<void> reload(WaSession s) async {
    s.setStatus(WaStatus.starting);
    await s.web?.reload();
  }

  Future<void> toggleFullPage(WaSession s) async {
    final web = s.web;
    if (web == null) return;
    s.fullPage = !s.fullPage;
    await (web.platform as AndroidWebViewController).setUseWideViewPort(
      s.fullPage,
    );
    await reload(s);
  }

  Future<void> _boot(WaSession s) async {
    s.setStatus(WaStatus.starting);
    try {
      final web = await _create(s);
      s.web = web;
      s.run = web.runJavaScript;
      await web.loadRequest(Uri.https('web.whatsapp.com', '/'));
    } on PlatformException catch (e) {
      debugPrint('$e');
      s.setStatus(
        WaStatus.failed,
        e.message == 'outdated'
            ? 'حدّث "Android System WebView" و Chrome من جوجل بلاي وجرب تاني'
            : 'مقدرتش أفتح الواتساب. جرب تاني',
      );
    }
  }

  Future<WebViewController> _create(WaSession s) async {
    final web = WebViewController();
    final android = web.platform as AndroidWebViewController;
    // Has to come first: a used web view cannot change its profile.
    await _native.invokeMethod<void>('prepareWebView', {
      'id': android.webViewIdentifier,
      'profile': 'account-${s.accountId}',
    });
    final library = await rootBundle.loadString(
      'assets/whatsapp/wa-js-4.8.6.js',
    );
    final bridge = await rootBundle.loadString('assets/whatsapp/bridge.js');

    Future<void> inject() async {
      try {
        await web.runJavaScript(
          'window.__crmFull = ${s.fullPage};$whatsAppScript',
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
            s.setStatus(WaStatus.failed, 'مفيش اتصال. اتأكد من النت وجرب تاني');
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
    await android.setMediaPlaybackRequiresUserGesture(false);
    await android.setOnShowFileSelector((params) async {
      final files = params.mode == FileSelectorMode.openMultiple
          ? await FilePicker.pickFiles()
          : [?await FilePicker.pickFile()];
      return [for (final f in files) f.uri.toString()];
    });
    return web;
  }
}
