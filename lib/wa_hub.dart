import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'chat_cache.dart';
import 'chats.dart';
import 'models.dart';
import 'store.dart';
import 'whatsapp_page.dart';

/// One sales account's linked WhatsApp. The page lives in a web view that is
/// usually not on screen; this is the app's side of the conversation with it.
class WaSession extends ChatSession {
  WaSession(this.accountId, {this.run, this.cache});

  final ChatCache? cache;

  /// Called when the page did not answer in time.
  void Function()? onSilent;

  final String accountId;

  /// Runs JavaScript in the page.
  Future<void> Function(String script)? run;

  WebViewController? web;
  ChatState page = const ChatState();
  bool fullPage = false;

  /// When the page was last started, and how many seconds later it got where.
  DateTime started = DateTime.now();
  final marks = <String, int>{};
  void mark(String name) => marks.putIfAbsent(
    name,
    () => DateTime.now().difference(started).inSeconds,
  );

  /// Whether the page is connected to WhatsApp just now.
  bool online = true;

  /// Whether all its chats were got once. Until then the app shows how far
  /// that is: [done] of [total], and before that how much of its messages the
  /// phone has handed over, in [percent].
  bool prepared = true;
  bool linkedBefore = false;
  int total = 0;
  int done = 0;
  int? percent;

  /// Most chats came without their messages; linking again is what helps.
  /// [report] says how it went, for a screenshot.
  bool lacking = false;
  int missing = 0;
  String report = '';
  void accept() {
    lacking = false;
    notifyListeners();
  }

  bool _relinking = false;

  /// Unlinks this WhatsApp, to be linked anew. What was kept stays.
  Future<void> relink() async {
    _relinking = true;
    lacking = false;
    await _ask('relink', {});
  }

  /// Something to wait for, with a page that can bring it.
  bool get loadingAll =>
      !prepared &&
      switch (status) {
        LinkStatus.starting => linkedBefore,
        LinkStatus.syncing || LinkStatus.ready => true,
        _ => false,
      };

  Future<void> readKept() async {
    final cache = this.cache;
    if (cache == null) return;
    prepared = await cache.prepared();
    linkedBefore = (await cache.ids()).isNotEmpty;
  }

  /// Chats whose older messages the phone was asked for, and how that went.
  final asking = <String>{};
  final notes = <String, String>{};

  final _requests = <int, Completer<Object?>>{};
  int _next = 0;

  /// Called with the chats that changed.
  void Function(List<Chat> chats)? onChats;
  void Function()? onEnough;

  /// Starts the page again.
  Future<void> Function()? boot;

  Chat? chatOf(Contact c) =>
      chats[c.waId] ??
      (c.phone == null
          ? null
          : chats.values.where((x) => x.phone == c.phone).firstOrNull);

