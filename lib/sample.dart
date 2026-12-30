import 'dart:convert';

import 'channels.dart';
import 'memory_api.dart';
import 'meta_hub.dart';
import 'models.dart';
import 'reminders.dart';
import 'reply_watch.dart';
import 'store.dart';
import 'wa_hub.dart';

/// A business that does not exist, for trying the program on. It lives in memory
/// only: nothing of it is stored, sent, or mixed with the user's own.
class Sample {
  Sample._(this.crm, this.hub, this.mona);

  final Crm crm;
  final WhatsAppHub hub;

  /// The customer the tour is about.
  final String mona;

  late final meta = MetaHub(crm);
  late final replies = ReplyWatch(crm, hub, meta);

  static const _chats = [
    (
      'منى',
      'بكام الباقة لو سمحت؟',
      [
        (false, 'السلام عليكم'),
        (true, 'وعليكم السلام، أهلا بحضرتك'),
        (false, 'شفت الإعلان بتاعكم وعايزة أعرف التفاصيل'),
        (true, 'أكيد، تحبي الباقة الشهرية ولا السنوية؟'),
        (false, 'بكام الباقة لو سمحت؟'),
      ],
    ),
    (
      'أحمد',
      'تمام، كلمني بكرة',
      [(true, 'أهلا أستاذ أحمد، حضرتك قررت؟'), (false, 'تمام، كلمني بكرة')],
    ),
    (
      'سارة',
      'شكراً جداً، وصلني',
      [(true, 'العرض اتبعت لحضرتك'), (false, 'شكراً جداً، وصلني')],
    ),
    ('كريم', 'فين مكانكم؟', [(false, 'فين مكانكم؟')]),
  ];

  static Future<Sample> make() async {
    final api = MemoryApi();
    api.onAssistant = (_) async => throw const LaunchFailure(_only);
    api.onMeta = (_) async => {'chats': <Object>[], 'problems': <Object>[]};
    final crm = Crm(api, Reminders());
    await crm.saveAccount(null, {
      'name': 'رقم الشغل',
      'color': 0xFF2447D8,
      'whatsapp_app': 'any',
    });
    await crm.load();
    final hub = WhatsAppHub(crm, supported: false);
    final session = WaSession(crm.accounts.single.id);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // Answers as the linked page would. What is "sent" goes nowhere.
    session.run = (script) async {
      final call = RegExp(
        r"call\((\d+), '(\w+)', (.*)\)$",
        dotAll: true,
      ).firstMatch(script)!;
      Object? value;
      if (call[2] == 'open') {
        final about = '${call[3]}';
        final i = int.parse(RegExp(r'(\d+)@lid').firstMatch(about)![1]!);
        final lines = _chats[i].$3;
        value = [
          for (final (j, (mine, text)) in lines.indexed)
            {
              'id': '$i-$j',
              'fromMe': mine,
              'kind': 'chat',
              'text': text,
              't': now - i * 5000 - (lines.length - j) * 90,
              'ack': 3,
            },
        ];
      }
      session.receive(
        jsonEncode({
          'type': 'reply',
          'request': int.parse(call[1]!),
          'value': value,
        }),
      );
    };
    hub.add(session);
    session
      ..receive('{"type":"ready"}')
      ..receive(
        jsonEncode({
          'type': 'chats',
          'chats': [
            for (final (i, (name, last, _)) in _chats.indexed)
              {
                'id': '$i@lid',
                'phone': '20100000000$i',
                'name': name,
                't': now - i * 5000,
                'unread': i == 0 ? 2 : 0,
                'last': {'fromMe': false, 'kind': 'chat', 'text': last},
              },
          ],
        }),
      );
    for (var i = 0; i < 100 && crm.contacts.length < _chats.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    Contact named(String name) =>
        crm.contacts.firstWhere((c) => c.name == name);
    final ahmed = named('أحمد').id;
    await crm.saveContact(ahmed, {'status': Status.negotiation.name});
    await crm.addFollowUp(
      ahmed,
      FollowUpKind.call,
      DateTime.now().subtract(const Duration(hours: 1)),
      'طلب مكالمة بخصوص السعر',
    );
    final sara = named('سارة').id;
    await crm.saveContact(sara, {'status': Status.closed.name});
    for (final (title, body) in const [
      ('الترحيب', 'أهلا بحضرتك، نورتنا. إزاي أقدر أساعدك؟'),
      ('الأسعار', 'الأسعار كلها في الملف ده. تحب أشرحلك أنهي باقة؟'),
    ]) {
      await crm.saveTemplate(
        null,
        title: title,
        body: body,
        keep: const [],
        add: const [],
      );
    }
    return Sample._(crm, hub, named('منى').id);
  }

  void dispose() {
    replies.dispose();
    meta.dispose();
    hub.dispose();
    crm.dispose();
  }
}

const _only = 'ده تمرين بس. الزرار ده هيشتغل في شغلك الحقيقي';

/// Opens nothing outside the program.
class SampleLauncher extends Launcher {
  @override
  Future<void> open(Uri uri) async => throw const LaunchFailure(_only);

  @override
  Future<void> call(Contact c) => open(Uri());

  @override
  Future<void> message(
    Contact c,
    Channel channel,
    String text,
    WhatsAppApp app,
  ) => open(Uri());
}
