import 'dart:async';

import 'package:flutter/foundation.dart';

import 'assistant.dart';
import 'broadcaster.dart' show asksToStop;
import 'chats.dart';
import 'meta_hub.dart';
import 'models.dart';
import 'reply_watch.dart' show WatchMemory;
import 'store.dart';
import 'text_utils.dart';
import 'wa_hub.dart';
import 'words.dart';

/// A customer the assistant did not answer, and why.
typedef Left = ({String contactId, String why, DateTime at});

/// Answers customers by itself, once the user turns it on, from what they
/// taught the assistant and nothing else. Whatever it is not sure of is left
/// to the user. It runs on a computer, while the program is open.
class AutoReply extends ChangeNotifier {
  AutoReply(
    this.crm,
    this.hub,
    this.meta, {
    WatchMemory? memory,
    this.every = const Duration(seconds: 5),
    this.quiet = const Duration(seconds: 20),
  }) : _memory = memory ?? WatchMemory('auto_reply');

  /// An older question is not answered out of the blue.
  static const late = Duration(hours: 1);

  /// Somebody who is writing to the customer themselves is not interrupted.
  static const theirs = Duration(minutes: 15);

  /// Two programs answering each other would never stop.
  static const perChat = 8, perDay = 100;

  final Crm crm;
  final WhatsAppHub hub;
  final MetaHub meta;
  final WatchMemory _memory;
  final Duration every;

  /// Customers often write one thing in a few messages.
  final Duration quiet;

  bool on = false;

  /// Why it stands still, although it is on.
  String? problem;

  /// Newest first.
  List<Left> left = [];

  /// When each answer of today went out, by chat.
  Map<String, List<int>> _sent = {};

  /// The newest message that was dealt with, by chat.
  final _done = <String, int>{};
  final _ours = <String, Set<String>>{};
  final _tries = <String, int>{};

  /// Chats to leave alone for a while, so that the others get their turn.
  final _later = <String, DateTime>{};
  int _since = 0;
  DateTime? _restUntil;
  Timer? _timer;
  bool _busy = false;

  int get today => _sent.values.fold(0, (n, x) => n + x.length);

  /// Without anything to go by it would only say that it does not know.
  bool get taught =>
      crm.knowledge.isNotEmpty || crm.questions.any((q) => q.approved);

  static int _seconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  Future<void> start() async {
    try {
      final kept = await _memory.read();
      if (kept == null) return;
      on = kept['on'] == true;
      _since = kept['since'] as int;
      _done.addAll((kept['done'] as Map).cast<String, int>());
      _sent = {
        for (final MapEntry(:key, :value) in (kept['sent'] as Map).entries)
          key as String: (value as List).cast<int>().toList(),
      };
      left = [
        for (final l in (kept['left'] as List).cast<Map<String, dynamic>>())
          (
            contactId: l['contact'] as String,
            why: l['why'] as String,
            at: DateTime.fromMillisecondsSinceEpoch(l['at'] as int),
          ),
      ];
    } catch (e) {
      // What was answered already is not known, so it answers nobody.
      debugPrint('Auto reply: $e');
      on = false;
    }
    _watch();
    notifyListeners();
  }

  Future<void> turn(bool value) async {
    if (value == on) return;
    on = value;
    problem = null;
    _restUntil = null;
    // Only what comes from now on.
    if (value) _since = _seconds(DateTime.now());
    _watch();
    notifyListeners();
    await _save();
  }

  void _watch() {
    _timer?.cancel();
    _timer = on ? Timer.periodic(every, (_) => look()) : null;
  }

  Future<void> _save() => _memory.write({
    'on': on,
    'since': _since,
    'done': {..._done},
    'sent': {..._sent},
    'left': [
      for (final l in left)
        {
          'contact': l.contactId,
          'why': l.why,
          'at': l.at.millisecondsSinceEpoch,
        },
    ],
  });

