import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'autopilot.dart';
import 'chats.dart';
import 'meta_hub.dart';
import 'models.dart';
import 'platform/device.dart';
import 'store.dart';
import 'wa_hub.dart';
import 'words.dart';

/// What the watch remembers on this phone.
class WatchMemory {
  WatchMemory([this.name = 'reply_watch']);
  final String name;

  Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/$name.json');

  Future<Map<String, dynamic>?> read() async {
    final file = await _file;
    if (!await file.exists()) return null;
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> write(Map<String, dynamic> all) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    final part = File('${file.path}.part');
    await part.writeAsString(jsonEncode(all));
    await part.rename(file.path);
  }
}

/// Tells the user when a customer they are after writes back.
class ReplyWatch extends ChangeNotifier {
  ReplyWatch(
    this.crm,
    this.hub,
    this.meta, {
    WatchMemory? memory,
    this.glance = const Duration(seconds: 3),
  }) : _memory = memory ?? WatchMemory();

  static const _native = MethodChannel('sales_crm/native');

  /// What the user can choose to hear about.
  static const choices = [
    Status.lead,
    Status.qualified,
    Status.negotiation,
    Status.meeting,
    Status.closed,
  ];

  final Crm crm;
  final WhatsAppHub hub;
  final MetaHub meta;
  final WatchMemory _memory;

  /// With the app open, a chat that is on screen is read within this time.
  final Duration glance;

  /// Whether the phone keeps the app listening while it is closed.
  bool on = false;

  /// Whether the user was asked about that.
  bool asked = false;
  Set<Status> statuses = {Status.qualified, Status.negotiation, Status.meeting};

  /// Nothing older than the first run counts as news.
  int _since = 0;

  /// The newest message told of, or not worth telling, by chat.
  final _seen = <String, int>{};
  final _shown = <String, String>{};
  final _glancing = <String>{};
  bool _started = false;
  bool _queued = false;
  bool _wasLoaded = false;
  bool _disposed = false;
  late Future<void> _saving = Future.value();

  Future<void> start({required bool Function() signedIn}) async {
    try {
      final kept = await _memory.read();
      if (kept != null) {
        on = kept['on'] == true;
        asked = kept['asked'] == true;
        final names = (kept['statuses'] as List).toSet();
        statuses = {
          for (final s in choices)
            if (names.contains(s.name)) s,
        };
        _since = kept['since'] as int;
        _seen.addAll((kept['seen'] as Map).cast<String, int>());
      }
    } catch (e) {
      debugPrint('Watch: $e');
    }
    if (_disposed) return;
    if (_since == 0) {
      _since = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      _save();
    }
    _started = true;
    notifyListeners();
    crm.addListener(_follow);
    hub.addListener(_look);
    meta.addListener(_look);
    _follow();
    if (!on || !hub.supported) return;
    if (!signedIn()) return _keep(false);
    // With a page of the app open, that one loads everything.
    await Future<void>.delayed(const Duration(seconds: 8));
    await _load();
  }

  /// From the phone's alarm, every now and then: a connection that fell asleep
  /// with the phone wakes up, and what came meanwhile is noticed.
  Future<void> look() async {
    if (!_started) return;
    await _load();
    if (!crm.loaded) return;
    await Future.wait([hub.resume(), meta.lookAll()]);
  }

  Future<void> _load() async {
    if (crm.loaded || !on) return;
    try {
      await crm.load();
    } catch (e) {
      // The next alarm tries again.
      debugPrint('Watch: $e');
    }
  }

  Future<void> turn(bool value) async {
    on = value;
    asked = true;
    _save();
    notifyListeners();
    await _keep(value);
    _hold();
    if (value) {
      await crm.reminders.askPermission();
      await Autopilot.allowBackground();
    }
  }

  void notNow() {
    asked = true;
    _save();
    notifyListeners();
  }