  void receive(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    switch (m['type']) {
      case null:
        page = ChatState.parse(json);
        if (page.linked != null) mark('l');
        if (page.linked == false) status = LinkStatus.needsLink;
        if (page.linked == true && status != LinkStatus.ready) {
          status = LinkStatus.syncing;
        }
      case 'ready':
        mark('r');
        status = LinkStatus.ready;
      case 'online':
        online = m['online'] == true;
        if (online) mark('c');
      case 'history':
        final chat = m['chat'] as String;
        m['asking'] == true ? asking.add(chat) : asking.remove(chat);
        // Without a note it has all that was asked for.
        if (m['note'] case final String note) {
          notes[chat] = note;
        } else {
          notes.remove(chat);
        }
      case 'prepare':
        total = (m['total'] as num).toInt();
        done = (m['done'] as num).toInt();
        percent = m['stage'] == 'transfer'
            ? (m['percent'] as num).toInt()
            : null;
      case 'enough':
        onEnough?.call();
        return;
      case 'prepared':
        prepared = true;
        percent = null;
        missing = (m['missing'] as num).toInt();
        final all = (m['total'] as num).toInt();
        report = m['note'] as String;
        lacking = m['partial'] != true && all >= 10 && missing * 2 > all;
        cache?.markPrepared().ignore();
      case 'logout':
        status = LinkStatus.needsLink;
        prepared = cache == null;
        linkedBefore = false;
        total = done = 0;
        percent = null;
        lacking = false;
        chats.clear();
        _behind.clear();
        _upTo.clear();
        history.clear();
        (_relinking ? cache?.markPrepared(false) : cache?.clear())?.ignore();
        _relinking = false;
      case 'chats':
        final changed = [
          for (final c in m['chats'] as List)
            Chat.fromMap(c as Map<String, dynamic>),
        ];
        for (final c in changed) {
          chats[c.id] = c;
        }
        onChats?.call(changed);
      case 'message':
        _add(m['chat'] as String, [m['message']]);
        return;
      case 'messages':
        _add(m['chat'] as String, m['messages'] as List);
        return;
      case 'ack':
        final ids = (m['ids'] as List).toSet();
        final ack = (m['ack'] as num?)?.toInt() ?? 0;
        for (final e in history.entries) {
          if (!e.value.any((x) => ids.contains(x.id))) continue;
          history[e.key] = [
            for (final x in e.value)
              ids.contains(x.id) ? Message.fromMap(x.map, ack: ack) : x,
          ];
        }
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
    if (status != LinkStatus.ready || run == null) {
      throw const WaFailure('not ready');
    }
    final id = _next++;
    final reply = Completer<Object?>();
    // An answer may come before anybody waits for it.
    reply.future.ignore();
    _requests[id] = reply;
    // jsonEncode leaves these two, which end a line in JavaScript.
    final json = jsonEncode(args)
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');
    try {
      await run!("__bridge.call($id, '$action', $json)");
      final value = await reply.future.timeout(timeout);
      silences = 0;
      return value;
    } on TimeoutException {
      silences++;
      onSilent?.call();
      rethrow;
    } finally {
      _requests.remove(id);
    }
  }

  @override
  ActivityType typeOf(String chatId) => ActivityType.whatsapp;

  @override
  Future<void> retry() async => boot?.call();

  @override
  Future<void> open(String chatId, {int count = 40}) => _open(chatId, count);

  Future<void> _open(String chatId, int count, {bool quick = false}) async {
    if (!quick) await restore(chatId);
    final list = await _ask('open', {
      'chat': chatId,
      'count': count,
      if (quick) 'quick': true,
    }, timeout: const Duration(seconds: 20));
    if (_merge(chatId, list as List)) notifyListeners();
  }

  void _add(String chatId, List<dynamic> list) {
    if (cache == null || history[chatId] != null) {
      if (_merge(chatId, list)) notifyListeners();
      return;
    }
    // What was kept comes first, or this would be written over it.
    restore(chatId).whenComplete(() {
      if (_merge(chatId, list)) notifyListeners();
    });
  }

  final _old = <String, List<Message>>{};
  final _joined = <String, ({List<Message>? now, List<Message> all})>{};

  bool hasOld(String chatId) => _old[chatId]?.isNotEmpty ?? false;

  /// Adds what the user exported from WhatsApp itself.
  Future<void> addOld(String chatId, List<Map<String, dynamic>> list) async {
    await cache?.writeOld(chatId, list);
    _old[chatId] = [for (final m in list) Message.fromMap(m)];
    _joined.remove(chatId);
    notifyListeners();
  }

  Future<void> _readOld(String chatId) async {
    if (cache == null || _old.containsKey(chatId)) return;
    var list = await cache!.readOld(chatId);
    // Kept before it was known what WhatsApp calls the chat.
    if (chats[chatId]?.phone case final phone? when list.isEmpty) {
      list = await cache!.readOld('$phone@c.us');
    }
    if (_old.containsKey(chatId)) return;
    _old[chatId] = [for (final m in list) Message.fromMap(m)];
    if (list.isNotEmpty) notifyListeners();
  }

  /// With what was exported, up to where the messages of the page begin.
  @override
  List<Message>? messages(String chatId) {
    final now = history[chatId];
    final old = _old[chatId];
    if (old == null || old.isEmpty) return now;
    if (now == null || now.isEmpty) return old;
    final known = _joined[chatId];
    if (known != null && identical(known.now, now)) return known.all;
    // An export knows the minute only.
    int minute(Message m) => m.time.millisecondsSinceEpoch ~/ 60000;
    final from = minute(now.first);
    final there = {
      for (final m in now.takeWhile((m) => minute(m) == from))
        '${m.fromMe} ${m.text?.trim()}',
    };
    final all = [
      for (final m in old)
        if (minute(m) < from ||
            minute(m) == from && !there.contains('${m.fromMe} ${m.text}'))
          m,
      ...now,
    ];
    _joined[chatId] = (now: now, all: all);
    return all;
  }

  /// Shows what was kept of a chat while the page is not there yet.
  Future<void> restore(String chatId) async {
    _readOld(chatId).ignore();
    if (cache == null || history[chatId] != null) return;
    final kept = await cache!.read(chatId);
    if (kept == null || kept.isEmpty) return;
    if (_merge(chatId, kept, newer: false)) notifyListeners();
  }

  /// Adds to what is there: a message that came meanwhile stays. Whether
  /// anything changed.
  bool _merge(String chatId, List<dynamic> list, {bool newer = true}) {
    final before = history[chatId];
    final old = {for (final m in before ?? const <Message>[]) m.id: m};
    final got = {
      for (final m in list.cast<Map<String, dynamic>>())
        m['id'] as String: Message.fromMap(m),
    };
    final merged = (newer ? {...old, ...got} : {...got, ...old}).values
        .toList();
    mergeSort(merged, compare: (a, b) => a.time.compareTo(b.time));
    if (before != null &&
        listEquals(before.map(_print).toList(), merged.map(_print).toList())) {
      return false;
    }
    history[chatId] = merged;
    _keep(chatId);
    return true;
  }

  final _unsaved = <String>{};
  Timer? _saving;

  void _keep(String chatId) {
    if (cache == null) return;
    _unsaved.add(chatId);
    _saving ??= Timer(const Duration(seconds: 1), () {
      _saving = null;
      for (final id in _unsaved) {
        final list = history[id];
        if (list == null) continue;
        cache!.write(id, [
          for (final m in list.skip(list.length > 100 ? list.length - 100 : 0))
            {...m.map, 'ack': m.ack},
        ]).ignore();
      }
      _unsaved.clear();
    });
  }

  static String _print(Message m) =>
      '${m.id} ${m.kind.name} ${m.ack} ${m.text}';

  /// Looks for anything the page did not announce.
  Future<void> refresh(String chatId) => _open(chatId, 30, quick: true);

  /// The page starts over: nothing it was asked will be answered.
  void forget() {
    started = DateTime.now();
    marks.clear();
    _catching?.cancel();
    _catching = null;
    asking.clear();
    for (final r in _requests.values.toList()) {
      if (!r.isCompleted) r.completeError(const WaFailure('add: restarted'));
    }
    _requests.clear();
  }

  Future<void> wake() => _ask('wake', {});

  /// How many requests in a row got no answer.
  int silences = 0;

  /// Whether the page answers at all.
  Future<bool> alive() async {
    final id = _next++;
    final reply = _requests[id] = Completer<Object?>();
    try {
      await run!("__bridge.call($id, 'ping', {})");
      await reply.future.timeout(const Duration(seconds: 8));
      return true;
    } catch (_) {
      return false;
    } finally {
      _requests.remove(id);
    }
  }

  @override
  Future<void> markRead(String chatId) => _ask('read', {'chat': chatId});

  @override
  Future<void> send(String chatId, String text, {bool confirmed = false}) =>
      _ask('send', {
        'chat': chatId,
        'text': text,
        if (confirmed) 'confirmed': true,
      });

  /// The file goes into the page in pieces: one huge script would stall it.
  @override
  Future<void> sendFile(
    String chatId, {
    required String name,
    required String mime,
    required Uint8List bytes,
    bool voice = false,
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
      'voice': voice,
    }, timeout: const Duration(minutes: 5));
  }

