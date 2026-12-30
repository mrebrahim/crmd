import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/broadcaster.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/chat_export.dart';
import 'package:sales_crm/guide.dart';
import 'package:sales_crm/meta_hub.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/platform/device.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/reply_watch.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/ui/contact_page.dart';
import 'package:sales_crm/ui/chat_view.dart';
import 'package:sales_crm/ui/tour.dart';
import 'package:sales_crm/ui/welcome.dart';
import 'package:sales_crm/wa_hub.dart';

import 'fake_api.dart';

/// Writes pictures of the window here when set, to be looked at.
final _pictures = Platform.environment['PICTURES'];

void main() {
  late FakeApi api;
  late Crm crm;
  late WhatsAppHub hub;
  late List<String> asked;

  setUpAll(() async {
    await initializeDateFormatting('ar');
    if (_pictures == null) return;
    final root = File(Platform.resolvedExecutable).parent.path.split('/bin/');
    Future<ByteData> bytes(String path) async =>
        ByteData.sublistView(await File(path).readAsBytes());
    final cairo = FontLoader('Cairo');
    for (final f in ['400Regular', '600SemiBold', '700Bold']) {
      cairo.addFont(bytes('assets/fonts/Cairo_$f.ttf'));
    }
    await cairo.load();
    await (FontLoader('MaterialIcons')..addFont(
          bytes(
            '${root.first}/bin/cache/artifacts/material_fonts/'
            'MaterialIcons-Regular.otf',
          ),
        ))
        .load();
  });

  setUp(() {
    api = FakeApi();
    crm = Crm(api, Reminders());
    hub = WhatsAppHub(crm, supported: false);
    asked = [];
  });

  Future<WaSession> link() async {
    await crm.saveAccount(null, {
      'name': 'الفرع الرئيسي',
      'color': 0xFF2563EB,
      'whatsapp_app': 'any',
    });
    await crm.load();
    final session = WaSession(crm.accounts.single.id);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    session.run = (script) async {
      final m = RegExp(
        r"call\((\d+), '(\w+)', (.*)\)$",
        dotAll: true,
      ).firstMatch(script)!;
      asked.add('${m[2]} ${m[3]}');
      Map<String, Object?> message(int i, bool mine, String kind, String? s) =>
          {
            'id': '$i',
            'fromMe': mine,
            'kind': kind,
            'text': s,
            't': now - 3000 + i * 60,
            'ack': 3,
            if (kind == 'ptt') 'seconds': 14,
          };
      session.receive(
        jsonEncode({
          'type': 'reply',
          'request': int.parse(m[1]!),
          'value': m[2] != 'open'
              ? null
              : [
                  message(1, false, 'chat', 'السلام عليكم، بكام الباقة؟'),
                  message(2, true, 'chat', 'أهلا يا فندم، بتبدأ من 1,000'),
                  message(3, false, 'ptt', null),
                  message(4, false, 'image', 'ده شكل المكان'),
                  message(5, false, 'video', null),
                ],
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
            for (final (i, name) in ['منى', 'علي', 'سارة'].indexed)
              {
                'id': '$i@lid',
                'phone': '20100000000$i',
                'name': name,
                't': now - i * 4000,
                'unread': i == 0 ? 2 : 0,
                'last': {
                  'fromMe': false,
                  'kind': 'chat',
                  'text': 'بكام الباقة؟',
                },
              },
          ],
        }),
      );
    return session;
  }

  Future<void> start(WidgetTester t, Size size, {Guide? guide}) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final meta = MetaHub(crm);
    await t.pumpWidget(
      App(
        crm: crm,
        hub: hub,
        meta: meta,
        replies: ReplyWatch(crm, hub, meta),
        launcher: Launcher(),
        guide: guide,
        onSignOut: () async {},
        gate: (home) => home,
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> picture(WidgetTester t, String name) async {
    if (_pictures == null) return;
    await expectLater(
      find.byType(App).first,
      matchesGoldenFile(Uri.file('$_pictures/$name.png')),
    );
  }

  const windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets('list, chat and customer side by side, rated and planned', (
    t,
  ) async {
    await link();
    await t.pump();
    await start(t, const Size(1366, 768));
    await picture(t, 'today');
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    expect(find.textContaining('اختار عميل'), findsOneWidget);

    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    // All three at once, with nothing on top.
    expect(find.text('عميل جديد'), findsOneWidget);
    expect(find.text('السلام عليكم، بكام الباقة؟'), findsOneWidget);
    expect(find.text('الخطوة الجاية'), findsOneWidget);
    await picture(t, 'customers');

    // Rated with one press.
    await t.tap(
      find.descendant(
        of: find.byType(ContactPage),
        matching: find.widgetWithText(ChoiceChip, Status.negotiation.label),
      ),
    );
    await t.pumpAndSettle();
    expect(
      crm.contacts.firstWhere((c) => c.name == 'منى').status,
      Status.negotiation,
    );
    await t.tap(find.textContaining('قيّم:'));
    await t.pumpAndSettle();
    expect(find.text('حفظ'), findsOneWidget);
    await picture(t, 'rate');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('حفظ'), findsNothing);
    expect(find.byType(ContactPage), findsOneWidget);
  }, variant: windows);

  testWidgets('Enter sends, Shift+Enter does not, and drafts wait', (t) async {
    await link();
    await t.pump();
    await start(t, const Size(1366, 768));
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    final box = find.descendant(
      of: find.byType(ChatView),
      matching: find.byType(TextField),
    );
    List<String> sent() => asked.where((a) => a.startsWith('send')).toList();
    await t.enterText(box, 'أهلا');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(sent(), isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pump();
    expect(sent(), hasLength(1));
    expect(t.widget<TextField>(box).controller!.text, isEmpty);
    await t.pump(const Duration(seconds: 11));

    await t.enterText(box, 'لسه مخلصتش');
    await t.tap(find.text('علي'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(box).controller!.text, isEmpty);
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(box).controller!.text, 'لسه مخلصتش');
    expect(sent(), hasLength(1));
  }, variant: windows);

  testWidgets('a small window shows one thing, and Ctrl+F the search', (
    t,
  ) async {
    await link();
    await t.pump();
    await start(t, const Size(700, 640));
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    expect(find.text('عميل جديد'), findsNothing);
    await picture(t, 'small');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byType(ContactPage), findsNothing);
    expect(find.text('عميل جديد'), findsOneWidget);
    expect(
      t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    for (final place in [
      'واتساب',
      'رسايل جاهزة',
      'رسالة جماعية',
      'الإعدادات',
    ]) {
      await t.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text(place),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    await picture(t, 'settings');
  }, variant: windows);

  for (final size in [const Size(1366, 768), const Size(700, 640)]) {
    testWidgets('it explains itself before anything, with nobody real '
        '(${size.width.toInt()})', (t) async {
      api.plan['profile'] = null;
      await crm.load();
      final guide = Guide(keep: false);
      await start(t, size, guide: guide);
      expect(find.byType(WelcomePage), findsOneWidget);
      await picture(t, 'welcome-${size.width.toInt()}');

      expect(find.text('اتفرج على الفيديو (دقيقة)'), findsOneWidget);
      await t.ensureVisible(find.text('وريني البرنامج'));
      await t.pumpAndSettle();
      await t.tap(find.text('وريني البرنامج'));
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await t.pumpAndSettle();
      expect(find.byType(TourPage), findsOneWidget);
      expect(find.text('1 من 8', findRichText: true), findsNothing);
      await picture(t, 'tour-1-${size.width.toInt()}');
      await t.tap(find.text('التالي'));
      await t.pumpAndSettle();

      // What it asks for moves it on.
      await t.tap(find.text('منى').first);
      await t.pumpAndSettle();
      expect(find.textContaining('3 من 8'), findsOneWidget);
      expect(
        find.text('شفت الإعلان بتاعكم وعايزة أعرف التفاصيل'),
        findsOneWidget,
      );
      await picture(t, 'tour-3-${size.width.toInt()}');
      await t.tap(find.text('التالي'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ChoiceChip, 'Lead').last);
      await t.pumpAndSettle();
      expect(find.textContaining('برافو'), findsOneWidget);
      for (var i = 5; i <= 8; i++) {
        if (i == 6) {
          // The appointment fits beside the chat too.
          await t.ensureVisible(find.text('حدد معاد').last);
          await t.pumpAndSettle();
          await t.tap(find.text('حدد معاد').last);
          await t.pumpAndSettle();
          await t.tap(find.text('بكرة').last);
          await t.pumpAndSettle();
          await t.ensureVisible(find.text('حفظ').last);
          await t.pumpAndSettle();
          await t.tap(find.text('حفظ').last);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(find.textContaining('برافو'), findsOneWidget);
        }
        await picture(t, 'tour-${i - 1}-${size.width.toInt()}');
        await t.tap(find.text('التالي'));
        await t.pumpAndSettle();
        expect(find.textContaining('$i من 8'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      await picture(t, 'tour-8-${size.width.toInt()}');
      await t.tap(find.text('فهمت، يلا نبدأ'));
      await t.pumpAndSettle();
      expect(find.byType(TourPage), findsNothing);
      expect(guide.welcomed, isTrue);
      expect(find.text('عرفني على شغلك'), findsOneWidget);
      // None of it reached the user's own.
      expect(crm.contacts, isEmpty);
      expect(api.tables['activities'], isEmpty);
      expect(api.tables['followups'], isEmpty);
      expect(asked, isEmpty);
    }, variant: windows);
  }

  testWidgets('what linking does is said before there is a code', (t) async {
    t.view
      ..physicalSize = const Size(1100, 760)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var linked = false;
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: BeforeLink(onLink: () => linked = true)),
        ),
      ),
    );
    expect(find.textContaining('جهازك إنت بس'), findsOneWidget);
    if (_pictures != null) {
      await expectLater(
        find.byType(BeforeLink),
        matchesGoldenFile(Uri.file('$_pictures/before.png')),
      );
    }
    await t.tap(find.text('تمام، اربط الواتساب'));
    expect(linked, isTrue);
  }, variant: windows);

  test('two devices never send one customer the same message', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await link();
    await pumpEventQueue();
    final here = Broadcaster(crm, hub, MetaHub(crm));
    await here.create(to: crm.contacts, body: 'x', everySeconds: 30, daily: 50);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    here.pause();
    int sent() => asked.where((a) => a.startsWith('send')).length;
    expect(sent(), 1);

    // As if this were another computer that opened the same message.
    final there = Broadcaster(crm, hub, MetaHub(crm));
    await there.load();
    there.start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(there.running, isFalse);
    expect(there.note, contains('جهاز تاني'));
    expect(sent(), 1);

    // The one that sent it goes on.
    here.start();
    expect(here.running, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(here.running, isTrue);
    here.pause();
  });

  test('only what cannot be a program opens from a chat', () {
    expect(safeToOpen(r'C:\a\عرض.pdf'), isTrue);
    expect(safeToOpen('/a/b.DOCX'), isTrue);
    for (final bad in [
      'a.exe',
      'invoice.pdf.exe',
      'a.lnk',
      'a.html',
      'a.docm',
      'a.exe.',
      'a.pdf ',
      'pdf',
    ]) {
      expect(safeToOpen('C:\\x\\$bad'), isFalse, reason: bad);
    }
  });

  test('an exported chat is read from a file', () {
    final got = sharedFile(
      'WhatsApp Chat with Mona.txt',
      Uint8List.fromList(utf8.encode('12/30/26, 9:00 - Mona: hi')),
    );
    expect(ChatExport.read(got!)!.lines.single.text, 'hi');
  });
}
