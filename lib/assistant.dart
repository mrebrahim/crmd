import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';

import 'api.dart';
import 'chats.dart';
import 'words.dart';

/// What went wrong with the assistant, in words that say what to do about it.
String assistantProblem(String code) => switch (code) {
  'plan' => tr('الـ AI متاح مع Unlimited', 'AI comes with Unlimited'),
  'limit' => tr(
    'خلصت حد الـ AI بتاع الشهر ده. هيرجع أول الشهر الجاي',
    "You've used up this month's AI limit. It resets on the 1st",
  ),
  'down' => tr(
    'الـ AI واقف مؤقتاً. جرب بعد شوية',
    'AI is paused for now. Try again in a while',
  ),
  'nokey' => tr(
    'الـ AI لسه مش مربوط. حط المفتاح',
    "AI isn't connected yet. Add the key",
  ),
  'key' => tr(
    'مفتاح الـ AI غلط أو اتوقف. اعمل مفتاح جديد والصقه',
    'The AI key is wrong or was turned off. Create a new one and paste it',
  ),
  'money' => tr(
    'رصيد ChatGPT API خلص أو لسه متشحنش. اشحنه من platform.openai.com. '
        'اشتراك ChatGPT Plus مش بيشغله',
    "Your ChatGPT API balance is empty. Top it up at "
        "platform.openai.com. A ChatGPT Plus subscription doesn't "
        "cover it",
  ),
  'busy' => tr(
    'الـ AI عليه ضغط دلوقتي. استنى دقيقة وجرب تاني',
    'AI is busy right now. Wait a minute and try again',
  ),
  'again' => tr(
    'الـ AI مش بيرد دلوقتي. جرب تاني',
    "AI isn't responding. Try again",
  ),
  'empty' => tr(
    'الـ AI مقدرش يكتب رد. جرب تاني',
    "AI couldn't write a reply. Try again",
  ),
  'file' => tr('مقدرتش أقرا الملف ده', "Couldn't read this file"),
  'big' => tr(
    'المعلومات أكبر من اللازم. قسّم الملف أو امسح اللي مش محتاجه',
    "That's too much information. Split the file or delete what "
        "you don't need",
  ),
  _ => tr(
    'حصلت مشكلة في الـ AI. جرب تاني',
    'Something went wrong with AI. Try again',
  ),
};

/// What the sales coach makes of a chat. Whatever it had nothing to say on is
/// empty.
class Advice {
  Advice.fromMap(this.ask, Row m)
    : answer = m['answer'] as String,
      stage = m['stage'] as String,
      block = m['block'] as String,
      better = (m['better'] as List).cast<String>(),
      next = m['next'] as String,
      messages = [
        for (final x in (m['messages'] as List).cast<Row>())
          (label: x['label'] as String, text: x['text'] as String),
      ],
      check = m['check'] as String;

  /// The user's question; empty for a review of the chat.
  final String ask;
  final String answer, stage, block, next, check;
  final List<String> better;
  final List<({String label, String text})> messages;

  /// What it said, for it to go on from.
  String get said => [
    answer,
    stage,
    block,
    ...better,
    next,
    for (final m in messages) '${m.label}: ${m.text}',
  ].where((x) => x.isNotEmpty).join('\n');
}

typedef Suggestion = ({String reply, bool sure});

/// Drafts replies and writes down voice notes, through the "assistant" edge
/// function, which alone holds the key.
class Assistant extends ChangeNotifier {
  Assistant(this.api);
  final Api api;

  /// How much of a chat the assistant sees, and how many of its voice notes
  /// it listens to.
  static const _lines = 30, _voices = 5;
  static const _files = 4;
  static const _maxVoice = 6 * 1024 * 1024;
  static const _maxFile = 10 * 1024 * 1024;

  /// What a voice note says, or a picture or PDF shows, by message id.
  final _heard = <String, String>{};
  final _hearing = <String, Future<String>>{};

  String? heard(Message m) => _heard[m.id];

  static bool isVoice(Message m) =>
      m.kind == MessageKind.ptt || m.kind == MessageKind.audio;

