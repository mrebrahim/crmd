import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'broadcaster.dart' show nameSlot;
import 'chats.dart';
import 'device_files.dart';
import 'models.dart';
import 'platform/device.dart';
import 'store.dart';
import 'wa_hub.dart';

/// Sends the follow-ups that go out by themselves. While the app is open it
/// does so on its own; when it is not, the phone wakes it shortly before.
class Autopilot {
  Autopilot(
    this.crm,
    this.hub, {
    this.pause = const Duration(seconds: 15),
    this.patience = const Duration(minutes: 6),
    this.look = const Duration(seconds: 2),
  }) {
    crm.addListener(_plan);
  }

  static const _native = MethodChannel('sales_crm/native');

  /// One that is later than this no longer goes out unasked: a message meant
  /// for the evening should not arrive in the middle of the night.
  static const late = Duration(hours: 2);

  final Crm crm;
  final WhatsAppHub hub;

  /// Between two messages, as somebody writing them would need.
  final Duration pause;

  /// How long to wait for WhatsApp to open.
  final Duration patience;
  final Duration look;

  Timer? _timer;
  Future<void>? _running;
  bool _wasLoaded = false;
  bool _disposed = false;

  /// Hears from the phone's alarm, also when that is what started the app.
  Future<void> listen({
    required bool Function() signedIn,
    required void Function() onOpened,
    required void Function() onLook,
    required void Function() onShared,
  }) async {
    if (!hub.supported || onDesktop) return;
    Future<void> woken() async {
      try {
        if (signedIn()) await wake();
      } finally {
        await _native.invokeMethod<void>('autoDone');
      }
    }

    _native.setMethodCallHandler((call) async {
      if (call.method == 'auto') unawaited(woken());
      if (call.method == 'opened') onOpened();
      if (call.method == 'look') onLook();
      if (call.method == 'shared') onShared();
    });
    if (await _native.invokeMethod<bool>('autoPending') ?? false) await woken();
  }

  /// Asks the phone not to put the app to sleep. Shows its own question, once.
  static Future<void> allowBackground() async {
    if (!onAndroid) return;
    try {
      await _native.invokeMethod<void>('allowBackground');
    } catch (e) {
      debugPrint('$e');
    }
  }

  void _plan([bool again = false]) {
    if (_disposed || (!crm.loaded && !_wasLoaded)) return;
    _wasLoaded = crm.loaded;
    final times = [
      for (final f in crm.followUps)
        if (f.send == SendState.waiting && !_past(f)) f.dueAt,
    ];
    if (hub.supported && !onDesktop) {
      _native
          .invokeMethod<void>('schedule', [
            for (final t in times) t.millisecondsSinceEpoch,
          ])
          .catchError((Object e) => debugPrint('Alarm: $e'));
    }
    _timer?.cancel();
    if (times.isEmpty) return;
    var wait = times.first.difference(DateTime.now());
    // It could not go out just now.
    if (again && wait < const Duration(seconds: 30)) {
      wait = wait.isNegative ? const Duration(seconds: 30) : wait;
    }
    // Asked again before long, as a timer stands still while the phone sleeps.
    _timer = Timer(
      wait < Duration.zero
          ? Duration.zero
          : wait > const Duration(minutes: 1)
          ? const Duration(minutes: 1)
          : wait,
      () {
        // A run under way plans anew when it ends.
        if (_running == null) run();
      },
    );
  }

