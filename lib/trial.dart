import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'chat_cache.dart';
import 'chats.dart';
import 'platform/page_host.dart';
import 'ui/brand.dart';
import 'wa_hub.dart';
import 'wa_page.dart';

/// The first desktop build: links WhatsApp and shows its chats, and nothing
/// else. No account, nothing saved outside this computer, and it cannot send.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  runApp(Trial(work: TrialWork(cache: ChatCache('trial'))..start().ignore()));
}

class TrialWork extends ChangeNotifier {
  TrialWork({ChatCache? cache}) : session = WaSession('trial', cache: cache);

  final WaSession session;

  /// Whether WhatsApp's own page is on the screen.
  bool page = false;

  /// How many times the program found the storage of the same page again.
  int opened = 0;

  bool _asked = false;
  bool _counting = false;
  LinkStatus? _last;

  Future<void> start() async {
    await _log('start');
    await session.readKept();
    session
      ..addListener(_follow)
      ..onSilent = (() => _log('silent').ignore());
    await open();
  }

  Future<void> open() async {
    _asked = false;
    page = false;
    await openPage(session, PageHost.current!, onMade: notifyListeners);
  }

  void show(bool value) {
    page = value;
    notifyListeners();
  }

  void _follow() {
    if (session.status != _last) {
      _last = session.status;
      _log(
        '${session.status.name} chats=${session.chats.length} '
        'marks=${session.marks}',
      ).ignore();
      if (session.status == LinkStatus.ready) page = false;
    }
    if (session.page.linked != null) _count().ignore();
    if (session.status == LinkStatus.ready &&
        session.chats.isNotEmpty &&
        !session.prepared &&
        !_asked) {
      _asked = true;
      session
          .prepare(const [], gently: false)
          .catchError((Object e) => _log('prepare failed'))
          .ignore();
    }
    notifyListeners();
  }

  Future<void> _count() async {
    if (_counting) return;
    _counting = true;
    final n = await session.web!.runJavaScriptReturningResult(
      "(() => { const n = (Number(localStorage.getItem('zabonak')) || 0) + 1; "
      "localStorage.setItem('zabonak', n); return n; })()",
    );
    opened = num.tryParse('$n')?.toInt() ?? 0;
    await _log(
      'opened=$opened linked=${session.page.linked} '
      'qr=${session.page.qr != null}',
    );
    notifyListeners();
  }

  /// What happened and when. Never who, and nothing of what was written.
  Future<void> _log(String what) async {
    try {
      final folder = await getApplicationCacheDirectory();
      await folder.create(recursive: true);
      await File('${folder.path}/trial.log').writeAsString(
        '${DateTime.now().toIso8601String()} $what\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (e) {
      debugPrint('$e');
    }
  }
}

class Trial extends StatelessWidget {
  const Trial({super.key, required this.work});
  final TrialWork work;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: Brand.name,
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Brand.cobalt),
      fontFamily: 'Cairo',
    ),
    home: Scaffold(
      body: ListenableBuilder(
        listenable: work,
        builder: (context, _) {
          final web = work.session.web;
          return Stack(
            children: [
              if (web != null && !work.page) PageHost.current!.behind(web),
              Positioned.fill(child: _Screen(work: work)),
            ],
          );
        },
      ),
    ),
  );
}

class _Screen extends StatelessWidget {
  const _Screen({required this.work});
  final TrialWork work;

  @override
  Widget build(BuildContext context) {
    final s = work.session;
    if (work.page && s.web != null) {
      return Column(
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.arrow_back),
              label: const Text('رجوع'),
              onPressed: () => work.show(false),
            ),
          ),
          Expanded(
            child: WebViewWidget(key: ObjectKey(s.web), controller: s.web!),
          ),
        ],
      );
    }
    return switch (s.status) {
      LinkStatus.starting => const _Wait('بفتح الواتساب...'),
      LinkStatus.syncing when s.chats.isEmpty => _Wait(
        'الواتساب اتربط، وبجيب الشاتات. أول مرة ممكن تاخد كام دقيقة.',
        action: _pageButton,
      ),
      LinkStatus.failed => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(s.error ?? 'مقدرتش أفتح الواتساب'),
            FilledButton(onPressed: work.open, child: const Text('جرب تاني')),
          ],
        ),
      ),
      LinkStatus.needsLink => _Link(work: work, page: _pageButton),
      _ => _Chats(work: work),
    };
  }

  Widget get _pageButton => TextButton(
    onPressed: () => work.show(true),
    child: const Text('افتح صفحة واتساب نفسها'),
  );
}