  void choose(Status s, bool wanted) {
    statuses = wanted ? {...statuses, s} : ({...statuses}..remove(s));
    _save();
    notifyListeners();
  }

  void _save() {
    final all = {
      'on': on,
      'asked': asked,
      'statuses': [for (final s in statuses) s.name],
      'since': _since,
      'seen': {..._seen},
    };
    _saving = _saving
        .then((_) => _memory.write(all))
        .catchError((Object e) => debugPrint('Watch: $e'));
  }

  Future<void> _keep(bool value) async {
    if (!hub.supported || onDesktop) return;
    try {
      await _native.invokeMethod<void>('watch', value);
    } catch (e) {
      debugPrint('Watch: $e');
    }
  }

  /// The service ends when the user signs out, and is there again after.
  void _follow() {
    if (crm.loaded != _wasLoaded) {
      _wasLoaded = crm.loaded;
      if (on) _keep(crm.loaded);
    }
    _look();
  }

  bool _held = false;

  /// While all chats are got for the first time the phone stays awake for it.
  void _hold() {
    final hold = on && hub.loadingAll.isNotEmpty;
    if (hold == _held || !hub.supported || onDesktop) return;
    _held = hold;
    _native
        .invokeMethod<void>('hold', hold)
        .catchError((Object e) => debugPrint('Watch: $e'))
        .ignore();
  }

  void _look() {
    _hold();
    if (_queued || _disposed) return;
    _queued = true;
    // Many changes come at once.
    scheduleMicrotask(() {
      _queued = false;
      if (!_disposed && crm.loaded) _scan();
    });
  }

  void _scan() {
    for (final s in hub.sessions) {
      for (final chat in s.chats.values.toList()) {
        _check(
          '${s.accountId}|${chat.id}',
          chat,
          (c) =>
              c.accountId == s.accountId && c.waId == chat.id ||
              chat.phone != null && c.phone == chat.phone,
          () => s.chats[chat.id],
        );
      }
    }
    for (final s in meta.sessions) {
      for (final chat in s.chats.values.toList()) {
        _check(
          '${s.page.id}|${chat.id}',
          chat,
          (c) => c.metaPage == s.page.id && c.metaId == chat.id,
          () => s.chats[chat.id],
        );
      }
    }
  }

  static bool get _onScreen =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _check(
    String key,
    Chat chat,
    bool Function(Contact c) isTheirs,
    Chat? Function() now, {
    bool glanced = false,
  }) {
    if (chat.unread == 0) {
      // Read, here or on another device.
      if (_shown.remove(key) case final id?) {
        crm.reminders.replySeen(id).ignore();
      }
      return;
    }
    final at = chat.time.millisecondsSinceEpoch ~/ 1000;
    if (!chat.waiting || at <= (_seen[key] ?? _since)) return;
    final contact = crm.contacts.where(isTheirs).firstOrNull;
    // One who just wrote for the first time is about to be added.
    if (contact == null) return;
    final wanted = statuses.contains(contact.status);
    if (wanted && _onScreen && !glanced) {
      if (!_glancing.add(key)) return;
      Timer(glance, () {
        _glancing.remove(key);
        final later = now();
        if (_disposed || !crm.loaded || later == null) return;
        _check(key, later, isTheirs, now, glanced: true);
      });
      return;
    }
    _seen[key] = at;
    _save();
    if (!wanted) return;
    _shown[key] = contact.id;
    crm.reminders
        .reply(
          contact,
          tr(
            'رد جديد من ${contact.shownName}',
            'New reply from ${contact.shownName}',
          ),
          tr(
            '${contact.status.label} · ${chat.preview ?? 'بعتلك رسالة'}',
            '${contact.status.label} · ${chat.preview ?? 'Sent you a message'}',
          ),
        )
        .ignore();
  }

  @override
  void dispose() {
    _disposed = true;
    crm.removeListener(_follow);
    hub.removeListener(_look);
    meta.removeListener(_look);
    super.dispose();
  }
}