  static bool _past(FollowUp f) =>
      DateTime.now().difference(f.dueAt) > Autopilot.late;

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    crm.removeListener(_plan);
  }

  /// Woken a little early, to have WhatsApp open in time.
  Future<void> wake() async {
    for (var i = 0; ; i++) {
      try {
        await crm.load();
        break;
      } catch (e) {
        debugPrint('Auto: $e');
        if (i == 5) return;
        await Future<void>.delayed(const Duration(seconds: 15));
      }
    }
    await run(ahead: const Duration(minutes: 5));
  }

  Future<void> run({Duration ahead = Duration.zero}) async {
    while (_running != null) {
      await _running;
    }
    final mine = _run(ahead);
    _running = mine;
    try {
      await mine;
    } catch (e) {
      debugPrint('Auto: $e');
    } finally {
      _running = null;
      _plan(true);
    }
  }

  Future<void> _run(Duration ahead) async {
    final until = DateTime.now().add(ahead);
    final tried = <String>{};
    while (true) {
      final next = crm.followUps
          .where(
            (f) =>
                f.send == SendState.waiting &&
                !tried.contains(f.id) &&
                !f.dueAt.isAfter(until) &&
                !_past(f),
          )
          .firstOrNull;
      if (next == null) return;
      if (tried.isNotEmpty) await Future<void>.delayed(pause);
      tried.add(next.id);
      await _one(next.id);
    }
  }

  /// The follow-up as it is now: it may have been cancelled or moved.
  FollowUp? _still(String id) => crm.followUps
      .where((f) => f.id == id && f.send == SendState.waiting)
      .firstOrNull;

  Future<void> _one(String id) async {
    final give = DateTime.now().add(patience);
    late FollowUp f;
    late Contact contact;
    late ChatLink link;
    while (true) {
      final now = _still(id);
      final c = now == null ? null : crm.contact(now.contactId);
      if (now == null || c == null) return;
      f = now;
      contact = c;
      if (c.status == Status.ignored || c.noBroadcast) {
        return crm.autoFailed(f, 'العميل طلب ميتبعتلوش رسايل');
      }
      final found = hub.chatWith(c);
      if (found == null && hub.sessions.isNotEmpty) {
        // The phone may know a chat that did not come here.
        if (onDesktop) return;
        return crm.autoFailed(f, 'العميل ملوش رقم واتساب');
      }
      if (found != null &&
          found.session.status == LinkStatus.ready &&
          (found.session as WaSession).online) {
        link = found;
        break;
      }
      // Left waiting: it goes out if WhatsApp opens soon enough.
      if (DateTime.now().isAfter(give)) return;
      await Future<void>.delayed(look);
    }

    final templates = [
      for (final id in f.templateIds)
        ?crm.templates.where((t) => t.id == id).firstOrNull,
    ];
    if (templates.length < f.templateIds.length) {
      return crm.autoFailed(f, 'الرسالة الجاهزة اتمسحت');
    }
    // Everything is at hand before the first message leaves.
    final List<List<(TemplateFile, Uint8List)>> files;
    try {
      files = [
        for (final t in templates)
          [for (final x in t.files) (x, await crm.templateFile(x))],
      ];
    } on FileElsewhere catch (e) {
      // The files are on the phone, which sends it itself.
      if (onDesktop) return;
      return crm.autoFailed(f, e.message);
    }
    while (f.dueAt.isAfter(DateTime.now())) {
      final wait = f.dueAt.difference(DateTime.now());
      await Future<void>.delayed(wait < look ? wait : look);
      if (_still(id)?.dueAt != f.dueAt) return;
    }
    if (!await crm.claimAuto(f)) return;
    // From here on it is never sent again unasked: better one customer missed
    // than one who gets it twice.
    try {
      for (final (i, t) in templates.indexed) {
        if (t.body case final body?) {
          await link.session.send(
            link.chatId,
            body.replaceAll(
              nameSlot,
              contact.nameless ? 'حضرتك' : contact.name,
            ),
            confirmed: true,
          );
        }
        for (final (x, bytes) in files[i]) {
          await link.session.sendFile(
            link.chatId,
            name: x.name,
            mime: x.mime,
            bytes: bytes,
          );
        }
      }
    } catch (e) {
      debugPrint('Auto: $e');
      return crm.autoFailed(f, 'مش متأكد إنها اتبعتت. بص على الشات الأول');
    }
    await crm.autoSent(f, templates.map((t) => t.title).join('، '));
  }
}
