import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/wa_hub.dart';

import 'fake_api.dart';

class FakeLauncher extends Launcher {
  final opened = <String>[];

  @override
  Future<void> call(Contact c) async => opened.add('tel ${c.phone}');

  @override
  Future<void> message(
    Contact c,
    Channel ch,
    String text,
    WhatsAppApp app,
  ) async => opened.add('${ch.name} $text ${app.name}');
}

class FakeReminders extends Reminders {
  @override
  Future<void> init(void Function(String contactId) onTap) async {}
  @override
  Future<void> askPermission() async {}
  @override
  Future<void> sync(List<FollowUp> f, Map<String, Contact> c) async {}
}

void main() {
  late FakeApi api;
  late Crm crm;
  late FakeLauncher launcher;
  late WhatsAppHub hub;
  late List<String> asked;

  setUpAll(() => initializeDateFormatting('ar'));
  setUp(() async {
    api = FakeApi();
    crm = Crm(api, FakeReminders());
    launcher = FakeLauncher();
    hub = WhatsAppHub(crm, supported: false);
    asked = [];
  });

  Future<Contact> customer() =>
      crm.saveContact(null, {'name': 'أحمد', 'phone': '201012345678'});

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      App(
        crm: crm,
        hub: hub,
        launcher: launcher,
        onSignOut: () async {},
        gate: (home) => home,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('add a customer, call, comment, status and next call', (t) async {
    await start(t);
    await t.tap(find.text('عميل جديد'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'الاسم'), 'أحمد');
    await t.enterText(
      find.widgetWithText(TextFormField, 'رقم الموبايل / الواتساب'),
      '01012345678',
    );
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(crm.contacts.single.phone, '201012345678');

    await t.tap(find.text('اتصل'));
    await t.pumpAndSettle();
    expect(launcher.opened, ['tel 201012345678']);
    expect(crm.contacts.single.lastContactAt, isNotNull);

    await t.tap(find.text('رد'));
    await t.enterText(find.widgetWithText(TextField, 'الكومنت'), 'مهتم');
    await t.tap(find.text('Qualified').last);
    await t.tap(find.text('بعد 3 أيام'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();

    expect(crm.contacts.single.status, Status.qualified);
    expect(crm.followUps.single.note, 'مهتم');
    final call = api.tables['activities']!.firstWhere(
      (a) => a['type'] == 'call',
    );
    expect(call['outcome'], 'answered');
    expect(call['body'], 'مهتم');
    await t.drag(find.byType(ListView).last, const Offset(0, -800));
    await t.pumpAndSettle();
    expect(find.text('مكالمة · رد'), findsOneWidget);
    expect(find.text('الحالة بقت Qualified'), findsOneWidget);
  });

  testWidgets('message goes out through the chosen WhatsApp', (t) async {
    await crm.saveAccount(null, {
      'name': 'كورسات',
      'color': 0xFF2563EB,
      'whatsapp_app': 'business',
    });
    await crm.saveContact(null, {
      'name': 'منى',
      'phone': '201112345678',
      'account_id': crm.accounts.single.id,
    });
    await start(t);
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('واتساب'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'اكتب الرسالة'), 'أهلا');
    await t.tap(find.text('افتح واتساب'));
    await t.pumpAndSettle();
    expect(launcher.opened, ['whatsapp أهلا business']);
    expect(api.tables['activities']!.single['body'], 'أهلا');
  });

  testWidgets('a failed save keeps the sheet and what was typed', (t) async {
    await customer();
    await start(t);
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('اتصل'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'الكومنت'), 'مهم');
    api.offline = true;
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('مهم'), findsOneWidget);
    api.offline = false;
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('مهم'), findsNothing);
    expect(api.tables['activities']!.single['body'], 'مهم');
  });

  Map<String, dynamic> chat(String id, String? phone, String? name, int t) => {
    'id': id,
    'phone': phone,
    'name': name,
    't': t,
    'unread': 1,
    'last': {'fromMe': false, 'kind': 'chat', 'text': 'بكام الكورس؟'},
  };

  Future<WaSession> link() async {
    await crm.saveAccount(null, {
      'name': 'كورسات',
      'color': 0xFF2563EB,
      'whatsapp_app': 'any',
    });
    await crm.load();
    final session = WaSession(crm.accounts.single.id);
    // Stands in for the page: answers every request.
    session.run = (script) async {
      final m = RegExp(
        r"__bridge\.call\((\d+), '(\w+)', (.*)\)$",
        dotAll: true,
      ).firstMatch(script)!;
      asked.add('${m[2]} ${m[3]}');
      final value = m[2] != 'open'
          ? null
          : [
              {
                'id': 'a',
                'fromMe': false,
                'kind': 'chat',
                'text': 'بكام الكورس؟',
                't': 1700000000,
                'ack': 0,
              },
            ];
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({
            'type': 'reply',
            'request': int.parse(m[1]!),
            'value': value,
          }),
        ),
      );
    };
    hub.add(session);
    session.receive('{"type":"ready"}');
    return session;
  }

  void push(WaSession s, List<Map<String, dynamic>> chats) =>
      s.receive(jsonEncode({'type': 'chats', 'chats': chats}));

  testWidgets('a WhatsApp chat becomes a customer: read, reply, call, rate', (
    t,
  ) async {
    final session = await link();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await start(t);
    await t.tap(find.text('جداد من الواتساب: 1'));
    await t.pumpAndSettle();
    expect(find.text('بكام الكورس؟'), findsOneWidget);
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    expect(find.text('بكام الكورس؟'), findsOneWidget);
    expect(asked, [
      'open {"chat":"1@lid","count":40}',
      'read {"chat":"1@lid"}',
    ]);

    await t.enterText(find.widgetWithText(TextField, 'اكتب رسالة'), 'أهلا');
    await t.tap(find.byTooltip('ابعت'));
    await t.pumpAndSettle();
    expect(asked.last, 'send {"chat":"1@lid","text":"أهلا"}');
    session.receive(
      jsonEncode({
        'type': 'message',
        'chat': '1@lid',
        'message': {
          'id': 'b',
          'fromMe': true,
          'kind': 'chat',
          'text': 'أهلا',
          't': 1700000100,
          'ack': 1,
        },
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('أهلا'), findsOneWidget);

    await t.tap(find.text('اتصل'));
    await t.pumpAndSettle();
    expect(launcher.opened, ['tel 201012345678']);
    await t.tap(find.text('Negotiation'));
    await t.enterText(find.widgetWithText(TextField, 'الكومنت'), 'عايزة خصم');
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(crm.contacts.single.status, Status.negotiation);
    expect(find.text('قيّم: Negotiation'), findsOneWidget);
    await t.tap(find.text('المتابعة'));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView).last, const Offset(0, -800));
    await t.pumpAndSettle();
    expect(find.textContaining('عايزة خصم'), findsOneWidget);
  });

  testWidgets('a ready-made message goes out with its file, once named', (
    t,
  ) async {
    final session = await link();
    final file = Uint8List.fromList(List.generate(500000, (i) => i % 251));
    await crm.saveTemplate(
      null,
      title: 'الأسعار',
      body: 'الباقة بـ 10,750\nhttps://example.com',
      keep: const [],
      add: [(name: 'أسعار.pdf', mime: 'application/pdf', bytes: file)],
    );
    push(session, [chat('1@lid', '201012345678', null, 1700000000)]);
    await start(t);
    await t.tap(find.text('جداد من الواتساب: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('01012345678'));
    await t.pumpAndSettle();
    await t.tap(find.text('الاسم مش باين على الواتساب. سجله'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'الاسم'), 'كريم');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(crm.contacts.single.name, 'كريم');

    asked.clear();
    await t.tap(find.byTooltip('رسايل جاهزة'));
    await t.pumpAndSettle();
    expect(find.text('أسعار.pdf'), findsOneWidget);
    await t.tap(find.text('ابعت'));
    await t.pumpAndSettle();
    expect(asked.map((a) => a.split(' ').first), [
      'send',
      'part',
      'part',
      'file',
    ]);
    final sent = [
      for (final a in asked.where((a) => a.startsWith('part')))
        ...base64Decode((jsonDecode(a.substring(5)) as Map)['data'] as String),
    ];
    expect(listEquals(sent, file), isTrue);
    expect(asked.last, contains('"name":"أسعار.pdf"'));
  });

  test('editing and deleting a ready-made message cleans up files', () async {
    final bytes = Uint8List(3);
    await crm.saveTemplate(
      null,
      title: 'أ',
      body: null,
      keep: const [],
      add: [
        (name: '1.png', mime: 'image/png', bytes: bytes),
        (name: '2.png', mime: 'image/png', bytes: bytes),
      ],
    );
    final first = crm.templates.single;
    await crm.saveTemplate(
      first,
      title: 'ب',
      body: 'x',
      keep: [first.files.last],
      add: const [],
    );
    expect(api.files.keys, [first.files.last.path]);
    await crm.deleteTemplate(crm.templates.single);
    expect(api.files, isEmpty);
    expect(crm.templates, isEmpty);
  });

  test('importing chats never doubles or revives a customer', () async {
    final old = await customer();
    final session = await link();
    final chats = [
      chat('1@lid', '201012345678', 'Ahmed WA', 1700000000),
      chat('2@lid', null, 'سارة', 1700000000),
      chat('201112345678@c.us', '201112345678', null, 1700000000),
      chat('3@lid', '201112345678', null, 1700000000),
    ];
    api.offline = true;
    push(session, chats);
    await pumpEventQueue();
    expect(crm.contacts, hasLength(1));
    api.offline = false;
    push(session, chats);
    push(session, chats);
    await pumpEventQueue();
    // The known one keeps the name it was given here.
    expect(crm.contact(old.id)!.name, 'أحمد');
    expect(crm.contact(old.id)!.waId, '1@lid');
    expect(crm.contacts.map((c) => c.name).toSet(), {
      'أحمد',
      'سارة',
      '01112345678',
    });
    expect(crm.contacts, hasLength(3));

    // The number shows up later.
    push(session, [chat('2@lid', '201212345678', 'سارة', 1700000000)]);
    await pumpEventQueue();
    final sara = crm.contacts.firstWhere((c) => c.waId == '2@lid');
    expect((sara.phone, sara.status), ('201212345678', Status.inbox));

    // And a name replaces the number it was listed under.
    push(session, [
      chat('201112345678@c.us', '201112345678', 'هدى', 1700000000),
    ]);
    await pumpEventQueue();
    expect(crm.byPhone('201112345678')!.name, 'هدى');

    await crm.deleteContact(sara.id);
    push(session, chats);
    await pumpEventQueue();
    expect(crm.contacts, hasLength(3));
    expect(
      crm.contacts.firstWhere((c) => c.waId == '2@lid').status,
      Status.ignored,
    );
  });

  test('unanswered call stays due unless something new is planned', () async {
    final c = await customer();
    final past = DateTime.now().subtract(const Duration(minutes: 1));
    await crm.addFollowUp(c.id, FollowUpKind.call, past, null);
    final call = await crm.log(c.id, ActivityType.call);

    await crm.finishStep(
      c,
      FollowUpKind.call,
      activity: call,
      outcome: CallOutcome.noAnswer,
      status: c.status,
    );
    expect(crm.followUps, hasLength(1));

    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await crm.finishStep(
      c,
      FollowUpKind.call,
      activity: call,
      outcome: CallOutcome.noAnswer,
      status: c.status,
      nextAt: tomorrow,
    );
    expect(crm.followUps.single.dueAt.day, tomorrow.day);
  });

  test('open customers without a next step are surfaced', () async {
    final c = await customer();
    expect(crm.withoutNextStep.single.id, c.id);
    await crm.saveContact(c.id, {'status': 'lost'});
    expect(crm.withoutNextStep, isEmpty);
  });
}
