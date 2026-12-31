import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'chats.dart';
import 'models.dart';
import 'store.dart';
import 'wa_hub.dart';
import 'words.dart';

/// Meta's refusals, in words that say what to do about them.
String metaProblem(String code, String? message) => switch (code) {
  'token' => tr(
    'الربط مع ميتا انتهى أو التوكن غلط. اعمل توكن جديد واربط تاني',
    'The Meta connection expired or the token is wrong. Create a '
        'new token and connect again',
  ),
  'window' => tr(
    'فات أكتر من 24 ساعة على آخر رسالة من العميل، وميتا مش بتسمح بالرد من هنا',
    "It's been over 24 hours since the customer's last message, so "
        "Meta won't let you reply from here",
  ),
  'permission' => tr(
    'ميتا لسه مش سامحة لتطبيقك يكلم العملاء. لازم التطبيق يبقى Live '
        'وياخد موافقة pages_messaging'
        '${message == null ? '' : '\n$message'}',
    "Meta hasn't cleared your app to message customers yet. The "
        "app must be Live and approved for "
        "pages_messaging${message == null ? '' : '\n$message'}",
  ),
  'again' => tr(
    'ميتا مش بترد على الصفحة دي دلوقتي. هجرب تاني لوحدي',
    "Meta isn't responding for this page. We'll try again automatically",
  ),
  'plan' => tr(
    'ربط الصفحات متاح في Unlimited',
    'Connecting pages comes with Unlimited',
  ),
  'busy' => tr(
    'ميتا بتقول الطلبات كتير. هجرب تاني بعد شوية',
    "Meta says there are too many requests. We'll try again in a while",
  ),
  'unreachable' => tr(
    'العميل ده مش متاح ليه رسايل دلوقتي',
    "This customer can't get messages right now",
  ),
  _ => tr(
    'ميتا رجعت مشكلة${message == null ? '' : ': $message'}',
    'Meta reported a problem${message == null ? '' : ': $message'}',
  ),
};

/// One Page: its Messenger, and the Instagram that belongs to it. Everything
/// goes through the "meta" edge function, which alone holds the token.
class MetaSession extends ChatSession {
  MetaSession(this.crm, this.page);

  final Crm crm;
  MetaPage page;

  /// What Meta refused on the last look, by platform.
  Map<String, String> problems = {};
  DateTime? _pausedUntil;
  bool _looking = false;
  bool _deep = true;
  final _open = <String, int>{};

  Future<Map<String, dynamic>> _ask(
    String action, [
    Map<String, Object?> args = const {},
  ]) => crm.api.meta({'action': action, 'page': page.id, ...args});

  @override
  ActivityType typeOf(String chatId) => chatId.startsWith('instagram:')
      ? ActivityType.instagram
      : ActivityType.messenger;

  /// The Page's inbox at Meta, where replying always works.
  Uri inbox(String chatId) => Uri.https(
    'business.facebook.com',
    '/latest/inbox/all',
    {'asset_id': page.id},
  );

  /// Asks for what is new. Meta counts requests, so not too often.
  Future<void> look() async {
    if (_looking || (_pausedUntil?.isAfter(DateTime.now()) ?? false)) return;
    _looking = true;
    try {
      final answer = await _ask('chats', {'deep': _deep});
      problems = {
        for (final p in answer['problems'] as List)
          p['platform'] as String: metaProblem(
            p['code'] as String,
            p['message'] as String?,
          ),
      };
      final codes = {for (final p in answer['problems'] as List) p['code']};
      if (codes.contains('busy')) _pause();
      for (final c in answer['chats'] as List) {
        final chat = Chat.fromMap(c as Map<String, dynamic>);
        chats[chat.id] = chat;
      }
      final all = problems.length >= (page.instagram == null ? 1 : 2);
      setStatus(
        all ? LinkStatus.failed : LinkStatus.ready,
        problems.values.firstOrNull,
      );
      // Offers every chat each time, so nothing a failed save missed is lost.
      await crm.importMetaChats(page, chats.values.toList());
      if (problems.isEmpty) _deep = false;
    } on ChatFailure catch (e) {
      setStatus(LinkStatus.failed, e.message);
    } catch (e) {
      debugPrint('Meta: $e');
      if (status != LinkStatus.ready) {
        setStatus(
          LinkStatus.failed,
          tr(
            'مفيش اتصال. اتأكد من النت وجرب تاني',
            'No connection. Check your internet and try again',
          ),
        );
      }
    } finally {
      _looking = false;
    }
  }

  void _pause() =>
      _pausedUntil = DateTime.now().add(const Duration(minutes: 10));

