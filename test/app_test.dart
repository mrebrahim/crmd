import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/ui/whatsapp_tab.dart';
import 'package:sales_crm/whatsapp_page.dart';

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

  setUpAll(() => initializeDateFormatting('ar'));
  setUp(() async {
    api = FakeApi();
    crm = Crm(api, FakeReminders());
    launcher = FakeLauncher();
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

  testWidgets('rate a customer from the open WhatsApp chat', (t) async {
    await crm.saveAccount(null, {
      'name': 'كورسات',
      'color': 0xFF2563EB,
      'whatsapp_app': 'any',
    });
    final account = crm.accounts.single.id;
    Future<void> show(ChatState chat) async {
      await t.pumpWidget(
        App(
          crm: crm,
          launcher: launcher,
          onSignOut: () async {},
          gate: (_) => Scaffold(
            body: CustomerBar(chat: chat, accountId: account, onBack: () {}),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await show(const ChatState(title: 'منى كورس'));
    await t.tap(find.text('سجل العميل'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    final saved = crm.contacts.single;
    expect(
      (saved.name, saved.waName, saved.accountId),
      ('منى كورس', 'منى كورس', account),
    );

    await t.tap(find.text('قيّم'));
    await t.pumpAndSettle();
    await t.tap(find.text('Negotiation'));
    await t.enterText(find.widgetWithText(TextField, 'الكومنت'), 'عايزة خصم');
    await t.ensureVisible(find.text('حفظ'));
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(find.text('Negotiation'), findsOneWidget);
    final chat = api.tables['activities']!.firstWhere(
      (a) => a['type'] == 'whatsapp',
    );
    expect(chat['body'], 'عايزة خصم');
    expect(crm.contacts.single.status, Status.negotiation);

    await show(const ChatState(title: 'فريق', isGroup: true));
    expect(find.text('سجل العميل'), findsNothing);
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
