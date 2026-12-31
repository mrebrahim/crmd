import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../chats.dart';
import '../meta_hub.dart';
import '../models.dart';
import '../words.dart';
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
        _error = tr(
          'التوكن شغال بس مفيش صفحات عليه. ضيف الصفحة لـ System user '
              '(Assign assets) واعمل توكن جديد.',
          'The token works but has no pages. Add the page to the System '
              'user (Assign assets) and create a new token.',
        );
      } else {
        _token.clear();
        if (mounted) {
          toast(
            context,
            tr(
              'اتربط. شغّل الصفحات اللي عايزها',
              'Connected. Turn on the pages you want',
            ),
          );
        }
      }
    } on ChatFailure catch (e) {
      _error = e.message;
    } catch (e) {
      debugPrint('$e');
      _error = tr(
        'مقدرتش أربط. اتأكد من النت وجرب تاني',
        "Couldn't connect. Check your internet and try again",
      );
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
      tr(
        '${page.name} اتقفلت. تشيل كمان العملاء الجداد اللي دخلوا منها '
            '($count)؟ أي حد قيّمته أو كلمته أو كتبت عليه كومنت هيفضل موجود، '
            'والشاتات نفسها مش بتتمسح من فيسبوك.',
        "${page.name} is off. Also remove the new customers who came "
            "from it ($count)? Anyone you set a status for, contacted or "
            "wrote a note on will stay, and the chats themselves aren't "
            "deleted from Facebook.",
      ),
      tr('شيلهم', 'Remove them'),
    )) {
      return;
    }
    if (!mounted) return;
    var removed = 0;
    final ok = await attempt(
      context,
      () async => removed = await crm.removeUntouched(page),
    );
    if (ok && mounted) {
      toast(
        context,
        tr('اتشال $removed عميل', 'Removed ${many(removed, 'customer')}'),
      );
    }
  }

  Future<void> _unlink(MetaPage page) async {
    if (!await confirm(
      context,
      tr(
        'تشيل ${page.name} من القايمة؟ عشان ترجعها هتحتاج تلصق التوكن تاني.',
        "Remove ${page.name} from the list? To bring it back you'll "
            "need to paste the token again.",
      ),
      tr('شيلها', 'Remove'),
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
      appBar: AppBar(
        title: Text(tr('ماسنجر وانستجرام', 'Messenger and Instagram')),
      ),
      body: ListenableBuilder(
        listenable: meta,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (pages.isNotEmpty)
              Text(
                tr(
                  'شغّل الصفحات اللي عايز عملاءها بس.',
                  'Turn on only the pages whose customers you want.',
                ),
              ),
            const SizedBox(height: 8),
            // The chosen ones on top.
            for (final p in [
              ...pages.where((p) => p.active),
              ...pages.where((p) => !p.active),
            ])
              _page(p, meta.sessions.where((s) => s.page.id == p.id)),
            SectionTitle(
              pages.isEmpty
                  ? tr('اربط صفحتك', 'Connect your page')
                  : tr('اربط تاني', 'Connect again'),
            ),
            TextField(
              controller: _token,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: tr('الـ Token من ميتا', 'Token from Meta'),
                errorText: _error,
                errorMaxLines: 6,
                suffixIcon: IconButton(
                  tooltip: tr('الصق', 'Paste'),
                  icon: const Icon(Icons.content_paste),
                  onPressed: _paste,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _connect,
              child: Text(
                _busy ? tr('ثواني', 'One moment') : tr('اربط', 'Connect'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'التوكن زي الباسورد: الصقه هنا بس، ومتبعتوش لحد.',
                "The token is like a password: paste it only here and don't "
                    "send it to anyone.",
              ),
              style: TextStyle(fontSize: 12),
            ),
            SectionTitle(tr('تجيبه منين', 'Where to get it')),
            Text(
              tr(
                '1. من اللابتوب افتح developers.facebook.com واعمل تطبيق '
                    'لماسنجر وانستجرام، واربطه بالبيزنس بتاعك.\n'
                    '2. افتح إعدادات البيزنس، وبعدين Users ثم System users، '
                    'واعمل مستخدم Admin.\n'
                    '3. دوس Assign assets وضيف: صفحتك، وانستجرام، والتطبيق.\n'
                    '4. دوس Generate token، اختار التطبيق، ومدة Never، وعلّم على '
                    'الصلاحيات اللي تحت.\n'
                    '5. انسخ التوكن والصقه فوق.',
                '1. On a computer, open developers.facebook.com, create an app '
                    'for Messenger and Instagram, and connect it to your '
                    'business.\n'
                    '2. Open business settings, then Users, then System users, and '
                    'create an Admin user.\n'
                    '3. Click Assign assets and add your page, your Instagram and '
                    'the app.\n'
                    '4. Click Generate token, choose the app, set it to Never '
                    'expire, and tick the permissions below.\n'
                    '5. Copy the token and paste it above.',
              ),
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
              label: Text(tr('افتح إعدادات البيزنس', 'Open business settings')),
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
                    child: Text(tr('شيلها من القايمة', 'Remove from the list')),
                  ),
                )
              else ...[
                for (final (platform, label) in [
                  ('messenger', tr('ماسنجر', 'Messenger')),
                  if (p.instagram != null)
                    (
                      'instagram',
                      tr('انستجرام ${p.instagram}', 'Instagram ${p.instagram}'),
                    ),
                ])
                  Text(switch (session?.status) {
                    _ when problems[platform] != null =>
                      '$label: ${problems[platform]}',
                    LinkStatus.ready => tr('$label: شغال', '$label: on'),
                    LinkStatus.failed => '$label: ${session?.error}',
                    _ => tr('$label: بسحب الرسايل', '$label: loading messages'),
                  }),
                if (session?.status == LinkStatus.ready &&
                    p.instagram != null &&
                    problems['instagram'] == null &&
                    !session!.chats.keys.any((k) => k.startsWith('instagram:')))
                  Text(
                    tr(
                      'انستجرام مرجعش ولا شات. افتح انستجرام من الموبايل، '
                          'الإعدادات، الرسايل، وشغّل السماح بالوصول للرسايل '
                          '(Connected tools)، وبعدين جرب تاني.',
                      'Instagram returned no chats. On your phone open Instagram, '
                          'Settings, Messages, turn on access to messages (Connected '
                          'tools), then try again.',
                    ),
                    style: TextStyle(fontSize: 12),
                  ),
                if (p.instagram == null)
                  Text(
                    tr(
                      'انستجرام مش مربوط بالصفحة دي على فيسبوك.',
                      "Instagram isn't connected to this page on Facebook.",
                    ),
                  ),
                if (session?.status == LinkStatus.failed || problems.isNotEmpty)
                  TextButton(
                    onPressed: session?.retry,
                    child: Text(tr('جرب تاني', 'Try again')),
                  ),
                if (crm.accounts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'عملاء الصفحة دي تبع:',
                      "This page's customers belong to:",
                    ),
                  ),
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
