import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sales_crm/device_files.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/assistant.dart';
import 'package:sales_crm/auto_reply.dart';
import 'package:sales_crm/autopilot.dart';
import 'package:sales_crm/broadcaster.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/chats.dart';
import 'package:sales_crm/meta_hub.dart';
import 'package:sales_crm/models.dart';
import 'package:sales_crm/chat_cache.dart';
import 'package:sales_crm/chat_export.dart';
import 'package:sales_crm/finder.dart' show FinderMemory;
import 'package:sales_crm/chat_media.dart';
import 'package:sales_crm/recorder.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/reply_watch.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/ui/assistant_page.dart';
import 'package:sales_crm/ui/by_hand_page.dart';
import 'package:sales_crm/ui/chat_view.dart';
import 'package:sales_crm/ui/common.dart';
import 'package:sales_crm/ui/import_page.dart';
import 'package:sales_crm/ui/loading_page.dart';
import 'package:sales_crm/ui/result_sheet.dart';
import 'package:sales_crm/ui/video_page.dart';
import 'package:sales_crm/wa_hub.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    show
        VideoCreationOptions,
        VideoEvent,
        VideoEventType,
        VideoPlayerPlatform,
        VideoViewOptions;

import 'fake_api.dart';

class FakeLauncher extends Launcher {
  final opened = <String>[];

  @override
  Future<void> call(Contact c) async => opened.add('tel ${c.phone}');

  @override
  Future<void> open(Uri uri) async => opened.add('$uri');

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
  final replies = <String>[];
  @override
  Future<void> reply(Contact c, String title, String body) async =>
      replies.add('$title: $body');
  @override
  Future<void> replySeen(String contactId) async => replies.add('seen');
  final told = <String>[];
  @override
  Future<void> tell(Contact c, String title, String body) async =>
      told.add('$title: $body');
}

class FakeMemory extends WatchMemory {
  Map<String, dynamic>? kept;
  @override
  Future<Map<String, dynamic>?> read() async => kept;
  @override
  Future<void> write(Map<String, dynamic> all) async => kept = all;
}

class FakeFinds extends FinderMemory {
  Map<String, dynamic>? kept;
  @override
  Future<Map<String, dynamic>?> read() async => kept;
  @override
  Future<void> write(Map<String, dynamic> all) async => kept = all;
}

class FakeCache implements ChatCache {
  final kept = <String, List<Map<String, dynamic>>>{};
  @override
  String get accountId => '';
  @override
  Future<List<Map<String, dynamic>>?> read(String chatId) async => kept[chatId];
  @override
  Future<void> write(String chatId, List<Map<String, dynamic>> m) async =>
      kept[chatId] = m;
  @override
  Future<void> clear() async => kept.clear();

  bool all = true;
  @override
  Future<List<String>> ids() async => kept.keys.toList();
  @override
  Future<bool> prepared() async => all;
  @override
  Future<void> markPrepared([bool done = true]) async => all = done;

  final old = <String, List<Map<String, dynamic>>>{};
  @override
  Future<List<Map<String, dynamic>>> readOld(String chatId) async =>
      old[chatId] ?? const [];
  @override
  Future<void> writeOld(String chatId, List<Map<String, dynamic>> m) async =>
      old[chatId] = m;
  @override
  Future<void> clearOld() async => old.clear();
}

class FakeVideo extends VideoPlayerPlatform with MockPlatformInterfaceMixin {
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 65),
      size: const Size(320, 240),
    ),
  );
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  final played = <String>[];
  @override
  Future<void> play(int playerId) async => played.add('play');
  @override
  Future<void> pause(int playerId) async => played.add('pause');
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> dispose(int playerId) async {}
}

class FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  FakePaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => path;
}

class FakeRecorder implements Recorder {
  FakeRecorder(this.done);
  final List<String> done;

  @override
  Future<bool> start({required bool opus}) async {
    done.add('start $opus');
    return true;
  }

  @override
  Future<Recording?> stop() async => (
    name: 'voice.ogg',
    mime: 'audio/ogg; codecs=opus',
    bytes: Uint8List.fromList([1, 2, 3]),
    voice: true,
  );

  @override
  Future<void> cancel() async => done.add('cancel');
  @override
  Future<void> dispose() async {}
}

class FakePicker extends Picker {
  FakePicker(String name, List<int> bytes)
    : _files = [(name: name, bytes: Uint8List.fromList(bytes))];
  final List<Picked> _files;

  @override
  Future<List<Picked>> camera() async => _files;
  @override
  Future<List<Picked>> file() async => _files;
  @override
  Future<List<Picked>> lost() async => [];
}