  /// Answers the one who has waited longest, if there is one.
  Future<void> look() async {
    if (_busy || !on || !crm.loaded) return;
    final now = DateTime.now();
    if (_restUntil?.isAfter(now) ?? false) return;
    _busy = true;
    try {
      _forgetYesterday(now);
      final next = _waiting(now);
      if (next != null) await _one(next);
    } on ChatFailure catch (e) {
      debugPrint('Auto reply: $e');
      // Nothing but the user can put these right.
      problem = e.message;
      _restUntil = now.add(const Duration(minutes: 10));
      notifyListeners();
    } catch (e) {
      debugPrint('Auto reply: $e');
    } finally {
      _busy = false;
    }
  }

  void _forgetYesterday(DateTime now) {
    final from = _seconds(DateTime(now.year, now.month, now.day));
    for (final x in _sent.values) {
      x.removeWhere((t) => t < from);
    }
    _sent.removeWhere((_, x) => x.isEmpty);
  }

  ({String key, ChatSession session, Chat chat, Contact contact})? _waiting(
    DateTime now,
  ) {
    ({String key, ChatSession session, Chat chat, Contact contact})? best;
    void see(
      String key,
      ChatSession session,
      Chat chat,
      bool Function(Contact c) isTheirs,
    ) {
      if (!chat.waiting || _seconds(chat.time) <= (_done[key] ?? _since)) {
        return;
      }
      if (_later[key]?.isAfter(now) ?? false) return;
      final age = now.difference(chat.time);
      if (age < quiet || age > late) return;
      if (best != null && best!.chat.time.isBefore(chat.time)) return;
      final contact = crm.contacts.where(isTheirs).firstOrNull;
      if (contact == null || contact.status == Status.ignored) return;
      best = (key: key, session: session, chat: chat, contact: contact);
    }

    for (final s in hub.sessions) {
      if (s.status != LinkStatus.ready || !s.online) continue;
      for (final chat in s.chats.values) {
        see(
          '${s.accountId}|${chat.id}',
          s,
          chat,
          (c) =>
              c.accountId == s.accountId && c.waId == chat.id ||
              chat.phone != null && c.phone == chat.phone,
        );
      }
    }
    for (final s in meta.sessions) {
      if (s.status != LinkStatus.ready) continue;
      for (final chat in s.chats.values) {
        see(
          '${s.page.id}|${chat.id}',
          s,
          chat,
          (c) => c.metaPage == s.page.id && c.metaId == chat.id,
        );
      }
    }
    return best;
  }