  @override
  Future<void> retry() {
    _pausedUntil = null;
    return look();
  }

  @override
  Future<void> open(String chatId, {int count = 40}) async {
    _open[chatId] = count;
    final answer = await _ask('messages', {'chat': chatId, 'count': count});
    history[chatId] = [
      for (final m in answer['messages'] as List)
        Message.fromMap(m as Map<String, dynamic>),
    ]..sort((a, b) => a.time.compareTo(b.time));
    notifyListeners();
  }

  /// Fetches an open chat again.
  Future<void> refresh(String chatId) =>
      open(chatId, count: _open[chatId] ?? 40);

  @override
  Future<void> markRead(String chatId) async {
    await _ask('read', {'chat': chatId});
  }

  @override
  Future<void> send(
    String chatId,
    String text, {
    bool confirmed = false,
  }) async {
    await _ask('send', {'chat': chatId, 'text': text});
    // Meta takes a moment to list it.
    Timer(const Duration(seconds: 1), () => refresh(chatId).ignore());
  }

  @override
  Future<void> sendFile(
    String chatId, {
    required String name,
    required String mime,
    required Uint8List bytes,
    bool voice = false,
  }) async {
    if (bytes.length > 25 * 1024 * 1024) {
      throw ChatFailure(
        tr(
          'أقصى حجم للملف على ماسنجر وانستجرام 25 ميجا',
          'Files on Messenger and Instagram can be up to 25 MB',
        ),
      );
    }
    // Meta fetches the file itself, so it waits in the storage meanwhile.
    final path = await crm.api.upload(name, mime, bytes);
    try {
      await _ask('file', {
        'chat': chatId,
        'path': path,
        'name': name,
        'mime': mime,
      });
    } finally {
      crm.api.removeFiles([path]).ignore();
    }
    Timer(const Duration(seconds: 1), () => refresh(chatId).ignore());
  }

  @override
  Future<Uint8List> media(Message message) async {
    final uri = Uri.parse(message.url!);
    final data = await NetworkAssetBundle(uri).load(uri.toString());
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// Follows the linked Pages while the app is in front.
class MetaHub extends ChangeNotifier {
  MetaHub(this.crm, {this.every = const Duration(seconds: 45)}) {
    crm.addListener(_follow);
  }

  final Crm crm;
  final Duration every;
  final Map<String, MetaSession> _sessions = {};
  Timer? _timer;

  List<MetaSession> get sessions => _sessions.values.toList();

  void _follow() {
    final pages = {
      for (final p in crm.metaPages)
        if (p.active && crm.pro) p.id: p,
    };
    for (final id in _sessions.keys.toList()) {
      if (!pages.containsKey(id)) {
        _sessions.remove(id)!.removeListener(notifyListeners);
        notifyListeners();
      }
    }
    for (final p in pages.values) {
      if (_sessions[p.id] case final known?) {
        known.page = p;
      } else {
        final session = MetaSession(crm, p)..addListener(notifyListeners);
        _sessions[p.id] = session;
        // Not from inside the change that is being announced.
        Timer.run(session.look);
      }
    }
    if (_sessions.isEmpty) {
      pause();
    } else {
      _timer ??= Timer.periodic(every, (_) => lookAll());
    }
  }

  Future<void> lookAll() => Future.wait([for (final s in sessions) s.look()]);

  void pause() {
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    if (_sessions.isEmpty) return;
    lookAll();
    _timer ??= Timer.periodic(every, (_) => lookAll());
  }

  /// Links the Pages behind [token] and returns how many there are.
  Future<int> connect(String token) async {
    final answer = await crm.api.meta({'action': 'connect', 'token': token});
    await crm.loadMetaPages();
    for (final s in sessions) {
      unawaited(s.retry());
    }
    return answer['pages'] as int;
  }

  ChatLink? chatWith(Contact contact) {
    final session = _sessions[contact.metaPage];
    final id = contact.metaId;
    if (session == null || id == null) return null;
    return (session: session, chatId: id, chat: session.chats[id]);
  }
}

/// Every way to talk to [contact] from here, the livelier one first.
List<ChatLink> chatsWith(WhatsAppHub whatsApp, MetaHub meta, Contact contact) {
  final links = [?whatsApp.chatWith(contact), ?meta.chatWith(contact)];
  final never = DateTime(0);
  return links..sort((a, b) {
    int rank(ChatLink l) => l.session is MetaSession || l.chat != null ? 0 : 1;
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return (b.chat?.time ?? never).compareTo(a.chat?.time ?? never);
  });
}