void main() {
  late FakeApi api;
  late FakeFiles files;
  late Crm crm;
  late FakeLauncher launcher;
  late WhatsAppHub hub;
  late MetaHub meta;
  late ReplyWatch replies;
  late FakeMemory memory;
  late List<String> asked;

  setUpAll(() => initializeDateFormatting('ar'));
  setUp(() async {
    api = FakeApi();
    files = FakeFiles();
    crm = Crm(api, FakeReminders(), files: files);
    launcher = FakeLauncher();
    hub = WhatsAppHub(crm, supported: false);
    meta = MetaHub(crm);
    memory = FakeMemory();
    replies = ReplyWatch(crm, hub, meta, memory: memory);
    asked = [];
  });

  /// Finds [text] further down the page and taps it.
  Future<void> reach(WidgetTester t, String text) async {
    await t.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pumpAndSettle();
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  Future<Contact> customer() =>
      crm.saveContact(null, {'name': 'أحمد', 'phone': '201012345678'});

  final shared = SharedChats();
  final finds = FakeFinds();
  Future<void> start0(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      App(
        crm: crm,
        hub: hub,
        meta: meta,
        replies: replies,
        shared: shared,
        finds: finds,
        launcher: launcher,
        onSignOut: () async {},
        gate: (home) => home,
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> start(WidgetTester tester) async {
    await start0(tester);
    await tester.pumpAndSettle();
  }

  Future<void> openPicker(WidgetTester t, Picker picker) async {
    final context = t.element(find.byType(NavigationBar));
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => ImportPage(picker: picker)),
    ).ignore();
    await t.pumpAndSettle();
  }

  testWidgets('a photo becomes leads once the doubtful ones are checked', (
    t,
  ) async {
    await customer();
    api.onAssistant = (body) async {
      expect(body['action'], 'leads');
      expect(body['mime'], 'image/png');
      Map<String, dynamic> lead(String name, String phone, bool sure) => {
        'name': name,
        'phone': phone,
        'company': '',
        'job': '',
        'city': '',
        'about': '',
        'sure': sure,
      };
      return {
        'leads': [
          lead('أحمد تاني', '01012345678', true),
          lead('منى', '٠١١١٢٣٤٥٦٧٨', true),
          lead('منى مكررة', '01112345678', true),
          lead('سارة', '0122345678', true),
          lead('', '01512345678', false),
        ],
      };
    };
    await start(t);
    await t.tap(find.byTooltip('عملاء من صورة أو ملف'));
    await t.pumpAndSettle();
    expect(find.text('صوّر دلوقتي'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();

    await openPicker(
      t,
      FakePicker('a.png', [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
    );
    await t.tap(find.text('صوّر دلوقتي'));
    await t.pumpAndSettle();
    expect(find.textContaining('متسجل قبل كده: أحمد'), findsOneWidget);
    expect(find.textContaining('متكرر'), findsOneWidget);
    expect(find.textContaining('فيه 2 محتاجين مراجعة'), findsOneWidget);
    expect(find.text('ضيف كـ Lead (1)'), findsOneWidget);

    await t.tap(find.text('سارة'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'الرقم'), '01223456789');
    await t.pumpAndSettle();
    await t.tap(find.text('تمام'));
    await t.pumpAndSettle();
    await t.tap(find.text('ضيف كـ Lead (2)'));
    await t.pumpAndSettle();
    expect(crm.contacts.length, 3);
    expect(crm.byPhone('201223456789')!.status, Status.lead);
    expect(crm.byPhone('201112345678')!.name, 'منى');
  });

  testWidgets('a CSV file is read without the AI, and columns can change', (
    t,
  ) async {
    await start(t);
    await openPicker(
      t,
      FakePicker(
        'a.csv',
        utf8.encode('الاسم,المندوب,موبايل\nمنى,حسن,01112345678\n'),
      ),
    );
    await t.tap(find.text('ملف Excel أو CSV'));
    await t.pumpAndSettle();
    expect(find.text('منى'), findsOneWidget);
    await t.tap(find.text('الاسم').last);
    await t.pumpAndSettle();
    await t.tap(find.text('المندوب').last);
    await t.pumpAndSettle();
    await t.tap(find.text('ضيف كـ Lead (1)'));
    await t.pumpAndSettle();
    expect(crm.contacts.single.name, 'حسن');
  });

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

  Future<WaSession> link({ChatCache? cache}) async {
    await crm.saveAccount(null, {
      'name': 'كورسات',
      'color': 0xFF2563EB,
      'whatsapp_app': 'any',
    });
    await crm.load();
    final session = WaSession(crm.accounts.single.id, cache: cache);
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

  /// A Page whose Messenger has [chats]; what is asked of it is recorded.
  List<Map<String, dynamic>> page(List<Map<String, dynamic>> chats) {
    final requests = <Map<String, dynamic>>[];
    api.onMeta = (body) async {
      requests.add(body);
      return switch (body['action']) {
        'connect' => () {
          api.tables['meta_pages']!.add({
            'page_id': '1',
            'name': 'بوند',
            'instagram': 'bond',
            'account_id': null,
            'active': false,
          });
          return {'pages': 1};
        }(),
        'chats' => {'chats': chats, 'problems': <Object>[]},
        'messages' => {
          'messages': [
            {
              'id': 'm1',
              'fromMe': false,
              'kind': 'chat',
              'text': 'بكام؟',
              't': DateTime.now().millisecondsSinceEpoch ~/ 1000,
            },
          ],
        },
        'send' when '${body['text']}'.contains('متأخر') => throw ChatFailure(
          metaProblem('window', null),
          elsewhere: true,
        ),
        _ => <String, dynamic>{},
      };
    };
    return requests;
  }

  Map<String, dynamic> metaChat(String id, String name, {String? username}) => {
    'id': id,
    'name': name,
    'username': username,
    't': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'unread': 0,
    'last': {'fromMe': false, 'kind': 'chat', 'text': 'بكام؟'},
  };

  void push(WaSession s, List<Map<String, dynamic>> chats) =>
      s.receive(jsonEncode({'type': 'chats', 'chats': chats}));

  testWidgets('a WhatsApp chat becomes a customer: read, reply, call, rate', (
    t,
  ) async {
    final session = await link();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await start(t);
    await t.tap(find.text('عملاء جداد: 1'));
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
    await t.pump();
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

  testWidgets('those already talked to are apart from the rest', (t) async {
    final session = await link();
    push(session, [
      chat('1@lid', '201012345671', 'منى', 1700000000),
      {...chat('2@lid', '201012345672', 'علي', 1700000000), 'replied': true},
      {...chat('3@lid', '201012345673', 'سارة', 1700000000), 'unread': 0},
    ]);
    await start(t);
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.text('لسه متواصلتش 2'));
    await t.pumpAndSettle();
    expect(find.text('علي'), findsNothing);
    await t.tap(find.text('مش مقروء 1'));
    await t.pumpAndSettle();
    expect(find.text('منى'), findsOneWidget);
    expect(find.text('سارة'), findsNothing);
    await t.tap(find.text('اتواصلت 1'));
    await t.pumpAndSettle();
    expect(find.text('علي'), findsOneWidget);
    // An answer from outside the app counts, and stays once seen.
    push(session, [
      {...chat('1@lid', '201012345671', 'منى', 1700000001), 'replied': true},
    ]);
    push(session, [chat('1@lid', '201012345671', 'منى', 1700000002)]);
    await t.pumpAndSettle();
    expect(find.text('اتواصلت 2'), findsOneWidget);
  });

  testWidgets('a broadcast goes to the chosen ones, spaced, once each', (
    t,
  ) async {
    final session = await link();
    push(session, [
      chat('1@lid', '201012345671', 'منى', 1700000000),
      chat('2@lid', '201012345672', 'علي', 1700000000),
      chat('3@lid', '201012345673', 'سارة', 1700000000),
    ]);
    await t.pump();
    for (final c in crm.contacts) {
      await crm.saveContact(c.id, {
        'status': c.name == 'سارة' ? 'lead' : 'negotiation',
      });
    }
    await start(t);
    await t.tap(find.byTooltip('رسالة جماعية'));
    await t.pumpAndSettle();
    await t.tap(find.text('Negotiation 2'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'أهلاً {الاسم} كودك {الكود}');
    await t.drag(find.byType(ListView).first, const Offset(0, -900));
    await t.pumpAndSettle();
    await t.tap(find.text('راجع وابدأ (2)'));
    await t.pumpAndSettle();
    await t.tap(find.text('ابدأ'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    List<String> sent() => asked.where((a) => a.startsWith('send')).toList();
    expect(sent(), hasLength(1));
    expect(sent().single, matches(RegExp(r'كودك \d{5}.*وقف')));
    expect(find.textContaining('اتبعتت: 1'), findsOneWidget);

    // Leaving off and going on neither hurries nor repeats.
    await t.tap(find.text('وقّف مؤقتاً'));
    await t.pump();
    await t.tap(find.text('كمّل'));
    await t.pump(const Duration(seconds: 5));
    expect(sent(), hasLength(1));
    final rows = api.tables['broadcast_targets']!;
    expect(rows.map((r) => r['code']).toSet(), hasLength(2));
    await t.tap(find.text('الغي الباقي'));
    await t.pumpAndSettle();
    await t.tap(find.text('الغي الباقي').last);
    await t.pumpAndSettle();
    expect(find.text('تبعت لمين؟'), findsOneWidget);
  });

  test(
    'a broadcast skips who said stop and keeps to the daily limit',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final session = await link();
      push(session, [
        chat('1@lid', '201012345671', 'منى', 1700000000),
        chat('2@lid', '201012345672', 'علي', 1700000000),
      ]);
      await pumpEventQueue();
      final b = Broadcaster(crm, hub, meta);
      final answer = session.run!;
      session.run = (script) async {
        if (!script.contains("'open'")) return answer(script);
        session.receive(
          jsonEncode({
            'type': 'reply',
            'request': int.parse(
              RegExp(r'call\((\d+)').firstMatch(script)![1]!,
            ),
            'value': [
              {
                'id': 'x',
                'fromMe': false,
                'kind': 'chat',
                'text': script.contains('1@lid') ? 'وقف' : 'تمام',
                't': 1,
              },
            ],
          }),
        );
      };
      final mona = crm.contacts.firstWhere((c) => c.name == 'منى');
      final ali = crm.contacts.firstWhere((c) => c.name == 'علي');
      await b.create(to: [mona, ali], body: 'x', everySeconds: 30, daily: 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      b.pause();
      expect(b.current!.targets.map((t) => t.state), [
        TargetState.skipped,
        TargetState.sent,
      ]);
      expect(crm.contact(mona.id)!.noBroadcast, isTrue);
      expect(b.canReach(crm.contact(mona.id)!), isFalse);
      expect(asksToStop('وقف الرسايل'), isTrue);
      expect(asksToStop('وقف عندي الجهاز'), isFalse);
    },
  );

  test(
    'a broadcast goes out on the chosen app, and on Meta for a day',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final session = await link();
      push(session, [chat('1@lid', '201012345671', 'علي', 1700000000)]);
      final requests = page([
        metaChat('messenger:9', 'منى'),
        metaChat('instagram:5', 'سارة', username: 'sara'),
        {...metaChat('messenger:7', 'قديم'), 't': 1700000000},
      ]);
      await meta.connect('TOKEN');
      await crm.setPageActive(crm.metaPages.single, true);
      await pumpEventQueue();
      final b = Broadcaster(crm, hub, meta);
      Contact who(String name) =>
          crm.contacts.firstWhere((c) => c.name == name);
      expect(b.channelOf(who('علي')), Channel.whatsapp);
      expect(b.channelOf(who('منى')), Channel.messenger);
      expect(b.channelOf(who('سارة')), Channel.instagram);
      expect(b.canReach(who('منى')), isTrue);
      expect(b.canReach(who('قديم')), isFalse);
      // Known from both, she still gets one message.
      await crm.saveContact(who('منى').id, {'phone': '201012345671'});
      expect(b.channelOf(who('منى')), Channel.whatsapp);
      await crm.saveContact(who('منى').id, {'phone': null});
      await b.create(
        to: [who('سارة')],
        body: 'عرض',
        everySeconds: 30,
        daily: 5,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      b.pause();
      final sent = requests.where((r) => r['action'] == 'send');
      expect(sent.single['chat'], 'instagram:5');
      expect(asked.where((a) => a.startsWith('send')), isEmpty);
      meta.pause();
    },
  );

  testWidgets('whoever it cannot reach is opened one by one', (t) async {
    await crm.load();
    await crm.saveContact(null, {'name': 'منى', 'tiktok': 'mona'});
    await crm.saveContact(null, {'name': 'علي', 'tiktok': 'ali'});
    await crm.saveContact(null, {'name': 'واتس', 'phone': '201012345671'});
    await crm.saveContact(null, {
      'name': 'هدى',
      'tiktok': 'hoda',
      'no_broadcast': true,
    });
    expect(crm.contacts.where((c) => byHand(c) != null), hasLength(2));
    Future<void> show() async {
      await t.pumpWidget(
        App(
          key: UniqueKey(),
          crm: crm,
          hub: hub,
          meta: meta,
          replies: replies,
          launcher: launcher,
          onSignOut: () async {},
          gate: (_) => ByHandPage(
            to: crm.contacts,
            body: 'أهلاً {الاسم}',
            memory: memory,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await show();
    expect(find.text('فاضل 2'), findsOneWidget);
    expect(find.text('بعتها، اللي بعده'), findsNothing);
    await t.tap(find.text('انسخ وافتح'));
    await t.pumpAndSettle();
    expect(launcher.opened.single, contains('tiktok أهلاً'));
    await t.tap(find.text('بعتها، اللي بعده'));
    await t.pumpAndSettle();
    expect(api.tables['activities']!.single['type'], 'tiktok');
    // The same one never comes up again for this message.
    await show();
    expect(find.text('فاضل 1'), findsOneWidget);
    await t.tap(find.text('تخطّى العميل ده'));
    await t.pumpAndSettle();
    expect(find.text('خلصت كل الناس'), findsOneWidget);
    expect(launcher.opened, hasLength(1));
  });

  group('answering by itself', () {
    late AutoReply auto;
    late WaSession session;
    late List<Map<String, dynamic>> said;
    late Map<String, dynamic> answer;
    late int suggested;
    late bool knows;
    int at([int ago = 60]) =>
        DateTime.now().millisecondsSinceEpoch ~/ 1000 - ago;

    Future<void> begin() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      session = await link();
      said = [
        {
          'id': 'q1',
          'fromMe': false,
          'kind': 'chat',
          'text': 'بكام؟',
          't': at(),
        },
      ];
      answer = {'reply': 'الكورس بـ 5,000 جنيه', 'sure': true};
      suggested = 0;
      knows = true;
      final other = session.run!;
      session.run = (script) async {
        if (!script.contains("'open'")) return other(script);
        final n = int.parse(RegExp(r'call\((\d+)').firstMatch(script)![1]!);
        scheduleMicrotask(
          () => session.receive(
            jsonEncode({'type': 'reply', 'request': n, 'value': said}),
          ),
        );
      };
      api.onAssistant = (body) async {
        suggested++;
        if (body['action'] == 'status') return {'alone': knows};
        expect(body['alone'], isTrue);
        return {...answer, 'alone': knows};
      };
      await crm.saveKnowledge(null, 'الأسعار', 'الكورس بـ ٥٠٠٠ جنيه');
      auto = AutoReply(
        crm,
        hub,
        meta,
        memory: memory,
        every: const Duration(days: 1),
      );
      addTearDown(auto.dispose);
      await auto.turn(true);
      // As if it was on since before the customer wrote.
      memory.kept!['since'] = at(1000);
      await auto.start();
      push(session, [chat('1@lid', '201012345671', 'منى', at())]);
      await pumpEventQueue();
    }

    List<String> sent() => asked.where((a) => a.startsWith('send')).toList();

    test('answers once from what it was taught', () async {
      await begin();
      await auto.look();
      expect(sent().single, contains('5,000'));
      expect(auto.today, 1);
      await auto.look();
      expect(sent(), hasLength(1));
      // Nor after the program was closed and opened.
      final later = AutoReply(crm, hub, meta, memory: memory);
      addTearDown(later.dispose);
      await later.start();
      expect(later.on, isTrue);
      await later.look();
      expect(sent(), hasLength(1));
    });

    test('is off until it is turned on, and skips what came before', () async {
      await begin();
      final fresh = AutoReply(crm, hub, meta, memory: FakeMemory());
      addTearDown(fresh.dispose);
      await fresh.start();
      expect(fresh.on, isFalse);
      await fresh.look();
      await fresh.turn(true);
      await fresh.look();
      expect(sent(), isEmpty);
      await auto.turn(false);
      await auto.look();
      expect(sent(), isEmpty);
    });

    test('leaves to the user what it is not sure of', () async {
      await begin();
      answer = {'reply': 'هتأكد وأرد عليك', 'sure': false};
      await auto.look();
      expect(sent(), isEmpty);
      expect(auto.left.single.why, contains('مش متأكد'));
      await auto.look();
      expect(suggested, 1);
    });

    test('sends nothing when the server has only the looser rules', () async {
      await begin();
      knows = false;
      await auto.look();
      expect(sent(), isEmpty);
      expect(auto.left, hasLength(1));
    });

    test('never sends a number nobody wrote', () async {
      await begin();
      answer = {'reply': 'ليك بـ 4500 بس', 'sure': true};
      await auto.look();
      expect(sent(), isEmpty);
      expect(auto.left.single.why, contains('رقم'));
    });

    test('keeps out while a person answers, and when told to stop', () async {
      await begin();
      said.insert(0, {
        'id': 'm',
        'fromMe': true,
        'kind': 'chat',
        'text': 'أهلا بيكي',
        't': at(120),
      });
      await auto.look();
      expect(suggested, 0);
      said = [
        {'id': 's', 'fromMe': false, 'kind': 'chat', 'text': 'وقف', 't': at()},
      ];
      final other = AutoReply(crm, hub, meta, memory: memory);
      addTearDown(other.dispose);
      await other.start();
      await other.look();
      expect(suggested, 0);
      expect(other.left.single.why, contains('وقف'));
      expect(sent(), isEmpty);
    });

    test('a reply that may not have arrived is never repeated', () async {
      await begin();
      final run = session.run!;
      session.run = (script) async {
        if (script.contains("'send'")) throw StateError('gone');
        return run(script);
      };
      await auto.look();
      expect(auto.left.single.why, contains('مش متأكد إن الرد اتبعت'));
      session.run = run;
      await auto.look();
      expect(sent(), isEmpty);
    });

    testWidgets('the switch says what it does and shows who is left', (
      t,
    ) async {
      await t.runAsync(begin);
      await t.runAsync(() => auto.turn(false));
      await t.pumpWidget(
        App(
          crm: crm,
          hub: hub,
          meta: meta,
          replies: replies,
          launcher: launcher,
          auto: auto,
          onSignOut: () async {},
          gate: (_) => const AssistantPage(),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('مقفول'), findsOneWidget);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(auto.on, isFalse);
      expect(find.textContaining('من غير ما تراجع الرد'), findsOneWidget);
      await t.tap(find.text('شغّل الرد'));
      await t.pumpAndSettle();
      expect(auto.on, isTrue);
      auto.left = [
        (
          contactId: crm.contacts.single.id,
          why: 'مش متأكد',
          at: DateTime.now(),
        ),
      ];
      await t.pump();
      await t.runAsync(() => auto.turn(false));
      await t.pumpAndSettle();
      expect(find.text('منى'), findsOneWidget);
      await t.tap(find.byTooltip('خلصته'));
      await t.pumpAndSettle();
      expect(find.text('منى'), findsNothing);
    });

    test('stops and says why when the assistant is not to be had', () async {
      await begin();
      api.onAssistant = (_) async =>
          throw ChatFailure(assistantProblem('limit'), code: 'limit');
      await auto.look();
      expect(auto.problem, contains('حد الـ AI'));
      expect(sent(), isEmpty);
    });
  });

  testWidgets('questions come from answered chats and wait for approval', (
    t,
  ) async {
    final session = await link();
    push(session, [
      {...chat('1@lid', '201012345671', 'منى', 1700000000), 'replied': true},
      chat('2@lid', '201012345672', 'علي', 1700000000),
    ]);
    final requests = <Map<String, dynamic>>[];
    final answer = session.run!;
    session.run = (script) async {
      if (!script.contains("'open'")) return answer(script);
      asked.add(script);
      final request = int.parse(RegExp(r'call\((\d+)').firstMatch(script)![1]!);
      final value = [
        {
          'id': 'q',
          'fromMe': false,
          'kind': 'chat',
          'text': 'رقمي 01012345678 بكام 5000؟',
          't': 1,
        },
      ];
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({'type': 'reply', 'request': request, 'value': value}),
        ),
      );
    };
    api.onAssistant = (body) async {
      requests.add(body);
      return switch (body['action']) {
        'collect' => {
          'questions': [
            {'question': 'بكام؟', 'answer': 'بـ 5000 يا فندم'},
          ],
        },
        'imagine' => {
          'questions': [
            {'question': 'فيه تقسيط؟', 'answer': ''},
          ],
        },
        _ => {'admin': false, 'ready': true, 'used': 3, 'limit': 1000},
      };
    };
    await start(t);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await reach(t, 'علّمه عن شغلك');
    await t.pumpAndSettle();
    expect(find.text('استخدمت 3 من 1000 طلب الشهر ده'), findsOneWidget);
    await t.tap(find.text('اجمعها من شاتاتك'));
    await t.pumpAndSettle();
    await t.tap(find.text('اجمع الأسئلة من الشاتات'));
    await t.pumpAndSettle();
    await t.tap(find.text('ابدأ'));
    await t.pumpAndSettle();
    final sent = requests.firstWhere((r) => r['action'] == 'collect')['chats'];
    expect((sent as List).single.single['text'], 'رقمي (رقم) بكام 5000؟');
    expect(find.text('محتاجة ردك (1)'), findsOneWidget);
    expect(
      api.tables['questions']!.where((q) => q['approved'] == true),
      isEmpty,
    );

    await t.tap(find.text('اعتمد الكل'));
    await t.pumpAndSettle();
    await t.tap(find.text('اعتمد'));
    await t.pumpAndSettle();
    expect(find.text('معتمدة (1)'), findsOneWidget);
    await t.tap(find.text('فيه تقسيط؟'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'أيوه على 3 شهور');
    await t.tap(find.text('اعتمد'));
    await t.pumpAndSettle();
    expect(find.text('معتمدة (2)'), findsOneWidget);
  });

  testWidgets('the assistant hears voice notes and drafts, not sends', (
    t,
  ) async {
    final session = await link();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    final answer = session.run!;
    session.run = (script) async {
      final request = int.parse(RegExp(r'call\((\d+)').firstMatch(script)![1]!);
      final Object value;
      if (script.contains("'open'")) {
        value = [
          {'id': 'v', 'fromMe': false, 'kind': 'ptt', 't': 1700000000},
        ];
      } else if (script.contains("'media'")) {
        value = base64Encode([79, 103, 103, 83]);
      } else {
        return answer(script);
      }
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({'type': 'reply', 'request': request, 'value': value}),
        ),
      );
    };
    final requests = <Map<String, dynamic>>[];
    api.onAssistant = (body) async {
      requests.add(body);
      return body['action'] == 'hear'
          ? {'text': 'بكام الباقة؟'}
          : {'reply': 'الباقة بـ 5000', 'sure': false};
    };
    await start(t);
    await t.tap(find.text('عملاء جداد: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('اقترح رد'));
    await t.pumpAndSettle();
    expect(find.text('بكام الباقة؟'), findsOneWidget);
    expect(find.text('الباقة بـ 5000'), findsOneWidget);
    expect(find.textContaining('راجع الرد'), findsOneWidget);
    expect(requests.map((r) => r['action']), ['hear', 'suggest']);
    expect(
      ((requests.last['chat'] as List).single as Map)['text'],
      '(🎤 فويس) بكام الباقة؟',
    );
    expect(asked.where((a) => a.startsWith('send')), isEmpty);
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
    await t.tap(find.text('عملاء جداد: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('01012345678'));
    await t.pumpAndSettle();
    await t.tap(find.text('الاسم مش باين. سجله'));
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
    expect(files.files.keys, [first.files.last.path]);
    expect(api.files, isEmpty);
    await crm.deleteTemplate(crm.templates.single);
    expect(files.files, isEmpty);
    expect(crm.templates, isEmpty);
  });

  testWidgets('linking a Page brings its customers, who can be answered', (
    t,
  ) async {
    final requests = page([
      metaChat('messenger:9', 'منى'),
      metaChat('instagram:5', 'سارة', username: 'sara'),
    ]);
    await start(t);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await reach(t, 'اربط صفحتك');
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'TOKEN');
    await t.tap(find.text('اربط'));
    await t.pumpAndSettle();
    // Nothing comes in before the Page is chosen.
    expect(crm.contacts, isEmpty);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(find.text('ماسنجر: شغال'), findsOneWidget);
    // Until the note at the bottom is gone.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('انستجرام bond: شغال'), findsOneWidget);
    expect(
      {for (final c in crm.contacts) c.name: c.text('source')},
      {'منى': 'ماسنجر', 'سارة': 'انستجرام'},
    );
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('عملاء جداد: 2'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    expect(find.text('بكام؟'), findsWidgets);

    final box = find.widgetWithText(TextField, 'رسالة على ماسنجر');
    await t.enterText(box, 'أهلا');
    await t.pump();
    await t.tap(find.byTooltip('ابعت'));
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(requests.where((r) => r['action'] == 'send').single, {
      'action': 'send',
      'page': '1',
      'chat': 'messenger:9',
      'text': 'أهلا',
    });
    expect(
      api.tables['activities']!.map((a) => a['type']),
      contains('messenger'),
    );

    // A refusal says why and keeps what was typed.
    await t.enterText(box, 'رد متأخر');
    await t.pump();
    await t.tap(find.byTooltip('ابعت'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('24 ساعة'), findsOneWidget);
    expect(find.text('انسخ وافتح'), findsOneWidget);
    await t.tap(find.text('إلغاء'));
    await t.pumpAndSettle();
    expect(find.text('رد متأخر'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 1));
    meta.pause();
  });

  test(
    'Page chats never double a customer or bring back a deleted one',
    () async {
      page([metaChat('instagram:5', 'سارة', username: 'Sara')]);
      await crm.load();
      await crm.saveContact(null, {'name': 'سارة علي', 'instagram': 'sara'});
      await meta.connect('TOKEN');
      await crm.setPageActive(crm.metaPages.single, true);
      await pumpEventQueue();
      expect(crm.contacts.single.name, 'سارة علي');
      expect(crm.contacts.single.metaId, 'instagram:5');
      await crm.deleteContact(crm.contacts.single.id);
      await meta.lookAll();
      await crm.load();
      expect(crm.contacts.single.status, Status.ignored);
      await crm.unlinkPage(crm.metaPages.single);
      expect(meta.sessions, isEmpty);
      expect(crm.contacts, hasLength(1));
    },
  );

  testWidgets('turning a Page off takes back only untouched customers', (
    t,
  ) async {
    page([metaChat('messenger:9', 'منى'), metaChat('messenger:8', 'هدى')]);
    await crm.load();
    await meta.connect('TOKEN');
    await crm.setPageActive(crm.metaPages.single, true);
    await start(t);
    expect(crm.contacts, hasLength(2));
    final mona = crm.contacts.firstWhere((c) => c.name == 'منى');
    await crm.saveContact(mona.id, {'status': 'qualified'});
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await t.tap(find.text('بوند'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(find.textContaining('(1)'), findsOneWidget);
    await t.tap(find.text('شيلهم'));
    await t.pumpAndSettle();
    expect(crm.contacts.single.name, 'منى');
    expect(meta.sessions, isEmpty);
    await meta.lookAll();
    expect(crm.contacts, hasLength(1));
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

  Future<void> account(String name) => crm.saveAccount(null, {
    'name': name,
    'color': 0xFF2447D8,
    'whatsapp_app': 'any',
  });

  test('without a plan only the first number and no Page runs', () async {
    await account('أول');
    await account('تاني');
    api.tables['meta_pages']!.add({
      'page_id': '1',
      'name': 'ص',
      'active': true,
    });
    api.onMeta = (_) async => {'chats': <Object>[], 'problems': <Object>[]};
    await crm.load();
    for (final a in crm.accounts) {
      hub.add(WaSession(a.id));
    }
    expect(meta.sessions, hasLength(1));
    expect(crm.canAddAccount, isTrue);

    api.plan['subscription'] = {
      'source': 'stripe',
      'until': '2020-01-01T00:00:00Z',
    };
    await crm.loadBilling();
    expect(crm.canAddAccount, isFalse);
    expect(hub.sessions.map((s) => s.accountId), [crm.accounts.first.id]);
    expect(meta.sessions, isEmpty);
    expect(crm.accounts, hasLength(2), reason: 'nothing is lost');
  });

  testWidgets('a new user names the business and gets a first number', (
    t,
  ) async {
    api.plan['profile'] = null;
    api.plan['subscription'] = null;
    await start(t);
    await t.enterText(find.byType(TextField), 'مطعم النور');
    await t.tap(find.text('مطاعم وكافيهات'));
    await t.pumpAndSettle();
    await t.tap(find.text('يلا نبدأ'));
    await t.pumpAndSettle();
    expect(api.plan['profile'], {
      'business': 'مطعم النور',
      'sector': 'مطاعم وكافيهات',
    });
    expect(crm.accounts.single.name, 'مطعم النور');
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('a second number leads to paying by card or InstaPay', (t) async {
    api.plan['subscription'] = null;
    await account('أول');
    await start(t);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await reach(t, 'ضيف أكونت');
    await t.tap(find.text('ادفع \$300 بالكارت'));
    await t.tap(find.text('شهري'));
    await t.pumpAndSettle();
    await t.tap(find.text('ادفع \$29 بالكارت'));
    final links = launcher.opened.map(Uri.parse).toList();
    expect(links.map((l) => l.path), ['/y', '/m']);
    expect(links.last.queryParameters['client_reference_id'], 'u1');

    await reach(t, 'ادفع بانستاباي');
    await t.tap(find.text('افتح انستاباي'));
    expect(launcher.opened.last, 'https://ipn.eg/x');
    await t.enterText(find.byType(TextField).first, 'منى');
    await t.enterText(find.byType(TextField).last, '778899');
    await t.ensureVisible(find.text('حوّلت، راجعوا الدفع'));
    await t.tap(find.text('حوّلت، راجعوا الدفع'));
    await t.pumpAndSettle();
    expect(api.payments.single['plan'], 'month');
    expect(find.text('تحويلك وصلنا وبيتراجع'), findsOneWidget);
  });

  testWidgets('an admin looks a payment up and approves it', (t) async {
    api.plan.addAll({'admin': true, 'waiting': 1});
    await api.addPayment({'plan': 'year', 'sender': 'منى', 'reference': '77'});
    await start(t);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await t.tap(find.text('تحويلات انستاباي'));
    await t.pumpAndSettle();
    expect(find.text('المرجع: 77'), findsOneWidget);
    await t.tap(find.text('وصلت'));
    await t.pumpAndSettle();
    expect(api.payments, hasLength(1), reason: 'asks first');
    await t.tap(find.text('وصلت، فعّل'));
    await t.pumpAndSettle();
    expect(api.plan['payment'], 'approved');
    expect(find.text('مفيش تحويلات مستنية'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, '١٥٠٠');
    await t.enterText(find.byType(TextField).last, '15000');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(crm.billing!.settings['egp_month'], 1500);
  });

  testWidgets('the free plan has no AI, but reads Excel and CSV', (t) async {
    api.plan['subscription'] = null;
    api.onAssistant = (_) async => fail('asked the AI');
    await start(t);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    expect(find.text('مفتاح الـ AI'), findsNothing);
    await reach(t, 'علّمه عن شغلك');
    expect(find.text('الاشتراك'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();

    await openPicker(t, FakePicker('a.csv', utf8.encode('a,01112345678\n')));
    await t.tap(find.text('صوّر دلوقتي'));
    await t.pumpAndSettle();
    expect(find.text('الاشتراك'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('ملف Excel أو CSV'));
    await t.pumpAndSettle();
    expect(find.text('ضيف كـ Lead (1)'), findsOneWidget);
  });

  testWidgets('the owner sets the key and the limit for everybody', (t) async {
    api.plan['admin'] = true;
    final state = <String, dynamic>{
      'admin': true,
      'ready': false,
      'used': 0,
      'limit': 1000,
      'problem': null,
      'users': [
        {'name': 'مطعم النور', 'used': 12},
      ],
    };
    final asked = <Map<String, dynamic>>[];
    api.onAssistant = (body) async {
      asked.add(body);
      if (body['action'] == 'connect') {
        state.addAll({'ready': true, 'provider': 'gemini'});
      }
      if (body['action'] == 'limit') state['limit'] = body['limit'];
      return {...state};
    };
    await start(t);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await t.tap(find.text('مفتاح الـ AI'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'KEY');
    await t.tap(find.text('احفظ المفتاح'));
    await t.pumpAndSettle();
    expect(find.text('شغال على Gemini'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '٥٠٠');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(asked.last, {'action': 'limit', 'limit': 500});
    await t.scrollUntilVisible(
      find.text('مطعم النور'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  Future<WaSession> openMona(WidgetTester t) async {
    final session = await link();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await start(t);
    await t.tap(find.text('عملاء جداد: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    asked.clear();
    return session;
  }

  testWidgets('a video is fetched in pieces, kept, and plays', (t) async {
    final session = await openMona(t);
    final folder = Directory.systemTemp.createTempSync('media');
    final before = ChatView.files;
    addTearDown(() {
      ChatView.files = before;
      folder.deleteSync(recursive: true);
    });
    ChatView.files = ChatMedia(folder: () async => folder);
    VideoPlayerPlatform.instance = FakeVideo();
    final film = Uint8List.fromList([
      for (var i = 0; i < 1000000; i++) i % 251,
    ]);
    final steps = <String>[];
    var broken = true;
    session.run = (script) async {
      final m = RegExp(
        r"__bridge\.call\((\d+), '(\w+)', (.*)\)$",
        dotAll: true,
      ).firstMatch(script)!;
      final args = jsonDecode(m[3]!) as Map<String, dynamic>;
      if (m[2] != 'open') steps.add(m[2]!);
      final answer = switch (m[2]) {
        'fetch' when broken => {'error': 'media_not_found'},
        'fetch' => {
          'value': {'size': film.length, 'mime': 'video/mp4'},
        },
        'piece' => {
          'value': base64Encode(
            film.sublist(args['from'] as int, args['to'] as int),
          ),
        },
        _ => {'value': m[2] == 'open' ? <Object>[] : null},
      };
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({'type': 'reply', 'request': int.parse(m[1]!), ...answer}),
        ),
      );
    };
    session.receive(
      jsonEncode({
        'type': 'message',
        'chat': '1@lid',
        'message': {
          'id': 'v',
          'fromMe': false,
          'kind': 'video',
          't': 1700000100,
          'size': film.length,
          'seconds': 65,
        },
      }),
    );
    await t.pumpAndSettle();
    final button = find.textContaining('🎬 فيديو');
    expect(find.text('🎬 فيديو  1:05 · 977 KB'), findsOneWidget);

    Future<void> tap() async {
      await t.tap(button);
      for (var i = 0; i < 20; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await tap();
    expect(find.textContaining('media_not_found'), findsOneWidget);
    expect(find.byType(VideoPage), findsNothing);
    broken = false;
    steps.clear();
    await tap();
    expect(steps, ['fetch', 'piece', 'piece', 'drop']);
    expect(find.byType(VideoPlayer), findsOneWidget);
    final file = folder.listSync(recursive: true).whereType<File>().single;
    expect(file.uri.pathSegments.last, 'video.mp4');
    expect(file.readAsBytesSync(), film);
    await t.tap(find.byTooltip('وقف'));
    await t.pump();
    expect(
      find.descendant(
        of: find.byType(VideoPage),
        matching: find.byIcon(Icons.play_circle),
      ),
      findsOneWidget,
    );
    Navigator.of(t.element(find.byType(VideoPage))).pop();
    await t.pumpAndSettle();
    steps.clear();
    await tap();
    expect(steps, isEmpty, reason: 'it is on the phone by now');
    expect(find.byType(VideoPlayer), findsOneWidget);
    Navigator.of(t.element(find.byType(VideoPage))).pop();
    await t.pumpAndSettle();
  });

  testWidgets('the AI finds the doctors, and a word is found anywhere', (
    t,
  ) async {
    finds.kept = null;
    final cache = FakeCache()
      ..kept['2@lid'] = [
        {
          'id': 'x',
          'fromMe': false,
          'kind': 'chat',
          'text': 'عندي عيادة اسنان، كلمني 01012345670',
          't': 1700000000,
        },
      ];
    final session = await link(cache: cache);
    final answer = session.run!;
    session.run = (script) async {
      if (!script.contains("'profile'")) return answer(script);
      final id = RegExp(r'call\((\d+)').firstMatch(script)![1];
      asked.add('profile');
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({
            'type': 'reply',
            'request': int.parse(id!),
            'value': script.contains('3@lid')
                ? {'name': 'سامي', 'about': 'طبيب أطفال', 'business': null}
                : {'about': 'Hey there! I am using WhatsApp.'},
          }),
        ),
      );
    };
    push(session, [
      chat('1@lid', '201012345671', 'منى', 1700000003),
      chat('2@lid', '201012345672', 'علي', 1700000002),
      chat('3@lid', '201012345673', 'سامي', 1700000001),
    ]);
    final sent = <Map<String, dynamic>>[];
    api.onAssistant = (body) async {
      sent.add(body);
      return {
        'found': [
          for (final p in body['people'] as List)
            if (RegExp('عيادة|طبيب').hasMatch(p['text'] as String))
              {'n': p['n'], 'sure': true, 'why': 'بيقول إنه دكتور'},
        ],
      };
    };
    await start(t);
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    // A word that only the chat has.
    await t.enterText(find.byType(TextField), 'عياده');
    await t.pumpAndSettle();
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('منى'), findsNothing);
    expect(find.text('في الشات'), findsOneWidget);
    expect(sent, isEmpty);
    // The same box asks the assistant.
    await t.enterText(find.byType(TextField), 'عايز دكاترة');
    await t.pumpAndSettle();
    await t.tap(find.text('دوّر بالـ AI على "عايز دكاترة"'));
    await t.pumpAndSettle();
    expect(sent.single['ask'], 'عايز دكاترة');
    expect(sent.single['people'], hasLength(3));
    expect(jsonEncode(sent), isNot(contains('01012345670')));
    expect(find.text('علي'), findsOneWidget);
    expect(find.text('بيقول إنه دكتور'), findsOneWidget);
    expect(find.text('سامي'), findsNothing);
    // The profiles of the others say more, and only they are asked about.
    await t.tap(find.text('اقرا بروفايلات 2 عميل'));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(sent, hasLength(2));
    expect(sent.last['people'], hasLength(1));
    expect(find.text('سامي'), findsOneWidget);
    expect(find.text('عايز دكاترة 2'), findsOneWidget);
    // Nothing new: nothing is spent.
    await t.tap(find.text('دوّر في الجديد'));
    await t.pumpAndSettle();
    expect(sent, hasLength(2));
    expect((finds.kept!['filters'] as List).single['found'], hasLength(2));
    // Off again, and a word of the profile is found as well.
    await t.tap(find.text('عايز دكاترة 2'));
    await t.pumpAndSettle();
    expect(find.text('منى'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'طبيب');
    await t.pumpAndSettle();
    expect(find.text('سامي'), findsOneWidget);
    expect(find.textContaining('في البروفايل: طبيب أطفال'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('the AI says which kinds of customers there are', (t) async {
    finds.kept = null;
    final session = await link(cache: FakeCache());
    push(session, [
      chat('1@lid', '201012345671', 'د. منى', 1700000004),
      chat('2@lid', '201012345672', 'د. علي', 1700000003),
      chat('3@lid', '201012345673', 'مستر سامي', 1700000002),
      chat('4@lid', '201012345674', 'هدى', 1700000001),
    ]);
    final sent = <Map<String, dynamic>>[];
    api.onAssistant = (body) async {
      sent.add(body);
      List<Object> named(String x) => [
        for (final p in body['people'] as List)
          if ((p['text'] as String).contains(x))
            {'n': p['n'], 'sure': true, 'why': 'من الاسم'},
      ];
      return {
        'groups': [
          {'name': 'مدرسين', 'people': named('مستر')},
          {'name': 'دكاترة وعيادات', 'people': named('د. ')},
        ],
      };
    };
    await start(t);
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.text('أقسام عملائي'));
    await t.pumpAndSettle();
    await t.tap(find.text('قسّم عملائي'));
    await t.pumpAndSettle();
    expect(sent.single['action'], 'sort');
    expect(sent.single['people'], hasLength(4));
    expect(find.text('مش واضح شغلهم إيه: 1'), findsOneWidget);
    expect(find.textContaining('قسّم الجداد'), findsNothing);
    // The largest first.
    expect(
      t.getTopLeft(find.text('دكاترة وعيادات')).dy,
      lessThan(t.getTopLeft(find.text('مدرسين')).dy),
    );
    expect(find.text('لسه متواصلتش مع 2'), findsOneWidget);
    // One who comes later is sorted alone, into what is there.
    push(session, [chat('5@lid', '201012345675', 'د. ليلى', 1700000005)]);
    await t.pumpAndSettle();
    await t.tap(find.text('قسّم الجداد (1)'));
    await t.pumpAndSettle();
    expect(sent.last['people'], hasLength(1));
    expect(sent.last['have'], contains('دكاترة وعيادات'));
    // A tap shows its customers.
    await t.tap(find.text('دكاترة وعيادات'));
    await t.pumpAndSettle();
    expect(find.text('دكاترة وعيادات 3'), findsOneWidget);
    expect(find.text('د. ليلى'), findsOneWidget);
    expect(find.text('د. منى'), findsOneWidget);
    expect(find.text('مستر سامي'), findsNothing);
    // Closing it keeps the sections.
    await t.ensureVisible(find.byTooltip('اقفل القسم'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('اقفل القسم'));
    await t.pumpAndSettle();
    expect(find.text('مستر سامي'), findsOneWidget);
    expect((finds.kept!['sections'] as Map)['groups'], hasLength(2));
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('a chat exported from WhatsApp joins the one here', (t) async {
    final cache = FakeCache();
    final session = await link(cache: cache);
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await start(t);
    final at = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    String line(DateTime d, String text) =>
        '${d.day}/${d.month}/${d.year}, ${d.hour}:'
        '${'${d.minute}'.padLeft(2, '0')} - $text\n';
    shared.value = [
      (
        name: 'WhatsApp Chat with منى.txt',
        text:
            line(DateTime(2023, 1, 20, 10), 'منى: أول رسالة') +
            line(DateTime(2023, 1, 20, 11), 'بوند: أهلا بيكي') +
            line(at, 'منى: بكام الكورس؟') +
            line(at.add(const Duration(hours: 1)), 'منى: مش المفروض تظهر'),
      ),
    ];
    await t.pumpAndSettle();
    expect(find.text('شات من الواتساب'), findsOneWidget);
    expect(find.textContaining('4 رسالة'), findsOneWidget);
    await t.tap(find.text('ضيفه للشات'));
    await t.pumpAndSettle();
    expect(cache.old['1@lid'], hasLength(4));
    expect(session.messages('1@lid')!.map((m) => (m.fromMe, m.text)), [
      (false, 'أول رسالة'),
      (true, 'أهلا بيكي'),
      (false, 'بكام الكورس؟'),
    ]);
    expect(find.text('أول رسالة'), findsOneWidget);
    // How to get there is told in the customer's menu.
    await t.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byWidgetPredicate((w) => w is PopupMenuButton),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('هات الشات القديم'));
    await t.pumpAndSettle();
    expect(find.textContaining('تصدير الدردشة'), findsOneWidget);
    await t.tap(find.text('افتح الواتساب'));
    await t.pumpAndSettle();
    expect(find.textContaining('تصدير الدردشة'), findsNothing);
    // Something else that was shared is said to be of no use.
    shared.value = [(name: 'x.txt', text: 'x')];
    await t.pumpAndSettle();
    expect(find.textContaining('مقدرتش أقرا شات'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('nobody waits for more than the chats that matter', (t) async {
    final cache = FakeCache()..all = false;
    final session = await link(cache: cache);
    await session.readKept();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await start0(t);
    expect(find.byType(LoadingPage), findsOneWidget);
    session.receive('{"type":"enough"}');
    await t.pump();
    expect(find.byType(LoadingPage), findsNothing);
    expect(find.byType(LoadingBar), findsOneWidget);
    expect(asked.last, startsWith('prepare '));
    expect(jsonDecode(asked.last.substring(8))['gentle'], isTrue);
  });

  testWidgets('what is new in a chat is got before it is opened', (t) async {
    final cache = FakeCache()
      ..kept['1@lid'] = [
        {'id': 'a', 'fromMe': false, 'kind': 'chat', 'text': 'a', 't': 100},
      ]
      ..kept['2@lid'] = [
        {'id': 'b', 'fromMe': false, 'kind': 'chat', 'text': 'b', 't': 200},
      ];
    final session = await link(cache: cache);
    await start(t);
    asked.clear();
    push(session, [
      chat('1@lid', '201012345678', 'منى', 150),
      chat('2@lid', '201012345679', 'علي', 200),
    ]);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    final got = asked.where((a) => a.startsWith('prefer ')).toList();
    expect(got, hasLength(1));
    expect(got.single, contains('"1@lid","bare":false'));
    expect(got.single, isNot(contains('2@lid')));
    // Not again for the same news.
    push(session, [chat('1@lid', '201012345678', 'منى', 150)]);
    await t.pump(const Duration(seconds: 6));
    expect(asked.where((a) => a.startsWith('prefer ')), hasLength(1));
  });

  testWidgets('a voice note plays from the phone, one at a time', (t) async {
    final session = await openMona(t);
    final folder = Directory.systemTemp.createTempSync('voice');
    final before = ChatView.files;
    addTearDown(() {
      ChatView.files = before;
      folder.deleteSync(recursive: true);
    });
    ChatView.files = ChatMedia(folder: () async => folder);
    final player = FakeVideo();
    VideoPlayerPlatform.instance = player;
    final steps = <String>[];
    session.run = (script) async {
      final m = RegExp(
        r"__bridge\.call\((\d+), '(\w+)', (.*)\)$",
        dotAll: true,
      ).firstMatch(script)!;
      if (m[2] != 'open') steps.add(m[2]!);
      final value = switch (m[2]) {
        'fetch' => {'size': 3, 'mime': 'audio/ogg; codecs=opus'},
        'piece' => base64Encode([1, 2, 3]),
        'open' => <Object>[],
        _ => null,
      };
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
    for (final id in ['a', 'b']) {
      session.receive(
        jsonEncode({
          'type': 'message',
          'chat': '1@lid',
          'message': {
            'id': id,
            'fromMe': false,
            'kind': 'ptt',
            't': id == 'a' ? 1700000100 : 1700000200,
            'seconds': 9,
          },
        }),
      );
    }
    await t.pumpAndSettle();
    expect(find.text('🎤 فويس  0:09'), findsNWidgets(2));
    Future<void> tap(Finder button) async {
      await t.ensureVisible(button);
      await t.pump();
      await t.tap(button);
      for (var i = 0; i < 20; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await tap(find.textContaining('🎤 فويس').first);
    expect(steps, ['fetch', 'piece', 'drop']);
    // The player itself starts with a pause.
    expect(player.played.last, 'play');
    expect(find.byIcon(Icons.pause_circle), findsOneWidget);
    await tap(find.textContaining('🎤 فويس').last);
    expect(player.played.last, 'play');
    expect(find.byIcon(Icons.pause_circle), findsOneWidget);
    steps.clear();
    await tap(find.textContaining('🎤 فويس').first);
    expect(steps, isEmpty, reason: 'it is on the phone by now');
    await tap(find.byIcon(Icons.pause_circle));
    expect(find.byIcon(Icons.pause_circle), findsNothing);
    expect(find.textContaining('منزلش'), findsNothing);
  });

  test('leaving takes the kept messages and videos off the phone', () async {
    final root = Directory.systemTemp.createTempSync('cache');
    addTearDown(() => root.deleteSync(recursive: true));
    final before = PathProviderPlatform.instance;
    addTearDown(() => PathProviderPlatform.instance = before);
    PathProviderPlatform.instance = FakePaths(root.path);
    await ChatCache('a').write('1@lid', []);
    final film = File('${(await ChatMedia.inCache()).path}/x/video.mp4');
    await film.create(recursive: true);
    await ChatCache('a').clear();
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  testWidgets('all chats load first, unless the user goes on', (t) async {
    final cache = FakeCache()
      ..all = false
      ..kept['2@lid'] = [
        {'id': 'a', 'fromMe': false, 'kind': 'chat', 'text': 'a', 't': 1},
      ];
    final session = await link(cache: cache);
    await start(t);
    await session.readKept();
    session.setStatus(LinkStatus.starting);
    await t.pump();
    expect(find.byType(LoadingPage), findsOneWidget);
    expect(find.text('الواتساب بيفتح'), findsOneWidget);
    session.receive('{"type":"ready"}');
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await t.pump();
    List<Object?> got() => [
      for (final a in asked)
        if (a.startsWith('prepare ')) jsonDecode(a.substring(8)),
    ];
    expect(got(), [
      {
        'first': <Object>[],
        'have': ['2@lid'],
        'gentle': false,
      },
    ]);
    session.receive(
      '{"type":"prepare","stage":"read","total":295,"done":59,"missing":0}',
    );
    await t.pump();
    expect(find.text('59 من 295 شات'), findsOneWidget);
    expect(
      t
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .2,
    );
    // Or it goes on behind other apps.
    expect(find.text('سيب التطبيق مفتوح لحد ما يخلص'), findsNothing);
    await t.tap(find.text('كمّل في الخلفية'));
    await t.pump();
    expect(find.text('كمّل في الخلفية'), findsNothing);
    expect(find.textContaining('تقدر تخرج من التطبيق'), findsOneWidget);
    // Told what it means before it is skipped.
    await t.tap(find.text('تخطي'));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('مش هتكون محمّلة كلها'), findsOneWidget);
    await t.tap(find.text('كمّل تحميل'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LoadingPage), findsOneWidget);
    await t.tap(find.text('تخطي'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('تخطي').last);
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LoadingPage), findsNothing);
    expect((got().last as Map)['gentle'], true);
    expect(find.text('بيحمّل باقي الشاتات: 59 من 295'), findsOneWidget);
    // And back to it, until all are there.
    await t.tap(find.text('اعرض'));
    await t.pump();
    expect(find.byType(LoadingPage), findsOneWidget);
    expect((got().last as Map)['gentle'], false);
    session.receive(
      '{"type":"prepare","stage":"transfer","total":9,"done":0,"percent":40}',
    );
    await t.pump();
    expect(find.text('موبايلك بينقل الرسايل: 40%'), findsOneWidget);
    // Stuck: the app opens by itself.
    for (var i = 0; i < 23; i++) {
      await t.pump(const Duration(seconds: 5));
    }
    expect(find.byType(LoadingPage), findsNothing);
    expect(find.byType(LoadingBar), findsOneWidget);
    session.receive(
      '{"type":"prepared","missing":3,"total":290,"partial":false,"note":"n"}',
    );
    await t.pumpAndSettle();
    expect(find.byType(LoadingPage), findsNothing);
    expect(find.byType(LoadingBar), findsNothing);
    expect(cache.all, isTrue);

    // Names without messages: the way out is offered, and customers stay.
    session.receive(
      '{"type":"prepared","missing":277,"total":290,"partial":false,'
      '"note":"13/290 d20 h-"}',
    );
    await t.pumpAndSettle();
    expect(find.text('شاتات كتير رسايلها ناقصة'), findsOneWidget);
    await t.tap(find.text('الحل'));
    await t.pumpAndSettle();
    expect(find.text('277 شات من غير رسايل'), findsOneWidget);
    expect(find.text('13/290 d20 h-'), findsOneWidget);
    await t.tap(find.text('اربط من جديد'));
    await t.pump();
    expect(asked.last, startsWith('relink'));
    expect(find.byType(LackingPage), findsNothing);
    session.receive('{"linked":false}');
    session.receive('{"type":"logout"}');
    await t.pump(const Duration(seconds: 13));
    expect(cache.all, isFalse);
    expect(cache.kept, isNotEmpty);
    expect(session.status, LinkStatus.needsLink);
  });

  testWidgets('chats of rated customers are got before all others', (t) async {
    final cache = FakeCache()
      ..kept['2@lid'] = [
        for (final id in ['a', 'b'])
          {'id': id, 'fromMe': false, 'kind': 'chat', 'text': id, 't': 1},
      ];
    final session = await link(cache: cache);
    push(session, [
      chat('1@lid', '201012345678', 'منى', 1700000000),
      chat('2@lid', '201012345679', 'علي', 1700000001),
      chat('3@lid', '201012345670', 'هدى', 1700000002),
    ]);
    await start(t);
    List<Object?> got() => [
      for (final a in asked)
        if (a.startsWith('prefer '))
          ((jsonDecode(a.substring(7)) as Map)['chats'] as List),
    ];
    expect(got(), isEmpty);
    Contact named(String n) => crm.contacts.firstWhere((c) => c.name == n);
    await crm.saveContact(named('علي').id, {'status': Status.negotiation.name});
    await t.pumpAndSettle();
    expect(got(), [
      [
        {'chat': '2@lid', 'bare': false},
      ],
    ]);
    await crm.saveContact(named('منى').id, {'status': Status.qualified.name});
    await t.pumpAndSettle();
    expect(got().last, [
      {'chat': '1@lid', 'bare': true},
    ]);
    // A page that started over is told of all of them, the empty ones first.
    asked.clear();
    session.setStatus(LinkStatus.starting);
    session.receive('{"type":"ready"}');
    await t.pumpAndSettle();
    expect(got(), [
      [
        {'chat': '1@lid', 'bare': true},
        {'chat': '2@lid', 'bare': false},
      ],
    ]);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('without a link the chat says so and leads to it', (t) async {
    final session = await openMona(t);
    session.receive('{"linked":false}');
    await t.pumpAndSettle();
    expect(find.textContaining('مش مربوط، فمش هتقدر'), findsOneWidget);
    for (final button in ['سجّل فويس', 'رسايل جاهزة']) {
      await t.tap(find.byTooltip(button));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('الواتساب مش مربوط. دوس "اربط" الأول'), findsOneWidget);
      ScaffoldMessenger.of(t.element(find.byType(ChatView)))
          .removeCurrentSnackBar();
      await t.pumpAndSettle();
    }
    // The price list can be looked for in any case.
    await t.tap(find.byTooltip('ملف أو عرض سعر'));
    await t.pumpAndSettle();
    expect(find.text('عرض سعر'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();

    // While it opens, what is sent waits and then leaves.
    session.setStatus(LinkStatus.starting);
    await t.pump();
    await t.enterText(find.byType(TextField), 'السعر');
    await t.pump();
    await t.tap(find.byTooltip('ابعت'));
    await t.pump(const Duration(seconds: 2));
    expect(asked.where((a) => a.startsWith('send ')), isEmpty);
    session.receive('{"type":"ready"}');
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    expect(asked.where((a) => a.startsWith('send ')), hasLength(1));
    await t.pump(const Duration(seconds: 11));

    session.receive('{"linked":false}');
    await t.pumpAndSettle();
    await t.tap(find.text('اربط'));
    await t.pumpAndSettle();
    expect(find.byType(ChatView), findsNothing);
    expect(find.widgetWithText(AppBar, 'واتساب'), findsOneWidget);
  });

  testWidgets('a text shows at once, and the next one need not wait', (
    t,
  ) async {
    final session = await openMona(t);
    final answer = session.run!;
    final held = <String>[];
    session.run = (script) async => held.add(script);
    for (final text in ['أهلا', 'بيك']) {
      await t.enterText(find.byType(TextField), text);
      await t.pump();
      await t.tap(find.byTooltip('ابعت'));
      await t.pump();
      expect(find.text(text), findsOneWidget);
    }
    expect(find.byIcon(Icons.schedule), findsNWidgets(2));
    expect(held.length, 1, reason: 'in order');
    session.run = answer;
    await answer(held.single);
    await t.pumpAndSettle();
    expect(asked.map((a) => a.split(' ').first), ['send', 'send']);
    for (final (id, text) in [('b', 'أهلا'), ('c', 'بيك')]) {
      session.receive(
        jsonEncode({
          'type': 'message',
          'chat': '1@lid',
          'message': {
            'id': id,
            'fromMe': true,
            'kind': 'chat',
            'text': text,
            't': 1700000100,
            'ack': 1,
          },
        }),
      );
    }
    await t.pumpAndSettle();
    expect(find.text('أهلا'), findsOneWidget);
    expect(find.byIcon(Icons.schedule), findsNothing);
    await t.pump(const Duration(seconds: 11));
  });

  testWidgets('a voice note is recorded and sent from the chat', (t) async {
    final done = <String>[];
    ChatView.recorder = () => FakeRecorder(done);
    addTearDown(() => ChatView.recorder = Recorder.new);
    await openMona(t);
    await t.tap(find.byTooltip('سجّل فويس'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(find.textContaining('0:02'), findsOneWidget);
    await t.tap(find.byTooltip('امسح الفويس'));
    await t.pumpAndSettle();
    expect(done, ['start true', 'cancel']);
    expect(asked, isEmpty);

    await t.tap(find.byTooltip('سجّل فويس'));
    await t.pump();
    await t.tap(find.byTooltip('ابعت الفويس'));
    await t.pumpAndSettle();
    expect(asked.map((a) => a.split(' ').first), ['part', 'file']);
    expect(asked.last, contains('"voice":true'));
  });

  testWidgets('the chat opens in WhatsApp itself', (t) async {
    await openMona(t);
    await t.tap(find.byTooltip('افتحه في الواتساب'));
    await t.pumpAndSettle();
    expect(launcher.opened.single, startsWith('whatsapp '));
  });

  testWidgets('the assistant sees pictures and PDFs, and goes on without the '
      'ones it cannot open', (t) async {
    final session = await openMona(t);
    final answer = session.run!;
    session.run = (script) async {
      final m = RegExp(r"call\((\d+), '(\w+)', (.*)\)$").firstMatch(script)!;
      if (m[2] != 'media') return answer(script);
      final bytes = switch ((jsonDecode(m[3]!) as Map)['id']) {
        'p' => [0xFF, 0xD8, 0xFF, 0xE0],
        'f' => utf8.encode('%PDF-1.7'),
        _ => [1, 2, 3],
      };
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({
            'type': 'reply',
            'request': int.parse(m[1]!),
            'value': base64Encode(bytes),
          }),
        ),
      );
    };
    for (final (id, kind, text) in [
      ('p', 'image', 'عايزة زي ده'),
      ('f', 'document', 'طلب.pdf'),
      ('z', 'document', 'x.zip'),
    ]) {
      session.receive(
        jsonEncode({
          'type': 'message',
          'chat': '1@lid',
          'message': {
            'id': id,
            'fromMe': false,
            'kind': kind,
            'text': text,
            't': 1700000100,
          },
        }),
      );
    }
    final requests = <Map<String, dynamic>>[];
    api.onAssistant = (body) async {
      requests.add(body);
      return body['action'] == 'look'
          ? {'text': 'شرح ${body['mime']}'}
          : {'reply': 'تمام', 'sure': true};
    };
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('اقترح رد'));
    await t.pumpAndSettle();
    expect(find.text('تمام'), findsOneWidget);
    expect(requests.map((r) => r['action']), ['look', 'look', 'suggest']);
    final lines = (requests.last['chat'] as List).map((l) => l['text']);
    expect(lines.skip(1), [
      '(📷 صورة) عايزة زي ده شرح image/jpeg',
      '(📄 ملف) طلب.pdf شرح application/pdf',
      '(📄 ملف) x.zip',
    ]);
    expect(find.text('شرح image/jpeg'), findsOneWidget);
  });

  testWidgets('a quotation is written and sent inside the chat', (t) async {
    // There is no printer or PDF viewer here.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('net.nfet.printing'),
      (call) async => call.method == 'printingInfo' ? {'canRaster': false} : 0,
    );
    await openMona(t);
    await t.tap(find.byTooltip('ملف أو عرض سعر'));
    await t.pumpAndSettle();
    await t.tap(find.text('عرض سعر'));
    await t.pumpAndSettle();
    expect(find.text('بيانات الشركة'), findsOneWidget, reason: 'asked once');
    await t.enterText(find.widgetWithText(TextField, 'التليفون'), '0100');
    await t.scrollUntilVisible(
      find.text('حفظ'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    expect(crm.company!.name, 'النور');

    await t.tap(find.text('طلّع عرض السعر'));
    await t.pumpAndSettle();
    expect(crm.quotes, isEmpty, reason: 'nothing in it yet');
    await t.enterText(find.widgetWithText(TextField, 'البند'), 'تصوير');
    await t.enterText(find.widgetWithText(TextField, 'الكمية'), '٢');
    await t.enterText(find.widgetWithText(TextField, 'سعر الوحدة'), '1,500');
    await t.enterText(find.widgetWithText(TextField, 'الخصم'), '10');
    await t.pumpAndSettle();
    expect(find.text('2,700 جنيه'), findsOneWidget);
    await t.tap(find.text('طلّع عرض السعر'));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(crm.quotes.single.customer, 'منى');
    expect(crm.quotes.single.contactId, crm.contacts.single.id);
    await t.tap(find.text('ابعته في الشات'));
    for (var i = 0; i < 20 && !asked.any((a) => a.startsWith('file')); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 200));
    }
    final part = asked.firstWhere((a) => a.startsWith('part'));
    final data = (jsonDecode(part.substring(5)) as Map)['data'] as String;
    expect(utf8.decode(base64Decode(data).sublist(0, 5)), '%PDF-');
    expect(asked.last, contains('"mime":"application/pdf"'));
    await t.pumpAndSettle();
  });

  testWidgets('a message the page never announced shows up by itself', (
    t,
  ) async {
    final session = await openMona(t);
    session.receive(
      jsonEncode({
        'type': 'message',
        'chat': '1@lid',
        'message': {
          'id': 'live',
          'fromMe': true,
          'kind': 'chat',
          'text': 'رد من الموبايل',
          't': 1700000050,
          'ack': 1,
        },
      }),
    );
    final answer = session.run!;
    session.run = (script) async {
      if (!script.contains("'open'")) return answer(script);
      final request = int.parse(RegExp(r'call\((\d+)').firstMatch(script)![1]!);
      scheduleMicrotask(
        () => session.receive(
          jsonEncode({
            'type': 'reply',
            'request': request,
            'value': [
              {
                'id': 'missed',
                'fromMe': false,
                'kind': 'chat',
                'text': 'لسه موجود؟',
                't': 1700000090,
              },
            ],
          }),
        ),
      );
    };
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(session.messages('1@lid')!.map((m) => m.id), [
      'a',
      'live',
      'missed',
    ]);
    expect(find.text('لسه موجود؟'), findsOneWidget);
    expect(find.text('رد من الموبايل'), findsOneWidget);
    session.receive('{"type":"online","online":false}');
    await t.pumpAndSettle();
    expect(find.textContaining('بيعيد الاتصال'), findsOneWidget);
    session.receive(
      '{"type":"history","chat":"1@lid","asking":false,"note":"3/40 e1"}',
    );
    await t.pumpAndSettle();
    expect(find.textContaining('ده كل اللي واتساب بعته'), findsOneWidget);
  });

  testWidgets('a chat whose messages are still on the phone says so', (
    t,
  ) async {
    final session = await link();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    final answer = session.run!;
    session.run = (script) async {
      if (!script.contains("'open'")) return answer(script);
      final request = int.parse(RegExp(r'call\((\d+)').firstMatch(script)![1]!);
      scheduleMicrotask(() {
        session.receive(
          '{"type":"history","chat":"1@lid","asking":true,"note":"0/40 e0"}',
        );
        session.receive('{"type":"reply","request":$request,"value":[]}');
      });
    };
    await start(t);
    await t.tap(find.text('عملاء جداد: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('بطلب رسايل الشات ده'), findsOneWidget);
    expect(find.text('0/40 e0'), findsOneWidget);

    // Never "no messages" while nobody knows: not when it is opened again in
    // the middle, nor when the page starts over.
    session.notes.clear();
    session.receive('{"type":"online","online":true}');
    await t.pump();
    expect(find.text('لسه مفيش رسايل'), findsNothing);
    expect(find.text('بجيب الشات'), findsOneWidget);
    session.receive(
      '{"type":"history","chat":"1@lid","asking":false,"note":"0/40 e0"}',
    );
    await t.pumpAndSettle();
    expect(find.text('اطلبها تاني'), findsOneWidget);
  });

  testWidgets('a text that did not go out comes back with the reason', (
    t,
  ) async {
    final session = await openMona(t);
    for (final (error, said) in [
      ('prepare: timeout', 'متبعتتش'),
      ('add: timeout', 'مش متأكد'),
    ]) {
      session.run = (script) async {
        final request = RegExp(r'call\((\d+)').firstMatch(script)![1]!;
        final reply = script.contains("'send'")
            ? '"error":"$error"'
            : '"value":[]';
        scheduleMicrotask(
          () => session.receive('{"type":"reply","request":$request,$reply}'),
        );
      };
      await t.enterText(find.byType(TextField), 'أهلا');
      await t.pump();
      await t.tap(find.byTooltip('ابعت'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.textContaining(said), findsOneWidget);
      expect(find.textContaining(error), findsOneWidget);
      expect(find.widgetWithText(TextField, 'أهلا'), findsOneWidget);
      await t.pumpAndSettle(const Duration(seconds: 6));
    }
  });

  testWidgets('a kept chat shows while the page is stuck, which starts over', (
    t,
  ) async {
    final cache = FakeCache()
      ..kept['1@lid'] = [
        {
          'id': 'k',
          'fromMe': true,
          'kind': 'chat',
          'text': 'كلام امبارح',
          't': 1699990000,
          'ack': 3,
        },
      ];
    final session = await link(cache: cache);
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    final answer = session.run!;
    session.run = (script) async {};
    await start(t);
    await t.tap(find.text('عملاء جداد: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('كلام امبارح'), findsOneWidget);
    await t.pump(const Duration(seconds: 20));
    await t.pump(const Duration(seconds: 9));
    expect(session.status, LinkStatus.starting);
    await t.pump();
    expect(find.text('كلام امبارح'), findsOneWidget);
    expect(find.textContaining('الواتساب بيفتح'), findsOneWidget);

    session.run = answer;
    session.receive('{"type":"ready"}');
    await t.pumpAndSettle();
    expect(find.text('كلام امبارح'), findsOneWidget);
    expect(find.text('بكام الكورس؟'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(cache.kept['1@lid']!.map((m) => m['id']), ['k', 'a']);
    session.receive('{"type":"logout"}');
    await t.pump();
    expect(cache.kept, isEmpty);
  });

  test('the library no longer follows every chat at once', () {
    final library = File('assets/whatsapp/wa-js-4.8.6.js').readAsStringSync();
    expect(lighter(library).length, lessThan(library.length));
  });

  test(
    'messages of a chat nobody opened are kept with the older ones',
    () async {
      final cache = FakeCache();
      Map<String, dynamic> m(String id, int t) => {
        'id': id,
        'fromMe': false,
        'kind': 'chat',
        'text': id,
        't': t,
        'ack': 0,
      };
      cache.kept['1@lid'] = [m('old', 1)];
      final s = WaSession('a', cache: cache);
      s.receive(
        jsonEncode({
          'type': 'messages',
          'chat': '1@lid',
          'messages': [m('new', 2)],
        }),
      );
      s.receive(
        jsonEncode({
          'type': 'message',
          'chat': '1@lid',
          'message': m('last', 3),
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(cache.kept['1@lid']!.map((x) => x['id']), ['old', 'new', 'last']);
    },
  );

  Future<void> template(String title, String body) => crm.saveTemplate(
    null,
    title: title,
    body: body,
    keep: const [],
    add: const [],
  );

  testWidgets('a follow-up can be set to send ready messages by itself', (
    t,
  ) async {
    await customer();
    await crm.load();
    await template('ترحيب', 'أهلا يا {الاسم}');
    await start(t);
    await t.tap(find.text('العملاء'));
    await t.pumpAndSettle();
    await t.tap(find.text('أحمد'));
    await t.pumpAndSettle();
    showSheet<void>(
      t.element(find.byType(Scaffold).last),
      FollowUpSheet(contact: crm.contacts.single),
    ).ignore();
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'رسالة'));
    await t.pumpAndSettle();
    await t.tap(find.text('ابعتها لوحدك في الميعاد'));
    await t.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'حفظ');
    await t.tap(find.widgetWithText(ActionChip, 'بكرة'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await t.tap(find.widgetWithText(FilterChip, 'ترحيب'));
    await t.pumpAndSettle();
    expect(find.textContaining('هتتبعت لوحدها'), findsOneWidget);
    await t.ensureVisible(save);
    await t.tap(save);
    await t.pumpAndSettle();
    expect(crm.followUps.single.send, SendState.waiting);
    expect(crm.followUps.single.templateIds, [crm.templates.single.id]);
    // Marking something else as done leaves it alone.
    await crm.reschedule(crm.followUps.single, DateTime.now());
    await crm.finishStep(
      crm.contacts.single,
      FollowUpKind.message,
      status: Status.lead,
    );
    expect(crm.followUps, hasLength(1));

    // Late, it can be sent from its card, or called off.
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('النهارده').last);
    await t.pumpAndSettle();
    expect(find.text('لسه متبعتتش'), findsOneWidget);
    expect(find.text('ابعتها دلوقتي'), findsOneWidget);
    await t.tap(find.byTooltip('امسح المتابعة'));
    await t.pumpAndSettle();
    await t.tap(find.text('إلغاء'));
    await t.pumpAndSettle();
    expect(crm.followUps, hasLength(1));
    await t.tap(find.byTooltip('امسح المتابعة'));
    await t.pumpAndSettle();
    await t.tap(find.text('امسح'));
    await t.pumpAndSettle();
    expect(api.tables['followups'], isEmpty);
    expect(crm.followUps, isEmpty);
  });

  test('automatic follow-ups go out once, when due, in order', () async {
    final session = await link();
    push(session, [
      chat('1@lid', '201012345671', 'منى', 1700000000),
      chat('2@lid', '201012345672', 'علي', 1700000000),
    ]);
    await pumpEventQueue();
    await template('أ', 'أهلا يا {الاسم}');
    await template('ب', 'العرض لسه شغال');
    Contact who(String name) => crm.contacts.firstWhere((c) => c.name == name);
    Future<void> plan(String name, Duration after) => crm.addFollowUp(
      who(name).id,
      FollowUpKind.message,
      DateTime.now().add(after),
      null,
      templateIds: [for (final t in crm.templates) t.id],
    );
    final auto = Autopilot(
      crm,
      hub,
      pause: Duration.zero,
      patience: const Duration(milliseconds: 60),
      look: const Duration(milliseconds: 5),
    );
    addTearDown(auto.dispose);
    List<String> sent() => asked.where((a) => a.startsWith('send')).toList();

    // Too late to go out unasked.
    await plan('علي', const Duration(hours: -3));
    // Not while WhatsApp is away, and then by itself.
    session.receive('{"type":"online","online":false}');
    await plan('منى', const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(sent(), isEmpty);
    session.receive('{"type":"online","online":true}');
    await auto.run();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sent(), hasLength(2));
    expect(sent().first, contains('أهلا يا منى'));
    expect(sent().last, contains('العرض لسه شغال'));
    expect(crm.followUps, hasLength(1));
    expect((crm.reminders as FakeReminders).told.single, contains('أ، ب'));

    // Woken early, it waits for the minute; asked for, the late one goes too.
    await crm.reschedule(
      crm.followUps.single,
      DateTime.now().add(const Duration(milliseconds: 200)),
    );
    final woken = auto.wake();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(sent(), hasLength(2));
    await woken;
    expect(sent(), hasLength(4));

    // Another phone took it.
    await plan('منى', const Duration(seconds: 1));
    api.tables['followups']!.last['send_state'] = 'sending';
    await crm.claimAuto(crm.followUps.single).then((ok) => expect(ok, isFalse));

    // One that may or may not have arrived is not repeated.
    await plan('علي', const Duration(seconds: 5));
    final last = crm.followUps.last;
    final answer = session.run!;
    session.run = (script) async => script.contains("'send'")
        ? session.receive(
            jsonEncode({
              'type': 'reply',
              'request': int.parse(
                RegExp(r'call\((\d+)').firstMatch(script)![1]!,
              ),
              'error': 'send: timeout',
            }),
          )
        : answer(script);
    await crm.reschedule(last, DateTime.now());
    await auto.run();
    await auto.run();
    final failed = crm.followUps.firstWhere((f) => f.id == last.id);
    expect(failed.send, SendState.failed);
    expect(failed.sendNote, contains('مش متأكد'));
  });

  testWidgets('the coach looks over a chat and its message goes in the box', (
    t,
  ) async {
    final session = await link();
    push(session, [chat('1@lid', '201012345678', 'منى', 1700000000)]);
    await start(t);
    await t.tap(find.text('عملاء جداد: 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('منى'));
    await t.pumpAndSettle();
    final requests = <Map<String, dynamic>>[];
    api.onAssistant = (body) async {
      requests.add(body);
      final review = body['ask'] == '';
      return {
        'answer': review ? '' : 'اسألها غالي مقارنة بإيه',
        'stage': review ? 'سألت على السعر ومستنية' : '',
        'block': '',
        'better': review ? ['رد عليها أسرع'] : <String>[],
        'next': '',
        'messages': [
          {
            'label': 'سؤال',
            'text': review ? 'أهم حاجة عندك إيه؟' : 'غالي عن إيه؟',
          },
        ],
        'check': '',
      };
    };
    await t.tap(find.text('راجع الشات وقولي أعمل إيه'));
    await t.pumpAndSettle();
    expect(find.text('سألت على السعر ومستنية'), findsOneWidget);
    expect(find.text('• رد عليها أسرع'), findsOneWidget);
    await t.ensureVisible(find.text('قاللي غالي'));
    await t.tap(find.text('قاللي غالي'));
    await t.pumpAndSettle();
    expect(requests.map((r) => r['ask']), ['', 'قاللي غالي']);
    expect(
      ((requests.last['before'] as List).single as Map)['answer'],
      contains('سألت على السعر'),
    );
    expect(find.text('اسألها غالي مقارنة بإيه'), findsOneWidget);
    await t.ensureVisible(find.text('استخدمها').last);
    await t.tap(find.text('استخدمها').last);
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'غالي عن إيه؟'), findsOneWidget);
    expect(asked.where((a) => a.startsWith('send')), isEmpty);

    // Coming back shows what was said, without asking again.
    await t.tap(find.text('راجع الشات وقولي أعمل إيه'));
    await t.pumpAndSettle();
    expect(find.text('سألت على السعر ومستنية'), findsOneWidget);
    expect(requests, hasLength(2));
  });

  test('the logo stays on the phone, and an old one moves there', () async {
    final logo = Uint8List.fromList([1, 2, 3]);
    final old = await api.upload('logo.png', 'image/png', logo);
    await api.insert('companies', {
      'name': 'النور',
      'currency': 'جنيه',
      'logo': old,
    });
    await crm.load();
    expect(await crm.logo(), logo);
    await pumpEventQueue();
    expect(api.files, isEmpty);
    expect(crm.company!.logo, files.files.keys.single);
    expect(api.tables['companies']!.single['logo'], crm.company!.logo);
    expect(await crm.logo(), logo);

    await crm.saveCompany(
      {'name': 'النور'},
      (name: 'b.png', mime: 'image/png', bytes: Uint8List(2)),
    );
    expect(api.files, isEmpty);
    expect(files.files, hasLength(1));
    expect(await crm.logo(), hasLength(2));

    // On another phone there is none, and nothing breaks.
    final other = Crm(api, FakeReminders(), files: FakeFiles());
    await other.load();
    expect(await other.logo(), isNull);
  });

  test('files on the phone', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final kept = DeviceFiles();
    final path = await kept.save('لوجو.png', Uint8List.fromList([7]));
    expect(path, matches(r'^device/\d+\.png$'));
    expect(await kept.read(path), [7]);
    await kept.remove(path);
    expect(await kept.read(path), isNull);
    await kept.remove(path);
  });

  testWidgets('a reply of a customer being followed is told once', (t) async {
    final session = await link();
    final told = (crm.reminders as FakeReminders).replies;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    push(session, [
      chat('1@lid', '201012345678', 'منى', now - 900),
      chat('2@lid', '201112345678', 'كريم', now - 900),
    ]);
    await t.pump();
    final mona = crm.contacts.firstWhere((c) => c.name == 'منى');
    await crm.saveContact(mona.id, {'status': 'negotiation'});
    await replies.start(signedIn: () => true);
    await t.pump();
    // What was there before is no news.
    expect(told, isEmpty);

    // Closed: told right away. Kareem was not rated yet.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    push(session, [
      chat('1@lid', '201012345678', 'منى', now + 10),
      chat('2@lid', '201112345678', 'كريم', now + 10),
    ]);
    await t.pump();
    expect(told, ['رد جديد من منى: Negotiation · بكام الكورس؟']);
    session.receive('{"type":"online","online":true}');
    await t.pump();
    expect(told, hasLength(1));
    push(session, [
      {...chat('1@lid', '201012345678', 'منى', now + 10), 'unread': 0},
    ]);
    await t.pump();
    expect(told.last, 'seen');

    // Not after the user's own message, nor for a chat read on screen.
    push(session, [
      {
        ...chat('1@lid', '201012345678', 'منى', now + 20),
        'last': {'fromMe': true, 'kind': 'chat', 'text': 'أهلا'},
      },
    ]);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    push(session, [chat('1@lid', '201012345678', 'منى', now + 30)]);
    await t.pump(const Duration(seconds: 1));
    push(session, [
      {...chat('1@lid', '201012345678', 'منى', now + 30), 'unread': 0},
    ]);
    await t.pump(const Duration(seconds: 3));
    expect(told, hasLength(2));
    push(session, [chat('1@lid', '201012345678', 'منى', now + 40)]);
    await t.pump(const Duration(seconds: 4));
    expect(told, hasLength(3));

    // It is remembered when the app starts again.
    replies.dispose();
    replies = ReplyWatch(crm, hub, meta, memory: memory);
    await replies.start(signedIn: () => true);
    await t.pump(const Duration(seconds: 4));
    expect(told, hasLength(3));

    // Offered once, and changed in the settings.
    await start(t);
    await t.tap(find.text('شغّل الإشعارات'));
    await t.pumpAndSettle();
    expect(find.text('شغّل الإشعارات'), findsNothing);
    expect(memory.kept!['on'], isTrue);
    await t.tap(find.byTooltip('الإعدادات'));
    await t.pumpAndSettle();
    await reach(t, 'Negotiation');
    expect(memory.kept!['statuses'], ['qualified', 'meeting']);
  });
}
