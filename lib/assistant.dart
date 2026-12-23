import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'chats.dart';

/// What went wrong with the assistant, in words that say what to do about it.
String assistantProblem(String code) => switch (code) {
  'nokey' => 'الـ AI لسه مش مربوط',
  'key' => 'مفتاح Gemini غلط أو اتوقف. اعمل مفتاح جديد والصقه',
  'busy' => 'وصلت لحد الاستخدام عند جوجل. استنى شوية وجرب تاني',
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

  void clear() => _heard.clear();
}
