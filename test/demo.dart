// Runs the app on sample data, without a login:
//   flutter run -d chrome -t test/demo.dart
// Add ?free, ?new, ?admin, ?import or ?login to the address for those states.
import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/meta_hub.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/reply_watch.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/ui/import_page.dart';
import 'package:sales_crm/ui/login.dart';
import 'package:sales_crm/wa_hub.dart';

import 'fake_api.dart';

class _DemoPicker extends Picker {
  const _DemoPicker();
  @override
  Future<List<Picked>> lost() async => [];
  @override
  Future<List<Picked>> file() async => [
    (
      name: 'a.csv',
      bytes: utf8.encode(
        'الاسم,موبايل,ملاحظات\nمنى أحمد,01112345678,شقة 120 متر\n'
        'سارة,0122345678,\nخالد,+966 50 123 4567,\nهاني,,\n'
        'منى تاني,01112345678,\nكريم,01512345678,\n',
      ),
    ),
  ];
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  final api = FakeApi();
  final crm = Crm(api, Reminders());
  final meta = MetaHub(crm);
  await crm.saveAccount(null, {
    'name': 'الفرع الرئيسي',
    'color': 0xFF2563EB,
    'whatsapp_app': 'personal',
  });
  await crm.saveAccount(null, {
    'name': 'الفرع التاني',
    'color': 0xFFDB2777,
    'whatsapp_app': 'business',
  });
  Future<Contact> add(String name, String phone, int account, String job) =>
      crm.saveContact(null, {
        'name': name,
        'phone': phone,
        'job': job,
        'account_id': crm.accounts[account].id,
        'instagram': 'demo.user',
        'messenger': 'demo.user',
        'tiktok': 'demo.user',
        'source': 'واتساب',
      });
  final a = await add('عميل تجريبي 1', '201000000001', 0, 'مدرس');
  final b = await add('عميل تجريبي 2', '201000000002', 1, 'دكتور أسنان');
  await add('عميل تجريبي 3', '201000000003', 1, 'صاحب مطعم');
  final now = DateTime.now();
  await crm.log(
    a.id,
    ActivityType.call,
    outcome: 'answered',
    body: 'عايز يعرف السعر',
  );
  await crm.saveContact(a.id, {'status': 'qualified'});
  await crm.addFollowUp(
    a.id,
    FollowUpKind.call,
    now.subtract(const Duration(hours: 2)),
    'هيرد في موضوع السعر',
  );
  await crm.addFollowUp(
    b.id,
    FollowUpKind.meeting,
    now.add(const Duration(days: 1)),
    'عرض الخدمات في العيادة',
  );
  api.tables['meta_pages']!.add({
    'page_id': '1',
    'name': 'صفحة تجريبية',
    'instagram': 'demo.page',
    'account_id': crm.accounts[1].id,
    'active': true,
  });
  for (final i in [2, 3]) {
    api.tables['meta_pages']!.add({
      'page_id': '$i',
      'name': 'صفحة عميل $i',
      'active': false,
    });
  }
  final seconds = now.millisecondsSinceEpoch ~/ 1000;
  api.onMeta = (body) async => switch (body['action']) {
    'chats' => {
      'problems': <Object>[],
      'chats': [
        for (final (id, name) in [
          ('messenger:9', 'عميلة ماسنجر'),
          ('instagram:5', 'عميل انستجرام'),
        ])
          {
            'id': id,
            'name': name,
            't': seconds + 60,
            'unread': 1,
            'last': {
              'fromMe': false,
              'kind': 'chat',
              'text': 'التفاصيل لو سمحت',
            },
          },
      ],
    },
    'messages' => {
      'messages': [
        for (final (i, text) in ['التفاصيل لو سمحت', 'أهلا بحضرتك'].indexed)
          {
            'id': 'm$i',
            'fromMe': i == 1,
            'kind': 'chat',
            'text': text,
            't': seconds - 90000 + i * 60,
            'ack': 1,
          },
      ],
    },
    _ => <String, dynamic>{},
  };
  api.onAssistant = (body) async => switch (body['action']) {
    'hear' => {'text': 'عايز أعرف الباقة فيها كام فيديو'},
    'suggest' => {'reply': 'الباقة فيها 8 فيديوهات يا فندم', 'sure': true},
    'look' => {'text': 'صورة استقبال عيادة، حيطان بيج وإضاءة دافية'},
    _ => {
      'admin': true,
      'ready': true,
      'provider': 'gemini',
      'used': 40,
      'limit': 1000,
      'problem': null,
      'users': [
        {'name': 'مطعم النور', 'used': 312},
        {'name': 'عيادة الشفا', 'used': 87},
      ],
    },
  };
  api.tables['companies']!.add({
    'id': 'c',
    'name': 'شركة تجريبية',
    'currency': 'جنيه',
    'terms': 'الدفع 50% مقدم والباقي عند التسليم.',
  });
  final show = Uri.base.queryParameters;
  if (show.containsKey('free')) api.plan['subscription'] = null;
  if (show.containsKey('new')) api.plan['profile'] = null;
  if (show.containsKey('admin')) {
    api.plan.addAll({'admin': true, 'waiting': 1});
    await api.addPayment({
      'plan': 'year',
      'sender': 'عميل تجريبي',
      'reference': '7788990011',
    });
  }
  final hub = WhatsAppHub(crm, supported: false);
  final session = WaSession(crm.accounts.first.id);
  hub.add(session);
  await crm.load();
  final t = now.millisecondsSinceEpoch ~/ 1000;
  Map<String, Object?> message(int i, bool mine, String kind, String? text) => {
    'id': '$i',
    'fromMe': mine,
    'kind': kind,
    'text': text,
    't': t - 3000 + i * 60,
    'ack': 3,
  };
  session.run = (script) async {
    final m = RegExp(r"call\((\d+), '(\w+)'").firstMatch(script)!;
    session.receive(
      jsonEncode({
        'type': 'reply',
        'request': int.parse(m[1]!),
        'value': m[2] != 'open'
            ? null
            : [
                message(1, false, 'chat', 'السلام عليكم، بكام الباقة؟'),
                message(2, true, 'chat', 'أهلا يا فندم، بتبدأ من 10,750 جنيه'),
                message(3, false, 'ptt', null),
                message(4, true, 'chat', 'https://example.com/work'),
                message(5, false, 'image', 'ده شكل العيادة'),
              ],
      }),
    );
  };
  session.receive('{"type":"ready"}');
  session.receive(
    jsonEncode({
      'type': 'chats',
      'chats': [
        for (var i = 0; i < 6; i++)
          {
            'id': '$i@lid',
            'phone': '2011000000${10 + i}',
            'name': i.isEven ? null : 'دكتور تجريبي $i',
            't': t - i * 5000,
            'unread': i < 2 ? i + 1 : 0,
            'last': {'fromMe': i > 2, 'kind': 'chat', 'text': 'بكام الباقة؟'},
          },
      ],
    }),
  );
  await crm.saveTemplate(
    null,
    title: 'أسعار الباقات',
    body: 'أهلا بحضرتك، الباقة بتبدأ من 10,750 جنيه.\nhttps://example.com',
    keep: const [],
    add: [(name: 'الأسعار.pdf', mime: 'application/pdf', bytes: Uint8List(9))],
  );
  final replies = ReplyWatch(crm, hub, meta);
  runApp(
    App(
      crm: crm,
      hub: hub,
      meta: meta,
      replies: replies,
      launcher: Launcher(),
      onSignOut: () async {},
      gate: (home) => show.containsKey('login')
          ? const LoginPage()
          : show.containsKey('import')
          ? const ImportPage(picker: _DemoPicker())
          : home,
    ),
  );
}
