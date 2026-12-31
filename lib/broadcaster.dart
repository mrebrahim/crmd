import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'channels.dart';
import 'chats.dart';
import 'meta_hub.dart';
import 'models.dart';
import 'platform/device.dart';
import 'store.dart';
import 'text_utils.dart';
import 'wa_hub.dart';
import 'words.dart';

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
  Broadcaster(this.crm, this.hub, this.meta) {
    crm.addListener(_follow);
  }

  final Crm crm;
  final WhatsAppHub hub;
  final MetaHub meta;

  Broadcast? current;
  bool loaded = false;
  bool running = false;

  /// Why it stopped by itself.
  String? note;
  Timer? _timer;

  /// When this device last sent one, and whether it has yet to ask if another
  /// one is at it.
  DateTime? _lastHere;
  bool _unsure = false;
  bool _busy = false;

  /// Only customers with a chat already, who did not ask for quiet.
  bool canReach(Contact c) =>
      c.status != Status.ignored &&
      !c.noBroadcast &&
      switch (_link(c)) {
        null || (session: _, chatId: _, chat: null) => false,
        (session: MetaSession(), chatId: _, :final chat?) =>
          DateTime.now().difference(chat.time) < window,
        _ => true,
      };

  /// Meta lets a message like this out for a day after the customer's last
  /// one. A little less, as it takes its time to leave.
  static const window = Duration(hours: 23);

  /// The one way a customer gets it, so nobody gets it on two apps. A customer
  /// known from WhatsApp gets it there, also while WhatsApp is not open.
  ChatLink? _link(Contact c) {
    final whatsApp = hub.chatWith(c);
    return c.waId != null || whatsApp?.chat != null
        ? whatsApp
        : meta.chatWith(c) ?? whatsApp;
  }

  /// Which app that is.
  Channel channelOf(Contact c) => switch (_link(c)) {
    (session: final MetaSession s, :final chatId, chat: _) =>
      s.typeOf(chatId) == ActivityType.instagram
          ? Channel.instagram
          : Channel.messenger,
    _ => Channel.whatsapp,
  };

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
    _unsure = onDesktop;
    note = null;
    hub.keepAwake(true);
    tellHost(busy: true).ignore();
    notifyListeners();
    _next();
  }

  void pause([String? why]) {
    _timer?.cancel();
    if (!running) return;
    running = false;
    note = why;
    hub.keepAwake(false);
    tellHost(busy: false).ignore();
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
    final wait = _unsure
        ? Duration.zero
        : due?.difference(DateTime.now()) ?? Duration.zero;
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
      pause(
        tr(
          'وقفت عشان حصلت مشكلة. اتأكد من النت والواتساب ودوس كمّل',
          'Stopped because of a problem. Check your internet and '
              'WhatsApp, then press Continue',
        ),
      );
    } finally {
      _busy = false;
    }
    _next();
  }

  /// A phone may be sending the same message. Nothing tells it to stop, so it
  /// is this computer that keeps out of its way.
  Future<bool> _elsewhere() async {
    await load();
    _unsure = false;
    final since = DateTime.now().subtract(
      Duration(seconds: max(300, (current?.everySeconds ?? 0) * 2)),
    );
    final mine = _lastHere;
    return current?.targets
            .map((t) => t.at)
            .nonNulls
            .any(
              (t) => t.isAfter(since) && (mine == null || t.isAfter(mine)),
            ) ??
        false;
  }

  Future<void> _one() async {
    if (_unsure) {
      if (await _elsewhere()) {
        return pause(
          tr(
            'الرسالة دي لسه بتتبعت من جهاز تاني. كمّلها من هناك، أو وقفها هناك '
                'واستنى 5 دقايق',
            'Another device is still sending this. Finish it there, or '
                'stop it there and wait 5 minutes',
          ),
        );
      }
      // Its turn comes at the usual pace.
      return current == null ? pause() : null;
    }
    final b = current!;
    final target = b.targets
        .where((t) => t.state == TargetState.waiting)
        .firstOrNull;
    if (target == null) {
      pause(
        tr(
          'خلصت. اتبعتت لـ ${b.count(TargetState.sent)}',
          'Done. Sent to ${b.count(TargetState.sent)}',
        ),
      );
      return;
    }
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return pause(
        tr(
          'وقفت عشان البرنامج اتقفل. سيبه مفتوح ودوس كمّل',
          'Stopped because the app was closed. Keep it open and press Continue',
        ),
      );
    }
    if (await crm.api.broadcastsSince(dayOf(DateTime.now())) >= b.daily) {
      return pause(
        tr(
          'وصلت لحد النهارده (${b.daily}). افتح بكرة ودوس كمّل',
          "You've reached today's limit (${b.daily}). Come back tomorrow "
              "and press Continue",
        ),
      );
    }
    final contact = crm.contact(target.contactId);
    final link = contact == null ? null : _link(contact);
    if (link != null && link.session.status != LinkStatus.ready) {
      return pause(
        link.session is MetaSession
            ? tr(
                'فيسبوك مش بيرد دلوقتي. استنى شوية ودوس كمّل',
                "Facebook isn't responding. Wait a little and press Continue",
              )
            : tr(
                'الواتساب مش جاهز. استنى يفتح ودوس كمّل',
                "WhatsApp isn't ready. Wait for it to open, then press Continue",
              ),
      );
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
    if (link.session is MetaSession) {
      final wrote = said.where((m) => !m.fromMe).lastOrNull?.time;
      if (wrote == null || DateTime.now().difference(wrote) > window) {
        return _mark(target, TargetState.skipped);
      }
    }
    if (!running) return;
    // Counted as failed until it is known to be out: better one customer
    // missed than one who gets it twice.
    final at = DateTime.now();
    if (!await crm.api.claimTarget(target.id, at)) {
      // Two devices at it would send at twice the pace that was chosen.
      await load();
      return pause(
        tr(
          'الرسالة دي شغالة من جهاز تاني. سيبها تكمل من هناك',
          'Another device is sending this one. Let it finish there',
        ),
      );
    }
    target
      ..state = TargetState.failed
      ..at = at;
    notifyListeners();
    await link.session.send(
      link.chatId,
      fillIn(b.body, contact, target.code),
      confirmed: true,
    );
    await _mark(target, TargetState.sent);
    _lastHere = DateTime.now();
    await crm.log(
      contact.id,
      link.session.typeOf(link.chatId),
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
