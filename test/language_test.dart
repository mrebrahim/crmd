import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/broadcaster.dart';
import 'package:sales_crm/desk.dart';
import 'package:sales_crm/guide.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/platform/folders.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/reply_watch.dart';
import 'package:sales_crm/sample.dart';
import 'package:sales_crm/text_utils.dart';
import 'package:sales_crm/ui/accounts_page.dart';
import 'package:sales_crm/ui/ai_key_page.dart';
import 'package:sales_crm/ui/assistant_page.dart';
import 'package:sales_crm/ui/by_hand_page.dart';
import 'package:sales_crm/ui/contact_form.dart';
import 'package:sales_crm/ui/contact_page.dart';
import 'package:sales_crm/ui/import_page.dart';
import 'package:sales_crm/ui/login.dart';
import 'package:sales_crm/ui/meta_page.dart';
import 'package:sales_crm/ui/onboarding.dart';
import 'package:sales_crm/ui/plan_page.dart';
import 'package:sales_crm/ui/questions_page.dart';
import 'package:sales_crm/ui/quote_pages.dart';
import 'package:sales_crm/ui/sections_page.dart';
import 'package:sales_crm/ui/welcome.dart';
import 'package:sales_crm/words.dart';

final _arabic = RegExp('[\u0600-\u06ff]');

/// Writes pictures of the English screens here when set, to be looked at.
final _pictures = Platform.environment['PICTURES'];

/// Files whose Arabic is not the program talking to its user.
const _notWords = {
  // The document a customer gets.
  'quote_pdf.dart',
};

/// The same, one by one: whole strings, or how they begin.
const _kept = [
  // Sent to customers.
  'لو مش عايز رسايل زي دي اكتب: وقف', 'حضرتك', '{الاسم}', '{الكود}',
  'عرض سعر ',
  // Said to the assistant.
  '(اللينك: ', '(رقم)', 'الاسم: ', 'اسمه عندنا: ', 'الشغل: ', 'ملاحظات: ',
  'البروفايل: ', 'الشات:', 'العميل', 'إحنا',
  // Starts in the database, or is saved in one piece with other words.
  'النور', 'جنيه', r'"$name" مش على ', 'ارفعه تاني من الرسايل الجاهزة',
  'الكمبيوتر', 'الموبايل',
  // How files that people import are read.
  'شرك|', 'وظيف|', 'mail|', 'مدين|', 'عنوان|', 'ملاحظ|', 'اسم|',
  '€پ', '°±', '\\u064b\\',
];

/// Every string of a source file, without what is put into it, and the
/// function it is given to.
List<(String, String)> _literals(String s) {
  final out = <(String, String)>[];
  final calls = [''];
  var i = 0;
  late void Function() text;
  void code({bool inside = false}) {
    var deep = 0;
    var word = '';
    while (i < s.length) {
      if (s.startsWith('//', i)) {
        i = s.indexOf('\n', i);
        continue;
      }
      final c = s[i];
      if (c == "'" || c == '"') {
        text();
        word = '';
        continue;
      }
      if (c == '{') deep++;
      if (c == '}' && deep-- == 0 && inside) return;
      if (c == '(') calls.add(word);
      if (c == ')') calls.removeLast();
      if (RegExp(r'\w').hasMatch(c)) {
        word = i > 0 && s[i - 1] == ' ' ? c : word + c;
      } else if (c != ' ') {
        word = '';
      }
      i++;
    }
  }

  text = () {
    final raw = i > 0 && s[i - 1] == 'r';
    final quote = s.startsWith(s[i] * 3, i) ? s[i] * 3 : s[i];
    final b = StringBuffer();
    i += quote.length;
    while (!s.startsWith(quote, i)) {
      if (!raw && s[i] == r'\') {
        b.write(s.substring(i, i + 2));
        i += 2;
      } else if (!raw && s.startsWith(r'${', i)) {
        i += 2;
        code(inside: true);
        i++;
        b.write(r'$x');
      } else {
        b.write(s[i++]);
      }
    }
    i += quote.length;
    out.add((raw ? 'RegExp' : calls.last, '$b'));
  };
  code();
  return out;
}

