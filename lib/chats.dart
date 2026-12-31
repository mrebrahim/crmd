import 'package:flutter/foundation.dart';

import 'models.dart';
import 'text_utils.dart';
import 'words.dart';

DateTime _time(Object? seconds) => DateTime.fromMillisecondsSinceEpoch(
  ((seconds as num?) ?? 0).toInt() * 1000,
);

/// A one-to-one chat with a customer, as shown in a list.
class Chat {
  Chat.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      phone = switch (m['phone']) {
        final String p => normalizePhone('+$p'),
        _ => null,
      },
      username = m['username'] as String?,
      name = switch ((m['name'] as String?)?.trim()) {
        '' => null,
        final name => name,
      },
      time = _time(m['t']),
      unread = (m['unread'] as num?)?.toInt() ?? 0,
      replied =
          m['replied'] == true ||
          (m['last'] as Map<String, dynamic>?)?['fromMe'] == true,
      waiting = (m['last'] as Map<String, dynamic>?)?['fromMe'] != true,
      _last = m['last'] as Map<String, dynamic>?;

  final String id;
  final String? phone;
  final String? name;

  /// On Instagram.
  final String? username;
  final DateTime time;
  final int unread;

  /// Whether a message of ours was seen in it.
  final bool replied;

  /// Whether the last word in it, as far as known, is the customer's.
  final bool waiting;
  final Map<String, dynamic>? _last;

  String? get preview => switch (_last) {
    final Map<String, dynamic> l =>
      '${l['fromMe'] == true ? tr('انت: ', 'You: ') : ''}'
          '${l['text'] ?? MessageKind.of(l['kind']).label}',
    _ => null,
  };
}

enum MessageKind {
  chat(Words('', '')),
  image(Words('📷 صورة', '📷 Picture')),
  video(Words('🎬 فيديو', '🎬 Video')),
  ptt(Words('🎤 فويس', '🎤 Voice note')),
  audio(Words('🎵 صوت', '🎵 Audio')),
  document(Words('📄 ملف', '📄 File')),
  sticker(Words('ستيكر', 'Sticker')),
  location(Words('📍 مكان', '📍 Location')),
  vcard(Words('👤 جهة اتصال', '👤 Contact')),
  // ignore: constant_identifier_names
  multi_vcard(Words('👤 جهات اتصال', '👤 Contacts')),
  // ignore: constant_identifier_names
  call_log(Words('📞 مكالمة واتساب', '📞 WhatsApp call')),
  revoked(Words('🚫 رسالة اتمسحت', '🚫 Deleted message')),
  other(Words('رسالة مش بتتعرض هنا', "This message can't be shown here"));

  const MessageKind(this._label);
  final Words _label;
  String get label => _label.now;

  /// For the assistant, which is always spoken to in Arabic.
  String get ar => _label.ar;

  static MessageKind of(Object? name) => values.asNameMap()[name] ?? other;
}

class Message {
  Message.fromMap(Map<String, dynamic> m, {int? ack})
    : map = m,
      id = m['id'] as String,
      fromMe = m['fromMe'] == true,
      kind = MessageKind.of(m['kind']),
      text = m['text'] as String?,
      time = _time(m['t']),
      url = m['url'] as String?,
      mime = m['mime'] as String?,
      link = m['link'] as String?,
      fileName = m['file'] as String?,
      size = (m['size'] as num?)?.toInt(),
      seconds = (m['seconds'] as num?)?.toInt(),
      ack = ack ?? (m['ack'] as num?)?.toInt() ?? 0;

  final Map<String, dynamic> map;
  final String id;
  final bool fromMe;
  final MessageKind kind;
  final String? text;
  final DateTime time;

  /// Where its picture or file can be fetched, if it is a plain address.
  final String? url;

  /// What sort of file it holds, where that is known.
  final String? mime;

  /// What the page behind a link in it is about, where WhatsApp showed that.
  final String? link;

  /// Of a document or a video, where WhatsApp said it.
  final String? fileName;
  final int? size;
  final int? seconds;

  /// 0 waiting, 1 sent, 2 delivered, 3 and up read.
  final int ack;
}

enum LinkStatus { starting, needsLink, syncing, ready, failed }

/// One linked WhatsApp, or one Page with its Messenger and Instagram.
abstract class ChatSession extends ChangeNotifier {
  LinkStatus status = LinkStatus.starting;
  String? error;

  /// By chat id.
  final Map<String, Chat> chats = {};
  final Map<String, List<Message>> history = {};

  ActivityType typeOf(String chatId);
  List<Message>? messages(String chatId) => history[chatId];

  /// Loads the newest messages of a chat and keeps them up to date.
  Future<void> open(String chatId, {int count = 40});
  Future<void> markRead(String chatId);

  /// Done once it is on its way, or with [confirmed] once the other side's
  /// server has it.
  Future<void> send(String chatId, String text, {bool confirmed = false});
  Future<void> sendFile(
    String chatId, {
    required String name,
    required String mime,
    required Uint8List bytes,
    bool voice = false,
  });

  /// The picture or voice note in a message.
  Future<Uint8List> media(Message message);
  Future<void> retry();

  void setStatus(LinkStatus value, [String? message]) {
    status = value;
    error = message;
    notifyListeners();
  }
}

/// Something that went wrong and can be said to the user as it is.
class ChatFailure implements Exception {
  const ChatFailure(this.message, {this.code, this.elsewhere = false});
  final String message;
  final String? code;

  /// Refused here, though the same reply can go out from Meta's own inbox.
  final bool elsewhere;

  @override
  String toString() => message;
}

/// A way to talk to a customer. [chat] is null before the first message.
typedef ChatLink = ({ChatSession session, String chatId, Chat? chat});