  Future<void> _one(
    ({String key, ChatSession session, Chat chat, Contact contact}) it,
  ) async {
    final (:key, :session, :chat, :contact) = it;
    Future<void> leave(int at, String why) async {
      _done[key] = at;
      left = [
        (contactId: contact.id, why: why, at: DateTime.now()),
        ...left.where((l) => l.contactId != contact.id),
      ].take(50).toList();
      notifyListeners();
      await _save();
    }

    if (!taught) {
      problem = tr(
        'لسه معندوش معلومات يرد منها. ضيف معلومات أو اعتمد أسئلة',
        'It has nothing to answer from yet. Add information or approve '
            'questions',
      );
      return notifyListeners();
    }
    if (today >= perDay) {
      problem = tr(
        'رد على $perDay رسالة النهارده، وده الحد. هيكمل بكرة',
        'Sent $perDay replies today, which is the limit. It will '
            'continue tomorrow',
      );
      return notifyListeners();
    }
    final at = _seconds(chat.time);
    if ((_sent[key]?.length ?? 0) >= perChat) {
      return leave(at, 'رد عليه $perChat مرات النهارده. كمّل إنت');
    }

    final Suggestion answer;
    final Message last;
    try {
      await session.open(chat.id);
      final said = session.messages(chat.id) ?? const <Message>[];
      if (said.isEmpty) throw StateError('no messages');
      last = said.last;
      if (last.fromMe) {
        _done[key] = at;
        return await _save();
      }
      // Still writing.
      if (DateTime.now().difference(last.time) < quiet) return;
      if (asksToStop(last.text ?? '')) {
        return await leave(_seconds(last.time), 'طلب وقف الرسايل');
      }
      final mine = _ours[key] ?? const <String>{};
      final person = said
          .where((m) => m.fromMe && !mine.contains(m.text?.trim()))
          .lastOrNull;
      final free = person?.time.add(theirs);
      if (free != null && free.isAfter(DateTime.now())) {
        _later[key] = free;
        return;
      }
      answer = await crm.assistant.suggest(
        contact.name,
        session,
        said,
        alone: true,
      );
      if (!answer.sure) {
        return await leave(_seconds(last.time), 'مش متأكد من الرد');
      }
      if (_madeUp(answer.reply, said)) {
        return await leave(_seconds(last.time), 'الرد فيه رقم مش في معلوماتك');
      }
      // Somebody may have answered, or asked something else, meanwhile.
      await session.open(chat.id);
      if (session.messages(chat.id)?.lastOrNull?.id != last.id) {
        return _rest(key);
      }
    } on ChatFailure catch (e) {
      if (!{'busy', 'again', 'empty', null}.contains(e.code)) rethrow;
      return await _again(key, () => leave(at, 'الـ AI مردش'));
    } catch (e) {
      debugPrint('Auto reply: $e');
      return await _again(key, () => leave(at, 'مقدرتش أفتح الشات'));
    }
    if (!on) return;
    problem = null;
    // Written down before it leaves: better one customer waits for the user
    // than one who gets it twice.
    _done[key] = _seconds(last.time);
    (_sent[key] ??= []).add(_seconds(DateTime.now()));
    (_ours[key] ??= {}).add(answer.reply.trim());
    _tries.remove(key);
    await _save();
    try {
      await session.send(chat.id, answer.reply, confirmed: true);
    } catch (e) {
      debugPrint('Auto reply: $e');
      return leave(
        _seconds(last.time),
        'مش متأكد إن الرد اتبعت. بص على الشات الأول',
      );
    }
    left = left.where((l) => l.contactId != contact.id).toList();
    notifyListeners();
    await _save();
    try {
      await crm.log(
        contact.id,
        session.typeOf(chat.id),
        body: 'رد تلقائي: ${answer.reply}',
      );
    } catch (e) {
      debugPrint('Auto reply: $e');
    }
  }

  Future<void> _again(String key, Future<void> Function() giveUp) async {
    final tries = _tries[key] = (_tries[key] ?? 0) + 1;
    if (tries >= 3) {
      _tries.remove(key);
      return giveUp();
    }
    _rest(key);
  }

  void _rest(String key) =>
      _later[key] = DateTime.now().add(const Duration(minutes: 1));

  /// Takes one off the list, once the user has seen to it.
  Future<void> seen(String contactId) async {
    left = left.where((l) => l.contactId != contactId).toList();
    notifyListeners();
    await _save();
  }

  static Set<String> _numbers(String text) => {
    for (final m in RegExp(r'\d+').allMatches(
      latinDigits(text).replaceAll(RegExp(r'(?<=\d)[,٬](?=\d{3})'), ''),
    ))
      m[0]!,
  };

  /// A price or a date nobody wrote must not reach a customer, whatever the
  /// assistant says about how sure it is.
  bool _madeUp(String reply, List<Message> said) {
    final known = _numbers(
      [
        for (final k in crm.knowledge) ...[k.title, k.body],
        for (final q in crm.questions)
          if (q.approved) ...[q.question, q.answer],
        for (final t in crm.templates) ?t.body,
        for (final m in said)
          if (m.fromMe) ?m.text,
      ].join('\n'),
    );
    return !known.containsAll(_numbers(reply));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