/// Everything on the screen that says something, also to who cannot see it.
List<String> _said(WidgetTester t) => [
  for (final w in t.allWidgets)
    ...switch (w) {
      RichText() => [w.text.toPlainText()],
      EditableText() => [w.controller.text],
      Tooltip() => [?w.message],
      Semantics() => [?w.properties.label, ?w.properties.hint],
      _ => const <String>[],
    },
];

/// What customers get as it is, wherever it is quoted, and the way back.
const _sent = [wayOut, 'العربية'];

void _onlyEnglish(WidgetTester t, String where) {
  final left = {
    for (final s in _said(t))
      if (_arabic.hasMatch(_sent.fold(s, (s, x) => s.replaceAll(x, '')))) s,
  };
  expect(left, isEmpty, reason: where);
}

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => '$path/files';
}

class _Quiet extends Reminders {
  @override
  Future<void> init(void Function(String contactId) onTap) async {}
  @override
  Future<void> askPermission() async {}
  @override
  Future<void> sync(List<FollowUp> f, Map<String, Contact> c) async {}
  @override
  Future<void> replySeen(String contactId) async {}
}

class _NoMemory extends WatchMemory {
  @override
  Future<Map<String, dynamic>?> read() async => null;
  @override
  Future<void> write(Map<String, dynamic> all) async {}
}

