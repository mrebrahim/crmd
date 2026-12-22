// Runs the app on sample data, without a login:
//   flutter run -d chrome -t test/demo.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/wa_hub.dart';

import 'fake_api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  final crm = Crm(FakeApi(), Reminders());
  await crm.saveAccount(null, {
    'name': 'كورسات',
    'color': 0xFF2563EB,
    'whatsapp_app': 'personal',
  });
  await crm.saveAccount(null, {
    'name': 'خدمات بوند',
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
  runApp(
    App(
      crm: crm,
      hub: hub,
      launcher: Launcher(),
      onSignOut: () async {},
      gate: (home) => home,
    ),
  );
}
