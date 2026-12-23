import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'chats.dart';
import 'models.dart';
import 'store.dart';
import 'text_utils.dart';
import 'wa_hub.dart';

const nameSlot = '{الاسم}', codeSlot = '{الكود}';

/// Ends every message, so that whoever minds can say so instead of reporting.
const wayOut = 'لو مش عايز رسايل زي دي اكتب: وقف';

/// Whether a customer's message asks for no more of these.
bool asksToStop(String text) => RegExp(
  r'^\s*(وقف|وقّف|اوقف|أوقف|ايقاف|إيقاف|stop)(\s+(الرسايل|الرسائل))?\s*[.!]*\s*$',
  caseSensitive: false,
).hasMatch(text);

String fillIn(String body, Contact contact, String code) =>
    '${body.replaceAll(nameSlot, contact.nameless ? 'حضرتك' : contact.name).replaceAll(codeSlot, code)}'
    '\n\n$wayOut';

/// Sends one message to many customers, one at a time, while the app is open.
class Broadcaster extends ChangeNotifier {
  Broadcaster(this.crm, this.hub) {
    crm.addListener(_follow);
  }

  final Crm crm;
  final WhatsAppHub hub;

  Broadcast? current;
  bool loaded = false;
  bool running = false;

  /// Why it stopped by itself.
  String? note;
  Timer? _timer;
  bool _busy = false;

  /// Only customers with a chat already, who did not ask for quiet.
  bool canReach(Contact c) =>
      c.status != Status.ignored &&
      !c.noBroadcast &&
      hub.chatWith(c)?.chat != null;

  void _follow() {
    if (crm.loaded || !loaded) return;
    pause();
    current = null;
    loaded = false;
  }

  Future<void> load() async {
    final row = await crm.api.openBroadcast();
    current = row == null ? null : Broadcast.fromMap(row);
    loaded = true;
    notifyListeners();
  }

  Future<void> create({
    required List<Contact> to,
    required String body,
    required int everySeconds,
    required int daily,
  }) async {
    final random = Random.secure();
    final codes = <String>{};
    while (codes.length < to.length) {
      codes.add('${10000 + random.nextInt(90000)}');
    }
    final row = await crm.api.insert('broadcasts', {
      'body': body,
      'every_seconds': everySeconds,
      'daily': daily,
    });
    try {
      await crm.api.insertAll('broadcast_targets', [
        for (final (i, c) in to.indexed)
          {
            'broadcast_id': row['id'],
            'contact_id': c.id,
            'code': codes.elementAt(i),
          },
      ]);
    } catch (_) {
      await crm.api.delete('broadcasts', row['id'] as String);
      rethrow;
    }
    await load();
    start();
  }

  void start() {
    if (current == null || running) return;
    running = true;
    note = null;
    hub.keepAwake(true);
    notifyListeners();
    _next();
  }

  void pause([String? why]) {
    _timer?.cancel();
    if (!running) return;
    running = false;
    note = why;
    hub.keepAwake(false);
    notifyListeners();
  }

  /// Drops whoever is still waiting.
  Future<void> end() async {
    pause();
    await crm.api.update('broadcasts', current!.id, {
      'ended_at': DateTime.now().toUtc().toIso8601String(),
    });
    current = null;
    notifyListeners();
  }

  /// Waits for its turn, counting from the last message even after a pause.
  void _next() {
    if (!running) return;
    final last = current!.targets
        .where((t) => t.state != TargetState.skipped)
        .map((t) => t.at)
        .nonNulls
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final due = last?.add(Duration(seconds: current!.everySeconds));
    final wait = due?.difference(DateTime.now()) ?? Duration.zero;
    _timer?.cancel();
    _timer = Timer(wait.isNegative ? Duration.zero : wait, _step);
  }

  Future<void> _step() async {
    if (!running || _busy) return;
    _busy = true;
    try {
      await _one();
    } catch (e) {
      debugPrint('Broadcast: $e');
      pause('وقفت عشان حصلت مشكلة. اتأكد من النت والواتساب ودوس كمّل');
    } finally {
      _busy = false;
    }
    _next();
  }

  Future<void> _one() async {
    final b = current!;
    final target = b.targets
        .where((t) => t.state == TargetState.waiting)
        .firstOrNull;
    if (target == null) {
      pause('خلصت. اتبعتت لـ ${b.count(TargetState.sent)}');
      return;
    }
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return pause('وقفت عشان البرنامج اتقفل. سيبه مفتوح ودوس كمّل');
    }
    if (await crm.api.broadcastsSince(dayOf(DateTime.now())) >= b.daily) {
      return pause('وصلت لحد النهارده (${b.daily}). افتح بكرة ودوس كمّل');
    }
    final contact = crm.contact(target.contactId);
    final link = contact == null ? null : hub.chatWith(contact);
    if (link != null && link.session.status != LinkStatus.ready) {
      return pause('الواتساب مش جاهز. استنى يفتح ودوس كمّل');
    }
    if (contact == null || link == null || !canReach(contact)) {
      return _mark(target, TargetState.skipped);
    }
    await link.session.open(link.chatId);
    final said = link.session.messages(link.chatId) ?? const [];
    if (said.any((m) => !m.fromMe && asksToStop(m.text ?? ''))) {
      await crm.saveContact(contact.id, {'no_broadcast': true});
      return _mark(target, TargetState.skipped);
    }
    if (!running) return;
    // Counted as failed until it is known to be out: better one customer
    // missed than one who gets it twice.
    await _mark(target, TargetState.failed);
    await link.session.send(
      link.chatId,
      fillIn(b.body, contact, target.code),
      confirmed: true,
    );
    await _mark(target, TargetState.sent);
    await crm.log(
      contact.id,
      ActivityType.whatsapp,
      body: 'رسالة جماعية · كود ${target.code}',
    );
  }

  Future<void> _mark(Target target, TargetState state) async {
    final at = DateTime.now();
    await crm.api.update('broadcast_targets', target.id, {
      'state': state.name,
      'at': at.toUtc().toIso8601String(),
    });
    target
      ..state = state
      ..at = at;
    notifyListeners();
  }
}