  @override
  Future<Uint8List> media(Message message) async =>
      base64Decode(await _ask('media', {'id': message.id}) as String);

  /// Hands over the video or document in [message] piece by piece. A long one
  /// takes a while to come from WhatsApp first.
  Future<String?> download(
    Message message,
    Future<void> Function(Uint8List piece) take, {
    void Function(double done)? onProgress,
  }) async {
    const size = 768 * 1024;
    // The chat may be on screen before the page is there.
    for (var i = 0; i < 60 && status == LinkStatus.starting; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final about = await _ask('fetch', {
      'id': message.id,
    }, timeout: const Duration(minutes: 5)) as Map<String, dynamic>;
    final all = (about['size'] as num).toInt();
    if (all == 0) throw const WaFailure('media: empty');
    try {
      for (var from = 0; from < all; from += size) {
        final to = from + size < all ? from + size : all;
        await take(
          base64Decode(
            await _ask('piece', {'id': message.id, 'from': from, 'to': to})
                as String,
          ),
        );
        onProgress?.call(to / all);
      }
    } finally {
      _ask('drop', {'id': message.id}).ignore();
    }
    return about['mime'] as String?;
  }

  /// What the customer wrote about themselves in WhatsApp.
  Future<Map<String, dynamic>> profile(String chatId) async =>
      await _ask('profile', {'chat': chatId}) as Map<String, dynamic>;

  /// What is on the phone of a chat, opened or not.
  Future<List<Message>> known(String chatId) async =>
      messages(chatId) ??
      [
        for (final m in await cache?.read(chatId) ?? const [])
          Message.fromMap(m),
      ];

  /// Has the page get all chats, these first. [gently] while the user works.
  Future<void> prepare(List<String> first, {required bool gently}) async =>
      _ask('prepare', {
        'first': first,
        'have': await cache?.ids() ?? <String>[],
        'gentle': gently,
      });

  final _behind = <String, Chat>{};
  final _upTo = <String, DateTime>{};
  Timer? _catching;

  /// Gets what is new in chats that moved on, so that it is there before the
  /// chat is opened, with the app on screen or not.
  void catchUp(List<Chat> changed) {
    if (cache == null || !prepared) return;
    for (final c in changed) {
      if (_upTo[c.id]?.isBefore(c.time) ?? true) _behind[c.id] = c;
    }
    if (_behind.isEmpty) return;
    _catching ??= Timer(const Duration(seconds: 5), () async {
      _catching = null;
      final all = _behind.values.toList()
        ..sort((a, b) => b.time.compareTo(a.time));
      _behind.clear();
      final late = <String>[];
      for (final c in all.take(60)) {
        _upTo[c.id] = c.time;
        final last = history[c.id]?.lastOrNull?.time.millisecondsSinceEpoch;
        final kept =
            last ??
            (((await cache!.read(c.id))?.lastOrNull?['t'] as num?)?.toInt() ??
                    0) *
                1000;
        // The page's times are whole seconds, and a call or such is no message.
        if (c.time.millisecondsSinceEpoch - kept > 1000) late.add(c.id);
      }
      if (late.isEmpty || status != LinkStatus.ready) return;
      prefer(
        late,
        asking: false,
      ).catchError((Object e) => debugPrint('Catch up: $e')).ignore();
    });
  }

  /// Has the page get these chats before all others. Those there is nothing of
  /// are asked of the phone too, unless not [asking] it.
  Future<void> prefer(List<String> ids, {bool asking = true}) async {
    final chats = [
      for (final id in ids)
        (id: id, bare: asking && ((await cache?.read(id))?.length ?? 0) < 2),
    ];
    await _ask('prefer', {
      'chats': [
        // Those that would open empty first.
        for (final bare in [true, false])
          for (final c in chats)
            if (c.bare == bare) {'chat': c.id, 'bare': bare},
      ],
    });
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
/// The library without its request to follow who is typing in every chat, which
/// it sends for all of them at once as the page connects.
String lighter(String library) =>
    library.replaceFirst('o.ChatStore.map(e=>e.presence.subscribe())', '[]');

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

  /// Pages on screen in the WhatsApp tab. The others are kept behind the app:
  /// a page that is nowhere has no size and draws nothing, and WhatsApp then
  /// takes minutes to start.
  final _shown = <WebViewController>{};
  List<WebViewController> get behind => [
    for (final s in _sessions.values)
      if (s.web case final web? when !_shown.contains(web)) web,
  ];
  void show(WebViewController web, bool on) {
    if (on ? _shown.add(web) : _shown.remove(web)) notifyListeners();
  }

  bool _starting = false;

  List<WaSession> get sessions => _sessions.values.toList();
  WaSession? session(String? accountId) => _sessions[accountId];

  /// Keeps the screen on, without which the pages stop working.
  void keepAwake(bool on) {
    if (supported) _native.invokeMethod<void>('keepAwake', on).ignore();
  }

  void add(WaSession session) {
    _sessions[session.accountId] = session;
    session.onEnough = () => _enough(session);
    session.onChats = (changed) {
      _import(session);
      session.catchUp(changed);
    };
    session.boot = () => _boot(session);
    session.onSilent = () => _revive(session);
    session.addListener(notifyListeners);
    session.addListener(() => _prefer(session));
  }

  /// The session and chat to talk to [contact] in, own account first.
  ChatLink? chatWith(Contact contact) {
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
    final gone = sessions.where(
      (s) => crm.account(s.accountId) == null || !crm.isLive(s.accountId),
    );
    if (gone.isNotEmpty) _stop(gone.toList());
    if (crm.accounts.any(_missing)) start();
    sessions.forEach(_prefer);
  }

  final _preferred = <WaSession, Set<String>>{};

  /// The user did not want to wait for all chats; they come meanwhile.
  bool get skipped => _skipped;
  bool _skipped = false;
  void skip(bool value) {
    _skipped = value;
    for (final s in sessions) {
      if (s.loadingAll && s.status == LinkStatus.ready) _prepare(s);
    }
    notifyListeners();
  }

  /// Those still getting all their chats.
  List<WaSession> get loadingAll => [
    for (final s in sessions)
      if (s.loadingAll) s,
  ];

  /// The chats that matter are there: the rest comes while the user works.
  void _enough(WaSession s) {
    _ahead.add(s);
    if (!_skipped && loadingAll.every(_ahead.contains)) skip(true);
  }

  final _ahead = <WaSession>{};

  bool _linkAsked = false;

  /// Has the home page show where WhatsApp gets linked.
  void askLink() {
    _linkAsked = true;
    notifyListeners();
  }

  bool takeLinkAsk() {
    final asked = _linkAsked;
    _linkAsked = false;
    return asked;
  }

  /// Those whose chats came without their messages.
  WaSession? get lacking => sessions.where((s) => s.lacking).firstOrNull;

  Future<void> relink(WaSession s) async {
    await s.relink();
    // The page goes to its linking screen by itself, unless it is stuck.
    Timer(const Duration(seconds: 12), () {
      if (_sessions.containsValue(s) && s.page.linked != false) reload(s);
    });
  }

  void _prepare(WaSession s, [List<String> first = const []]) => s
      .prepare(first, gently: _skipped)
      .catchError((Object e) => debugPrint('Prepare: $e'))
      .ignore();

  /// The customers being followed open at once, however long ago they wrote.
  void _prefer(WaSession s) {
    if (s.status != LinkStatus.ready) {
      _preferred.remove(s);
      return;
    }
    if (!crm.loaded || s.chats.isEmpty) return;
    final fresh = !_preferred.containsKey(s);
    final due = {for (final f in crm.followUps) f.contactId};
    final theirs =
        crm.contacts
            .where(
              (c) =>
                  c.accountId == s.accountId &&
                  (c.status.isOpen ||
                      c.status == Status.closed ||
                      due.contains(c.id)),
            )
            .toList()
          ..sort((a, b) {
            int rank(Contact c) => due.contains(c.id)
                ? 0
                : c.status.isOpen
                ? 1
                : 2;
            return rank(a).compareTo(rank(b));
          });
    final sent = _preferred.putIfAbsent(s, () => {});
    final ids = [
      for (final c in theirs.take(80))
        if (s.chatOf(c)?.id ?? c.waId case final id? when sent.add(id)) id,
    ];
    if (fresh && !s.prepared) return _prepare(s, ids);
    if (ids.isEmpty) return;
    s.prefer(ids).catchError((Object e) => debugPrint('Prefer: $e'));
  }

  bool _missing(Account a) => crm.isLive(a.id) && !_sessions.containsKey(a.id);

  /// Tries again whatever failed, for example because there was no internet.
  Future<void> resume() async {
    for (final s in sessions) {
      if (s.status == LinkStatus.failed) await _boot(s);
      if (s.status == LinkStatus.ready) {
        s.wake().catchError((Object e) => debugPrint('$e')).ignore();
      }
    }
  }

  /// Starts what is not running yet, one after the other: each page is heavy.
  Future<void> start() async {
    if (!supported || _starting) return;
    _starting = true;
    try {
      while (true) {
        final next = crm.accounts.where(_missing).firstOrNull;
        if (next == null) return;
        final session = WaSession(next.id, cache: ChatCache(next.id));
        await session.readKept();
        add(session);
        await _boot(session);
      }
    } finally {
      _starting = false;
    }
  }

  final _revived = <WaSession, DateTime>{};

  /// A page that got stuck starts over by itself. The chats stay on screen.
  Future<void> _revive(WaSession s) async {
    final last = _revived[s];
    if (last != null && DateTime.now().difference(last).inMinutes < 3) return;
    // Starting over would cut the transfer from the phone short.
    if (s.percent != null) return;
    if (s.silences < 2 && await s.alive()) return;
    if (s.status != LinkStatus.ready || !_sessions.containsValue(s)) return;
    _revived[s] = DateTime.now();
    s.silences = 0;
    await reload(s);
  }

  void _stop(List<WaSession> ended) {
    for (final s in ended) {
      _sessions.remove(s.accountId);
      _revived.remove(s);
      _ahead.remove(s);
      _preferred.remove(s);
      s.cache?.clear().ignore();
      s.cache?.clearOld().ignore();
      s.removeListener(notifyListeners);
      s.web?.loadRequest(Uri.parse('about:blank'));
    }
    notifyListeners();
  }

  Future<void> retry(WaSession s) => _boot(s);

  Future<void> reload(WaSession s) async {
    s.forget();
    s.setStatus(LinkStatus.starting);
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
    s.forget();
    s.setStatus(LinkStatus.starting);
    try {
      final web = await _create(s);
      s.web = web;
      s.run = web.runJavaScript;
      // Puts it behind the app, where it has a size to start with.
      notifyListeners();
      await web.loadRequest(Uri.https('web.whatsapp.com', '/'));
    } on PlatformException catch (e) {
      debugPrint('$e');
      s.setStatus(
        LinkStatus.failed,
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
    final library = lighter(
      await rootBundle.loadString('assets/whatsapp/wa-js-4.8.6.js'),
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
              'مفيش اتصال. اتأكد من النت وجرب تاني',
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
