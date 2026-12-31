import 'dart:convert';

import 'channels.dart';
import 'memory_api.dart';
import 'meta_hub.dart';
import 'models.dart';
import 'reminders.dart';
import 'reply_watch.dart';
import 'store.dart';
import 'wa_hub.dart';
import 'words.dart';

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

  static List<(String, String, List<(bool, String)>)> get _chats => [
    (
      tr('منى', 'Mona'),
      tr('بكام الباقة لو سمحت؟', 'How much is the package, please?'),
      [
        (false, tr('السلام عليكم', 'Hello')),
        (true, tr('وعليكم السلام، أهلا بحضرتك', 'Hi, welcome!')),
        (
          false,
          tr(
            'شفت الإعلان بتاعكم وعايزة أعرف التفاصيل',
            "I saw your ad and I'd like to know more",
          ),
        ),
        (
          true,
          tr(
            'أكيد، تحبي الباقة الشهرية ولا السنوية؟',
            'Sure. Would you like the monthly or the yearly package?',
          ),
        ),
        (false, tr('بكام الباقة لو سمحت؟', 'How much is the package, please?')),
      ],
    ),
    (
      tr('أحمد', 'Ahmed'),
      tr('تمام، كلمني بكرة', 'OK, call me tomorrow'),
      [
        (
          true,
          tr('أهلا أستاذ أحمد، حضرتك قررت؟', 'Hi Ahmed, have you decided?'),
        ),
        (false, tr('تمام، كلمني بكرة', 'OK, call me tomorrow')),
      ],
    ),
    (
      tr('سارة', 'Sara'),
      tr('شكراً جداً، وصلني', 'Thanks a lot, I got it'),
      [
        (true, tr('العرض اتبعت لحضرتك', "We've sent you the offer")),
        (false, tr('شكراً جداً، وصلني', 'Thanks a lot, I got it')),
      ],
    ),
    (
      tr('كريم', 'Karim'),
      tr('فين مكانكم؟', 'Where are you located?'),
      [(false, tr('فين مكانكم؟', 'Where are you located?'))],
    ),
  ];

  static Future<Sample> make([Reminders? reminders]) async {
    final chats = _chats;
    final api = MemoryApi();
    api.plan['profile'] = {
      'business': tr('النور', 'Al Noor'),
      'sector': 'عقارات',
    };
    api.onAssistant = (_) async => throw LaunchFailure(_only);
    api.onMeta = (_) async => {'chats': <Object>[], 'problems': <Object>[]};
    final crm = Crm(api, reminders ?? Reminders());
    await crm.saveAccount(null, {
      'name': tr('رقم الشغل', 'Work number'),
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
        final lines = chats[i].$3;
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
            for (final (i, (name, last, _)) in chats.indexed)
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
    for (var i = 0; i < 100 && crm.contacts.length < chats.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    Contact named(String name) =>
        crm.contacts.firstWhere((c) => c.name == name);
    final ahmed = named(tr('أحمد', 'Ahmed')).id;
    await crm.saveContact(ahmed, {'status': Status.negotiation.name});
    await crm.addFollowUp(
      ahmed,
      FollowUpKind.call,
      DateTime.now().subtract(const Duration(hours: 1)),
      tr('طلب مكالمة بخصوص السعر', 'Asked for a call about the price'),
    );
    final sara = named(tr('سارة', 'Sara')).id;
    await crm.saveContact(sara, {'status': Status.closed.name});
    for (final (title, body) in [
      (
        tr('الترحيب', 'Welcome'),
        tr(
          'أهلا بحضرتك، نورتنا. إزاي أقدر أساعدك؟',
          'Hi, thanks for getting in touch. How can I help you?',
        ),
      ),
      (
        tr('الأسعار', 'Prices'),
        tr(
          'الأسعار كلها في الملف ده. تحب أشرحلك أنهي باقة؟',
          'All our prices are in this file. Which package should I explain?',
        ),
      ),
    ]) {
      await crm.saveTemplate(
        null,
        title: title,
        body: body,
        keep: const [],
        add: const [],
      );
    }
    return Sample._(crm, hub, named(tr('منى', 'Mona')).id);
  }

  void dispose() {
    replies.dispose();
    meta.dispose();
    hub.dispose();
    crm.dispose();
  }
}

String get _only => tr(
  'ده تمرين بس. الزرار ده هيشتغل في شغلك الحقيقي',
  'This is just practice. The button will work in your real account',
);

/// Opens nothing outside the program.
class SampleLauncher extends Launcher {
  @override
  Future<void> open(Uri uri) async => throw LaunchFailure(_only);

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