void main() {
  late Directory folder;

  setUpAll(() async {
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
    // The real letters, so that what does not fit is noticed.
    final cairo = FontLoader('Cairo');
    for (final f in ['400Regular', '600SemiBold', '700Bold']) {
      cairo.addFont(
        File('assets/fonts/Cairo_$f.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      );
    }
    await cairo.load();
    if (_pictures == null) return;
    final root = File(Platform.resolvedExecutable).parent.path.split('/bin/');
    await (FontLoader('MaterialIcons')..addFont(
          File(
            '${root.first}/bin/cache/artifacts/material_fonts/'
            'MaterialIcons-Regular.otf',
          ).readAsBytes().then(ByteData.sublistView),
        ))
        .load();
  });

  setUp(() {
    folder = Directory.systemTemp.createTempSync('language');
    PathProviderPlatform.instance = _Paths(folder.path);
  });

  tearDown(() {
    language.value = Lang.ar;
    languageFixed = false;
    folder.deleteSync(recursive: true);
  });

  Future<void> picture(String name) async {
    if (_pictures == null) return;
    await expectLater(
      find.byType(App).first,
      matchesGoldenFile(Uri.file('$_pictures/$name.png')),
    );
  }

  Future<(Sample, Desk)> open(
    WidgetTester t,
    Size size, {
    Widget Function(Widget home)? gate,
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sample = (await t.runAsync(() => Sample.make(_Quiet())))!;
    final desk = Desk();
    await t.pumpWidget(
      App(
        crm: sample.crm,
        hub: sample.hub,
        meta: sample.meta,
        replies: sample.replies,
        launcher: SampleLauncher(),
        guide: Guide(welcomed: true, trusted: true, keep: false),
        desk: desk,
        onSignOut: () async {},
        gate: gate ?? (home) => home,
      ),
    );
    await t.pumpAndSettle();
    return (sample, desk);
  }

  Future<void> close(WidgetTester t, Sample sample) async {
    await t.pumpWidget(const SizedBox());
    sample.dispose();
  }

  /// Goes down the page, so that all of it is seen.
  Future<void> all(WidgetTester t, String where) async {
    _onlyEnglish(t, where);
    for (var i = 0; i < 6; i++) {
      final page = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      if (page.evaluate().isEmpty) return;
      await t.drag(page.last, const Offset(0, -400), warnIfMissed: false);
      await t.pumpAndSettle();
      _onlyEnglish(t, where);
    }
  }

  Future<void> pages(WidgetTester t, Sample sample, String size) async {
    final crm = sample.crm;
    await crm.saveKnowledge(null, 'Prices', 'The package is 100');
    await crm.saveQuestion(null, 'Where are you?', '');
    final mona = crm.contact(sample.mona)!;
    final tarek = await crm.saveContact(null, {
      'name': 'Tarek',
      'tiktok': 'tarek',
    });
    final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
    for (final (name, page) in <(String, Widget)>[
      ('settings', const AccountsPage()),
      ('assistant', const AssistantPage()),
      ('questions', const QuestionsPage()),
      ('meta', const MetaPagesPage()),
      ('plan', const PlanPage()),
      ('key', const AiKeyPage()),
      ('quotes', const QuotesPage()),
      ('sections', const SectionsPage()),
      ('import', const ImportPage()),
      ('onboarding', const OnboardingPage()),
      ('customer', ContactPage(id: mona.id)),
      ('new customer', const ContactForm()),
      ('welcome', WelcomePage(onDone: () {})),
      ('by hand', ByHandPage(to: [tarek], body: 'Hi', memory: _NoMemory())),
    ]) {
      navigator.push(MaterialPageRoute<void>(builder: (_) => page)).ignore();
      await t.pumpAndSettle();
      await picture('$size-$name');
      await all(t, '$name at $size');
      navigator.pop();
      await t.pumpAndSettle();
    }
  }

  testWidgets('no Arabic is left on a computer in English', (t) async {
    language.value = Lang.en;
    final (sample, desk) = await open(t, const Size(1100, 700));
    expect(
      Directionality.of(t.element(find.byType(Scaffold).first)).name,
      'ltr',
    );
    for (var i = 0; i < 6; i++) {
      desk.go(i);
      await t.pumpAndSettle();
      await picture('wide-place$i');
      await all(t, 'place $i');
    }
    desk.go(1);
    desk.open(sample.mona);
    await t.pumpAndSettle();
    expect(
      find.text("I saw your ad and I'd like to know more"),
      findsOneWidget,
    );
    await picture('wide-chat');
    _onlyEnglish(t, 'chat');
    // Own messages are on the right in both languages.
    final own = t.getCenter(find.text('Hi, welcome!')).dx;
    expect(own, greaterThan(t.getCenter(find.text('Hello')).dx));
    await t.tap(find.textContaining('Set status:'));
    await t.pumpAndSettle();
    await all(t, 'rating');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await pages(t, sample, 'wide');
    await close(t, sample);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('no Arabic is left on a phone in English', (t) async {
    language.value = Lang.en;
    final (sample, _) = await open(t, const Size(360, 740));
    for (final label in ['Today', 'Customers', 'WhatsApp']) {
      await t.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await t.pumpAndSettle();
      await picture('narrow-$label');
      await all(t, label);
    }
    await pages(t, sample, 'narrow');
    await close(t, sample);
  });

  testWidgets('the sign-in page switches at once, and it is remembered', (
    t,
  ) async {
    final (sample, _) = await open(
      t,
      const Size(360, 740),
      gate: (_) => const LoginPage(),
    );
    await t.enterText(find.byType(TextField).first, 'a@b.c');
    expect(find.text('ابدأ مجاناً'), findsNothing);
    await t.runAsync(() async {
      await t.tap(find.text('English'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    await picture('narrow-login');
    expect(find.text('Zabonak'), findsOneWidget);
    // Its own name for the other one is all the Arabic there is.
    expect(_said(t).where((s) => _arabic.hasMatch(s)).toSet(), {'العربية'});
    // What was typed is still there.
    expect(find.text('a@b.c'), findsOneWidget);

    language.value = Lang.ar;
    await t.runAsync(() => loadLanguage(const []));
    expect(language.value, Lang.en);
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.text('العربية'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(find.text('زبونك'), findsOneWidget);
    await close(t, sample);
  });

  testWidgets('settings switch the page that is open', (t) async {
    final (sample, desk) = await open(t, const Size(1100, 700));
    desk.go(5);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('English'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.runAsync(() async {
      await t.tap(find.text('English'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    // The side menu, which nothing else would have drawn again.
    expect(find.text('Broadcast'), findsOneWidget);
    await close(t, sample);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  test('--lang wins over what was picked, and holds', () async {
    await chooseLanguage(Lang.ar);
    await loadLanguage(['--inside=123', '--lang=en']);
    expect(language.value, Lang.en);
    expect(languageFixed, isTrue);
    await chooseLanguage(Lang.ar);
    expect(language.value, Lang.en);

    // Only for that run.
    languageFixed = false;
    await loadLanguage(['--inside=123']);
    expect(language.value, Lang.ar);
    // Anything else is as if it was not said.
    await loadLanguage(['--lang=fr']);
    expect(language.value, Lang.ar);
    expect(languageFixed, isFalse);
  });

  test('a broken file of the choice is Arabic', () async {
    final file = File('${(await privateFolder()).path}/language.json');
    await file.create(recursive: true);
    await file.writeAsString('{');
    await loadLanguage(const []);
    expect(language.value, Lang.ar);
    await file.writeAsString(jsonEncode({'language': 'en'}));
    await loadLanguage(const []);
    expect(language.value, Lang.en);
  });

  test('what is saved stays Arabic and is only shown in English', () {
    language.value = Lang.en;
    final c = Contact.fromMap({
      'id': '1',
      'name': Contact.noName,
      'status': 'inbox',
      'created_at': '2026-01-01T00:00:00Z',
    });
    expect(c.name, 'عميل واتساب');
    expect(c.nameless, isTrue);
    expect(c.shownName, 'WhatsApp customer');
    expect(fillIn('Hi $nameSlot', c, '1'), contains('حضرتك'));
    for (final s in [
      ...sources,
      for (final (name, _) in OnboardingPage.sectors) name,
      OnboardingPage.other,
      'اتبعتت رسالة',
      'متابعة تلقائية: Prices',
      'رد تلقائي: Hello\nthere',
      'رسالة جماعية · كود 12345',
      'رسالة جماعية بإيدك · كود 12345',
      'رد عليه 5 مرات النهارده. كمّل إنت',
      '"a.pdf" مش على الموبايل ده. ارفعه تاني من الرسايل الجاهزة',
      'Likes blue\nرقم تاني: 0100',
    ]) {
      expect(shown(s), isNot(matches(_arabic)), reason: s);
    }
    expect(shown('كلام كتبه المستخدم'), 'كلام كتبه المستخدم');
    // The last ones are the user's own.
    expect(shown('رد تلقائي: Hello\nthere'), 'Automatic reply: Hello\nthere');
    language.value = Lang.ar;
    expect(shown('واتساب'), 'واتساب');
    expect(c.shownName, 'عميل واتساب');
  });

  test('dates follow the language', () {
    final now = DateTime.now();
    final at = DateTime(now.year, now.month, now.day, 17, 5);
    expect(formatWhen(at), startsWith('النهارده'));
    language.value = Lang.en;
    expect(formatWhen(at), 'Today 5:05 PM');
  });

  test('every Arabic word of the program has an English one', () {
    final missing = <String>[];
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/').substring(4);
      if (!path.endsWith('.dart') || _notWords.contains(path)) continue;
      for (final (call, text) in _literals(f.readAsStringSync())) {
        if (!_arabic.hasMatch(text)) continue;
        if (const {'tr', 'Words', 'RegExp'}.contains(call)) continue;
        // Letters, for searching and reading numbers.
        if (text.trim().length == 1) continue;
        if (_kept.any(
          (k) => text == k || k.contains(RegExp(r'\W$')) && text.startsWith(k),
        )) {
          continue;
        }
        // Saved, and shown through the one table.
        language.value = Lang.en;
        if (!_arabic.hasMatch(shown(text.replaceAll(RegExp(r'\$\w+'), '5')))) {
          continue;
        }
        missing.add('$path: $text');
      }
    }
    expect(missing, isEmpty, reason: missing.join('\n'));
  });
}