class _Wait extends StatelessWidget {
  const _Wait(this.text, {this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 20,
      children: [const CircularProgressIndicator(), Text(text), ?action],
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link({required this.work, required this.page});
  final TrialWork work;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final qr = work.session.page.qr;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Wrap(
          spacing: 56,
          runSpacing: 32,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 380,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Text('اربط الواتساب', style: text.headlineMedium),
                  const Text('1. افتح الواتساب على موبايلك.'),
                  const Text('2. ادخل على "الأجهزة المرتبطة".'),
                  const Text('3. دوس "ربط جهاز" وصوّر الكود اللي هنا.'),
                  const SizedBox(height: 8),
                  const Text(
                    'دي نسخة تجربة: بتعرض الشاتات بس، ومش بتبعت حاجة لحد. '
                    'والشاتات بتفضل على الكمبيوتر ده.',
                  ),
                  page,
                ],
              ),
            ),
            Container(
              width: 340,
              height: 340,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                // The phone reads it off white only.
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: qr == null
                  ? const CircularProgressIndicator()
                  : Image.memory(
                      base64Decode(qr.split(',').last),
                      width: 300,
                      height: 300,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      semanticLabel: 'كود الربط',
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chats extends StatefulWidget {
  const _Chats({required this.work});
  final TrialWork work;

  @override
  State<_Chats> createState() => _ChatsState();
}

class _ChatsState extends State<_Chats> {
  String? _open;

  static String _at(DateTime t) => DateFormat('d MMM، h:mm a', 'ar').format(t);

  void _choose(Chat c) {
    setState(() => _open = c.id);
    // Without telling WhatsApp that it was read.
    widget.work.session
        .open(c.id)
        .catchError((Object e) => debugPrint('$e'))
        .ignore();
  }

  @override
  Widget build(BuildContext context) {
    final work = widget.work;
    final s = work.session;
    final colors = Theme.of(context).colorScheme;
    final chats = s.chats.values.toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    final messages = _open == null ? null : s.messages(_open!);
    return Column(
      children: [
        Container(
          width: double.infinity,
          color: colors.primaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Text(
            [
              'الواتساب مربوط، و${chats.length} شات ظهروا.',
              if (work.opened > 1) 'البرنامج اتفتح ${work.opened} مرات.',
              if (!s.online) 'مستني النت يرجع.',
              if (s.percent case final p?) 'الموبايل بينقل الرسايل: $p%',
              if (s.percent == null && !s.prepared && s.total > 0)
                'بجيب الرسايل: ${s.done} من ${s.total}',
            ].join('  '),
          ),
        ),
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: 360,
                child: ListView.builder(
                  itemCount: chats.length,
                  itemBuilder: (context, i) {
                    final c = chats[i];
                    return ListTile(
                      selected: c.id == _open,
                      title: Text(
                        c.name ?? c.phone ?? 'من غير اسم',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        c.preview ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(_at(c.time)),
                      onTap: () => _choose(c),
                    );
                  },
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: _open == null
                    ? const Center(child: Text('دوس على أي شات يفتح هنا.'))
                    : messages == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(20),
                        itemCount: messages.length,
                        itemBuilder: (context, i) {
                          final m = messages[messages.length - 1 - i];
                          return Align(
                            alignment: m.fromMe
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart,
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 460),
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: m.fromMe
                                    ? colors.primaryContainer
                                    : colors.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (m.kind.label.isNotEmpty)
                                    Text(m.kind.label),
                                  if (m.text case final t? when t.isNotEmpty)
                                    SelectableText(t),
                                  Text(
                                    _at(m.time),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