  static const _seen = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
  };

  /// A picture, or a file that may be a PDF.
  static bool canSee(Message m) =>
      m.kind == MessageKind.image ||
      m.kind == MessageKind.document &&
          (m.mime == null || _seen.contains(m.mime));

  /// Writes down what is in a voice note, a picture or a PDF, once.
  Future<String> hear(ChatSession session, Message m) async =>
      _heard[m.id] ??
      await (_hearing[m.id] ??= _hear(session, m).whenComplete(() {
        // Not returned: it would wait for itself.
        _hearing.remove(m.id);
      }));

  Future<String> _hear(ChatSession session, Message m) async {
    final bytes = await session.media(m);
    final voice = isVoice(m);
    if (bytes.length > (voice ? _maxVoice : _maxFile)) {
      throw ChatFailure(
        voice
            ? tr('الفويس طويل زيادة عن اللازم', 'This voice note is too long')
            : tr('الملف أكبر من 10 ميجا', 'The file is over 10 MB'),
      );
    }
    final mime = voice ? null : lookupMimeType('', headerBytes: bytes);
    if (!voice && !_seen.contains(mime)) {
      throw ChatFailure(assistantProblem('file'));
    }
    final answer = await api.assistant(
      voice
          ? {'action': 'hear', 'audio': base64Encode(bytes)}
          : {'action': 'look', 'mime': mime, 'data': base64Encode(bytes)},
    );
    _heard[m.id] = answer['text'] as String;
    notifyListeners();
    return _heard[m.id]!;
  }

  /// With [alone] nobody reads the reply before the customer does.
  Future<Suggestion> suggest(
    String customer,
    ChatSession session,
    List<Message> messages, {
    bool alone = false,
  }) async {
    final last = _newest(messages, _lines);
    final newest = last.reversed;
    await Future.wait([
      for (final m in [
        ...newest.where(isVoice).take(_voices),
        ...newest.where((m) => !m.fromMe && canSee(m)).take(_files),
      ])
        _try(session, m),
    ]);
    final answer = await api.assistant({
      'action': 'suggest',
      if (alone) 'alone': true,
      'customer': customer,
      'chat': _written(last),
    });
    // A server that does not know these stricter rules answered as if somebody
    // was going to read it first.
    final sure = answer['sure'] == true && (!alone || answer['alone'] == true);
    return (reply: answer['reply'] as String, sure: sure);
  }

  /// Who of [people] fits what is asked for, by their place in the list.
  Future<List<({int n, bool sure, String why})>> find(
    String ask,
    List<String> people,
  ) async {
    final answer = await api.assistant({
      'action': 'find',
      'ask': ask,
      'people': _numbered(people),
    });
    return _those(answer['found'], people.length);
  }

  /// The kinds of customers [people] are, by their place in the list. [have]
  /// are the kinds known from before.
  Future<List<({String name, List<({int n, bool sure, String why})> people})>>
  sort(List<String> have, List<String> people) async {
    final answer = await api.assistant({
      'action': 'sort',
      'have': have,
      'people': _numbered(people),
    });
    return [
      for (final g in (answer['groups'] as List).cast<Row>())
        (name: g['name'] as String, people: _those(g['people'], people.length)),
    ];
  }

  static List<Row> _numbered(List<String> people) => [
    for (final (i, text) in people.indexed) {'n': i, 'text': text},
  ];

  static List<({int n, bool sure, String why})> _those(
    Object? found,
    int count,
  ) => [
    for (final f in (found as List).cast<Row>())
      if (f['n'] case final int n when n >= 0 && n < count)
        (n: n, sure: f['sure'] == true, why: f['why'] as String),
  ];

  static List<Message> _newest(List<Message> all, int count) =>
      all.length > count ? all.sublist(all.length - count) : all;

  List<Row> _written(List<Message> messages) => [
    for (final m in messages)
      {
        'fromMe': m.fromMe,
        'at': m.time.toString().substring(0, 16),
        'text': [
          if (m.kind != MessageKind.chat) '(${m.kind.ar})',
          ?m.text,
          ?_heard[m.id],
          if (m.link case final page?) '(اللينك: $page)',
        ].join(' '),
      },
  ];

  /// Goes over a chat as a sales coach would, or answers [ask] about it.
  /// Hears and sees what the user sent as well as what the customer did.
  Future<Advice> coach(
    ChatSession session,
    List<Message> messages, {
    required String customer,
    required String status,
    required List<String> comments,
    String ask = '',
    List<Advice> before = const [],
  }) async {
    final last = _newest(messages, 80);
    final newest = last.reversed;
    await Future.wait([
      for (final m in [
        ...newest.where(isVoice).take(8),
        ...newest.where(canSee).take(6),
      ])
        _try(session, m),
    ]);
    return Advice.fromMap(
      ask,
      await api.assistant({
        'action': 'coach',
        'customer': customer,
        'status': status,
        'comments': comments,
        'now': DateTime.now().toString().substring(0, 16),
        'chat': _written(last),
        'ask': ask,
        'before': [
          for (final a in before) {'ask': a.ask, 'answer': a.said},
        ],
      }),
    );
  }

  /// One that does not open must not stop the reply; the assistant is told it
  /// is there. What would stop the reply as well is said right away.
  Future<void> _try(ChatSession session, Message m) async {
    try {
      await hear(session, m);
    } on ChatFailure catch (e) {
      if (e.code != null && !{'file', 'big', 'empty'}.contains(e.code)) rethrow;
      debugPrint('$e');
    } catch (e) {
      debugPrint('$e');
    }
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
          step(
            tr(
              'بقرا شات ${i + j + 1} من ${chats.length}',
              'Reading chat ${i + j + 1} of ${chats.length}',
            ),
          );
          try {
            await link.session.open(link.chatId);
          } catch (e) {
            // One chat that does not open must not stop the rest.
            debugPrint('Gather: $e');
            continue;
          }
          final all = link.session.messages(link.chatId) ?? <Message>[];
          final lines = [
            for (final m in all.skip(all.length > 150 ? all.length - 150 : 0))
              if (m.text ?? _heard[m.id] case final text?)
                {
                  'fromMe': m.fromMe,
                  'at': m.time.toString().substring(0, 16),
                  'text': hideNumbers(text),
                },
          ];
          if (lines.any((l) => l['fromMe'] == false)) read.add(lines);
        }
        if (read.isEmpty || round != _round) continue;
        step(tr('بطلع الأسئلة من الشاتات', 'Finding questions in your chats'));
        await ask({'action': 'collect', 'chats': read});
      }
      if (round == _round) {
        step(
          tr(
            'بفكر في أسئلة تانية ممكن تتسأل',
            'Thinking of other questions customers may ask',
          ),
        );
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
  static String hideNumbers(String text) =>
      text.replaceAll(RegExp(r'\+?[0-9٠-٩](?:[ -]?[0-9٠-٩]){7,}'), '(رقم)');

  void clear() {
    _round++;
    _heard.clear();
  }
}
