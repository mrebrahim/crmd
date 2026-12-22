import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../chats.dart';
import '../meta_hub.dart';
import '../models.dart';
import 'common.dart';

/// Links the user's Pages, through a token from their own Meta app.
class MetaPagesPage extends StatefulWidget {
  const MetaPagesPage({super.key});

  @override
  State<MetaPagesPage> createState() => _MetaPagesPageState();
}

class _MetaPagesPageState extends State<MetaPagesPage> {
  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null) _token.text = text.trim();
  }

  Future<void> _connect() async {
    final token = _token.text.trim();
    if (token.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pages = await Scope.metaOf(context).connect(token);
      if (pages == 0) {
        _error =
            'التوكن شغال بس مفيش صفحات عليه. ضيف الصفحة لـ System user '
            '(Assign assets) واعمل توكن جديد.';
      } else {
        _token.clear();
        if (mounted) toast(context, 'اتربط. شغّل الصفحات اللي عايزها');
      }
    } on ChatFailure catch (e) {
      _error = e.message;
    } catch (e) {
      debugPrint('$e');
      _error = 'مقدرتش أربط. اتأكد من النت وجرب تاني';
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Turning a Page off can also take back the customers it brought in.
  Future<void> _toggle(MetaPage page, bool on) async {
    final crm = Scope.read(context);
    if (!await attempt(context, () => crm.setPageActive(page, on))) return;
    if (on || !mounted) return;
    final count = crm.untouchedOf(page);
    if (count == 0) return;
    if (!await confirm(
      context,
      '${page.name} اتقفلت. تشيل كمان العملاء الجداد اللي دخلوا منها '
          '($count)؟ أي حد قيّمته أو كلمته أو كتبت عليه كومنت هيفضل موجود، '
          'والشاتات نفسها مش بتتمسح من فيسبوك.',
      'شيلهم',
    )) {
      return;
    }
    if (!mounted) return;
    var removed = 0;
    final ok = await attempt(
      context,
      () async => removed = await crm.removeUntouched(page),
    );
    if (ok && mounted) toast(context, 'اتشال $removed عميل');
  }

  Future<void> _unlink(MetaPage page) async {
    if (!await confirm(
      context,
      'تشيل ${page.name} من القايمة؟ عشان ترجعها هتحتاج تلصق التوكن تاني.',
      'شيلها',
    )) {
      return;
    }
    if (!mounted) return;
    await attempt(context, () => Scope.read(context).unlinkPage(page));
  }

  @override
  Widget build(BuildContext context) {
    final pages = Scope.watch(context).metaPages;
    final meta = Scope.metaOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('ماسنجر وانستجرام')),
      body: ListenableBuilder(
        listenable: meta,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (pages.isNotEmpty)
              const Text('شغّل الصفحات اللي عايز عملاءها بس.'),
            const SizedBox(height: 8),
            // The chosen ones on top.
            for (final p in [
              ...pages.where((p) => p.active),
              ...pages.where((p) => !p.active),
            ])
              _page(p, meta.sessions.where((s) => s.page.id == p.id)),
            SectionTitle(pages.isEmpty ? 'اربط صفحتك' : 'اربط تاني'),
            TextField(
              controller: _token,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'الـ Token من ميتا',
                errorText: _error,
                errorMaxLines: 6,
                suffixIcon: IconButton(
                  tooltip: 'الصق',
                  icon: const Icon(Icons.content_paste),
                  onPressed: _paste,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _connect,
              child: Text(_busy ? 'ثواني' : 'اربط'),
            ),
            const SizedBox(height: 8),
            const Text(
              'التوكن زي الباسورد: الصقه هنا بس، ومتبعتوش لحد.',
              style: TextStyle(fontSize: 12),
            ),
            const SectionTitle('تجيبه منين'),
            const Text(
              '1. من اللابتوب افتح developers.facebook.com واعمل تطبيق '
              'لماسنجر وانستجرام، واربطه بالبيزنس بتاعك.\n'
              '2. افتح إعدادات البيزنس، وبعدين Users ثم System users، '
              'واعمل مستخدم Admin.\n'
              '3. دوس Assign assets وضيف: صفحتك، وانستجرام، والتطبيق.\n'
              '4. دوس Generate token، اختار التطبيق، ومدة Never، وعلّم على '
              'الصلاحيات اللي تحت.\n'
              '5. انسخ التوكن والصقه فوق.',
            ),
            const SizedBox(height: 8),
            const SelectableText(
              'pages_show_list\npages_messaging\npages_read_engagement\n'
              'pages_manage_metadata\nbusiness_management\ninstagram_basic\n'
              'instagram_manage_messages',
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => attempt(
                context,
                () => launchUrl(
                  Uri.https('business.facebook.com', '/settings/system-users'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('افتح إعدادات البيزنس'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _page(MetaPage p, Iterable<MetaSession> sessions) {
    final crm = Scope.read(context);
    final session = sessions.firstOrNull;
    final problems = session?.problems ?? const {};
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Switch(value: p.active, onChanged: (on) => _toggle(p, on)),
                ],
              ),
              if (!p.active)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => _unlink(p),
                    child: const Text('شيلها من القايمة'),
                  ),
                )
              else ...[
                for (final (platform, label) in [
                  ('messenger', 'ماسنجر'),
                  if (p.instagram != null)
                    ('instagram', 'انستجرام ${p.instagram}'),
                ])
                  Text(switch (session?.status) {
                    _ when problems[platform] != null =>
                      '$label: ${problems[platform]}',
                    LinkStatus.ready => '$label: شغال',
                    LinkStatus.failed => '$label: ${session?.error}',
                    _ => '$label: بسحب الرسايل',
                  }),
                if (session?.status == LinkStatus.ready &&
                    p.instagram != null &&
                    problems['instagram'] == null &&
                    !session!.chats.keys.any((k) => k.startsWith('instagram:')))
                  const Text(
                    'انستجرام مرجعش ولا شات. افتح انستجرام من الموبايل، '
                    'الإعدادات، الرسايل، وشغّل السماح بالوصول للرسايل '
                    '(Connected tools)، وبعدين جرب تاني.',
                    style: TextStyle(fontSize: 12),
                  ),
                if (p.instagram == null)
                  const Text('انستجرام مش مربوط بالصفحة دي على فيسبوك.'),
                if (session?.status == LinkStatus.failed || problems.isNotEmpty)
                  TextButton(
                    onPressed: session?.retry,
                    child: const Text('جرب تاني'),
                  ),
                if (crm.accounts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('عملاء الصفحة دي تبع:'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final a in crm.accounts)
                        ChoiceChip(
                          label: Text(a.name),
                          selected: p.accountId == a.id,
                          onSelected: (on) => attempt(
                            context,
                            () => crm.setPageAccount(p, on ? a.id : null),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
