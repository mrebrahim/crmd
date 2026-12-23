import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'chats.dart';

/// What went wrong with the assistant, in words that say what to do about it.
String assistantProblem(String code) => switch (code) {
  'nokey' => 'الـ AI لسه مش مربوط',
  'key' => 'مفتاح الـ AI غلط أو اتوقف. اعمل مفتاح جديد والصقه',
  'money' =>
    'رصيد ChatGPT API خلص أو لسه متشحنش. اشحنه من platform.openai.com. '
        'اشتراك ChatGPT Plus مش بيشغله',
  'busy' => 'وصلت لحد الاستخدام في الدقيقة. استنى شوية وجرب تاني',
  'again' => 'الـ AI مش بيرد دلوقتي. جرب تاني',
  'empty' => 'الـ AI مقدرش يكتب رد. جرب تاني',
  'file' => 'مقدرتش أقرا الملف ده',
  'big' => 'المعلومات أكبر من اللازم. قسّم الملف أو امسح اللي مش محتاجه',
  _ => 'حصلت مشكلة في الـ AI. جرب تاني',
};

typedef Suggestion = ({String reply, bool sure});

/// Drafts replies and writes down voice notes, through the "assistant" edge
/// function, which alone holds the key.
class Assistant extends ChangeNotifier {
  Assistant(this.api);
  final Api api;

  /// How much of a chat the assistant sees, and how many of its voice notes
  /// it listens to.
  static const _lines = 30, _voices = 5;
  static const _maxVoice = 6 * 1024 * 1024;

  /// What was said in a voice note, by message id.
  final _heard = <String, String>{};
  final _hearing = <String, Future<String>>{};

  String? heard(Message m) => _heard[m.id];

  static bool isVoice(Message m) =>
      m.kind == MessageKind.ptt || m.kind == MessageKind.audio;

  Future<String> hear(ChatSession session, Message m) async =>
      _heard[m.id] ??
      await (_hearing[m.id] ??= _hear(session, m).whenComplete(() {
        // Not returned: it would wait for itself.
        _hearing.remove(m.id);
      }));

  Future<String> _hear(ChatSession session, Message m) async {
    final bytes = await session.media(m);
    if (bytes.length > _maxVoice) {
      throw const ChatFailure('الفويس طويل زيادة عن اللازم');
    }
    final answer = await api.assistant({
      'action': 'hear',
      'audio': base64Encode(bytes),
    });
    _heard[m.id] = answer['text'] as String;
    notifyListeners();
    return _heard[m.id]!;
  }

  Future<Suggestion> suggest(
    String customer,
    ChatSession session,
    List<Message> messages,
  ) async {
    final last = messages.length > _lines
        ? messages.sublist(messages.length - _lines)
        : messages;
    final voices = last.where(isVoice).toList().reversed.take(_voices);
    await Future.wait([for (final m in voices) hear(session, m)]);
    final answer = await api.assistant({
      'action': 'suggest',
      'customer': customer,
      'chat': [
        for (final m in last)
          {
            'fromMe': m.fromMe,
            'at': m.time.toString().substring(0, 16),
            'text': switch (_heard[m.id]) {
              final said? => '(فويس) $said',
              _ => [
                if (m.kind != MessageKind.chat) '(${m.kind.label})',
                ?m.text,
              ].join(' '),
            },
          },
      ],
    });
    return (reply: answer['reply'] as String, sure: answer['sure'] == true);
  }

  /// How far [gather] is, null when it is not running.
  String? gathering;
  int _round = 0;

  /// Goes through [chats] for what customers ask and how they were answered,
  /// then asks what else they may ask. [save] gets each lot as it comes, so
  /// what was found survives a failure. Returns how many were found.
  Future<int> gather(
    List<ChatLink> chats,
    Future<void> Function(List<Row> found) save,
  ) async {
    if (gathering != null) return 0;
    final round = ++_round;
    var count = 0;
    void step(String text) {
      gathering = text;
      notifyListeners();
    }

    Future<void> ask(Row body) async {
      final answer = await api.assistant(body);
      if (round != _round) return;
      final found = (answer['questions'] as List).cast<Row>();
      await save(found);
      count += found.length;
    }

    try {
      for (var i = 0; i < chats.length && round == _round; i += _atOnce) {
        final read = <List<Row>>[];
        for (final (j, link) in chats.skip(i).take(_atOnce).indexed) {
          step('بقرا شات ${i + j + 1} من ${chats.length}');
          try {
            await link.session.open(link.chatId);
          } catch (e) {
            // One chat that does not open must not stop the rest.
            debugPrint('Gather: $e');
            continue;
          }
          final lines = [
            for (final m in link.session.messages(link.chatId) ?? <Message>[])
              if (m.text ?? _heard[m.id] case final text?)
                {
                  'fromMe': m.fromMe,
                  'at': m.time.toString().substring(0, 16),
                  'text': _hideNumbers(text),
                },
          ];
          if (lines.any((l) => l['fromMe'] == false)) read.add(lines);
        }
        if (read.isEmpty || round != _round) continue;
        step('بطلع الأسئلة من الشاتات');
        await ask({'action': 'collect', 'chats': read});
      }
      if (round == _round) {
        step('بفكر في أسئلة تانية ممكن تتسأل');
        await ask({'action': 'imagine'});
      }
    } finally {
      gathering = null;
      notifyListeners();
    }
    return count;
  }

  static const _atOnce = 15;

  /// Phone, card and account numbers have no place in a list of questions.
  static String _hideNumbers(String text) =>
      text.replaceAll(RegExp(r'\+?[0-9٠-٩](?:[ -]?[0-9٠-٩]){7,}'), '(رقم)');

  void clear() {
    _round++;
    _heard.clear();
  }
}
