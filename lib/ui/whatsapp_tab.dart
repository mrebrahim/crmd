import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app.dart';
import '../qr_server.dart';
import '../chats.dart';
import '../platform/page_host.dart';
import '../wa_hub.dart';
import '../words.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'welcome.dart';
import 'plan_page.dart';

/// Where each sales account's WhatsApp gets linked. The work itself happens
/// in the customers tab.
class WhatsAppTab extends StatefulWidget {
  const WhatsAppTab({super.key, required this.onShowContacts});
  final VoidCallback onShowContacts;

  @override
  State<WhatsAppTab> createState() => _WhatsAppTabState();
}

class _WhatsAppTabState extends State<WhatsAppTab> {
  String? _accountId;
  bool _showPage = false;

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final hub = Scope.hubOf(context);
    if (!hub.supported) {
      return Center(
        child: EmptyState(
          Icons.chat,
          tr(
            'الواتساب بيشتغل على الأندرويد بس',
            'WhatsApp only works on Android',
          ),
        ),
      );
    }
    final account = crm.account(_accountId) ?? crm.accounts.firstOrNull;
    if (account == null) {
      return Center(
        child: EmptyState(
          Icons.chat,
          tr(
            'ضيف أكونت الأول، زي فرع أو قسم مبيعات، وبعدها اربط الواتساب بتاعه.',
            'Add an account first, like a branch or a sales team, then '
                'link its WhatsApp.',
          ),
          action: FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AccountsPage()),
            ),
            child: Text(tr('ضيف أكونت', 'Add account')),
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final session = hub.session(account.id);
        return Column(
          children: [
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final a in crm.accounts)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(a.name),
                        avatar: CircleAvatar(
                          backgroundColor: a.color,
                          radius: 6,
                        ),
                        showCheckmark: false,
                        selected: a.id == account.id,
                        onSelected: (_) => setState(() {
                          _accountId = a.id;
                          _showPage = false;
                        }),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: !crm.isLive(account.id)
                  ? Center(
                      child: EmptyState(
                        Icons.lock_outline,
                        tr(
                          'المجاني فيه رقم واتساب واحد. عملاء "${account.name}" '
                              'محفوظين، والرقم هيرجع يشتغل مع Unlimited.',
                          'The free plan has one WhatsApp number. The customers of '
                              '"${account.name}" are safe, and the number will work again '
                              'with Unlimited.',
                        ),
                        action: FilledButton(
                          onPressed: () => openPlans(context),
                          child: Text(tr('شوف Unlimited', 'See Unlimited')),
                        ),
                      ),
                    )
                  : session == null
                  ? const Center(child: CircularProgressIndicator())
                  : _body(hub, session),
            ),
          ],
        );
      },
    );
  }

  Future<void> _relink(WhatsAppHub hub, WaSession session) async {
    final sure = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: Text(tr('تربط الواتساب من جديد؟', 'Link WhatsApp again?')),
        content: Text(
          tr(
            'هيتفك الربط الحالي وتربط تاني من هنا. عملاءك وتقييماتهم مش '
                'هيتمسحوا. سيب التطبيق مفتوح بعد الربط لحد ما النقل يخلص.',
            "This removes the current link, and you link again from here. "
                "Your customers and their statuses won't be deleted. After "
                "linking, keep the app open until everything is copied.",
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('اربط من جديد', 'Link again')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await attempt(context, () => hub.relink(session));
  }

  Widget _body(WhatsAppHub hub, WaSession session) {
    final web = session.web;
    if (session.status == LinkStatus.failed) {
      return Center(
        child: EmptyState(
          Icons.cloud_off,
          session.error ?? tr('مقدرتش أفتح الواتساب', "Couldn't open WhatsApp"),
          action: FilledButton(
            onPressed: () => hub.retry(session),
            child: Text(tr('جرب تاني', 'Try again')),
          ),
        ),
      );
    }
    if (web == null) return const Center(child: CircularProgressIndicator());
    if (!_showPage && session.status == LinkStatus.ready) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            Icons.check_circle_outline,
            tr(
              'الواتساب مربوط.\n'
                  '${session.chats.length} شات من آخر 90 يوم موجودين في "العملاء"، '
                  'وأي حد جديد يبعت هيظهر هناك.',
              'WhatsApp is linked.\n'
                  '${many(session.chats.length, 'chat')} from the last 90 days '
                  'are in "Customers", and anyone new who writes will show up '
                  'there.',
            ),
            action: Column(
              children: [
                FilledButton(
                  onPressed: widget.onShowContacts,
                  child: Text(tr('افتح العملاء', 'Open customers')),
                ),
                TextButton(
                  onPressed: () => _relink(hub, session),
                  child: Text(
                    tr(
                      'شاتات ناقصة؟ اربط من جديد',
                      'Missing chats? Link again',
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _showPage = true),
                  child: Text(tr('افتح صفحة واتساب ويب', 'Open WhatsApp Web')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!_showPage && session.status == LinkStatus.syncing) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            Icons.sync,
            tr(
              'الواتساب مربوط، وبسحب الشاتات. أول مرة ممكن تاخد كام دقيقة. '
                  'سيب الأبلكيشن مفتوح.',
              'WhatsApp is linked and your chats are loading. The first time '
                  'may take a few minutes. Keep the app open.',
            ),
            action: Column(
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => hub.reload(session),
                  child: Text(tr('حمّل تاني', 'Reload')),
                ),
                TextButton(
                  onPressed: () => setState(() => _showPage = true),
                  child: Text(tr('افتح صفحة واتساب ويب', 'Open WhatsApp Web')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    // A computer's screen is not the phone that links it, so the code itself is
    // all there is to show.
    final wide = PageHost.current?.narrow == false;
    if (wide && !_showPage) {
      final guide = Scope.guideOf(context);
      if (guide != null && !guide.trusted) {
        return BeforeLink(onLink: () => setState(guide.trust));
      }
      return LinkCode(
        session,
        onReload: () => hub.reload(session),
        onPage: () => setState(() => _showPage = true),
      );
    }
    return Column(
      children: [
        Row(
          children: [
            if (_showPage)
              TextButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: Text(
                  session.page.inChat
                      ? tr('الشاتات', 'Chats')
                      : tr('رجوع', 'Back'),
                ),
                onPressed: () => session.page.inChat
                    ? web.runJavaScript('window.__crm && __crm.back()')
                    : setState(() => _showPage = false),
              ),
            const Spacer(),
            if (!wide)
              IconButton(
                tooltip: session.fullPage
                    ? tr('عرض الموبايل', 'Phone view')
                    : tr('عرض الصفحة كاملة', 'Full page view'),
                isSelected: session.fullPage,
                icon: const Icon(Icons.desktop_windows_outlined),
                onPressed: () => hub.toggleFullPage(session),
              ),
            IconButton(
              tooltip: tr('حمّل تاني', 'Reload'),
              icon: const Icon(Icons.refresh),
              onPressed: () => hub.reload(session),
            ),
          ],
        ),
        Expanded(
          child: _Page(key: ObjectKey(web), web: web),
        ),
        if (!wide && session.status == LinkStatus.needsLink)
          LinkHint(key: ObjectKey(session), session: session),
      ],
    );
  }
}

/// Brings a page from behind the app to the front, and puts it back. A page can
/// be in one place at a time, so it leaves the one before it enters the other.
class _Page extends StatefulWidget {
  const _Page({super.key, required this.web});
  final WebViewController web;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  static const _moving = Duration(milliseconds: 150);
  late final _hub = Scope.hubOf(context);
  late final Timer _timer;
  bool _here = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hub;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _hub.show(widget.web, true);
    });
    _timer = Timer(_moving, () => setState(() => _here = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    final hub = _hub;
    final web = widget.web;
    Timer(_moving, () => hub.show(web, false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      // On Windows the page is above all that Flutter draws, a question too.
      _here && (ModalRoute.of(context)?.isCurrent ?? true)
      ? WebViewWidget(controller: widget.web)
      : const Center(child: CircularProgressIndicator());
}

/// The linking code, large, with what to do with it.
class LinkCode extends StatelessWidget {
  const LinkCode(
    this.session, {
    super.key,
    required this.onReload,
    required this.onPage,
  });
  final WaSession session;
  final VoidCallback onReload, onPage;

  @override
  Widget build(BuildContext context) {
    final qr = session.page.qr;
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
              width: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Text(
                    tr('اربط الواتساب', 'Link WhatsApp'),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Text(
                    tr(
                      '1. افتح الواتساب على موبايلك.',
                      '1. Open WhatsApp on your phone.',
                    ),
                  ),
                  Text(
                    tr(
                      '2. ادخل على "الأجهزة المرتبطة".',
                      '2. Go to "Linked devices".',
                    ),
                  ),
                  Text(
                    tr(
                      '3. دوس "ربط جهاز" وصوّر الكود اللي هنا.',
                      '3. Tap "Link a device" and scan the code here.',
                    ),
                  ),
                  Text(
                    tr(
                      'شاتاتك بتفضل على الكمبيوتر ده بس، ومحدش غيرك بيشوفها.',
                      'Your chats stay on this computer only, and nobody else sees them.',
                    ),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: onReload,
                        child: Text(tr('هات كود جديد', 'Get a new code')),
                      ),
                      TextButton(
                        onPressed: onPage,
                        child: Text(
                          tr('افتح صفحة واتساب ويب', 'Open WhatsApp Web'),
                        ),
                      ),
                    ],
                  ),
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
                      semanticLabel: tr('كود الربط', 'Link code'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How to link, on the same phone, without a second screen for the QR code.
class LinkHint extends StatefulWidget {
  const LinkHint({super.key, required this.session});
  final WaSession session;

  @override
  State<LinkHint> createState() => _LinkHintState();
}

class _LinkHintState extends State<LinkHint> {
  late final _server = QrServer(() => widget.session.page.qr);
  String? _address;

  String? get code => widget.session.page.code;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final address = await _server.start();
      if (!mounted) return await _server.stop();
      setState(() => _address = address);
    } catch (e) {
      debugPrint('$e');
    }
  }

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    padding: const EdgeInsets.all(12),
    child: code == null
        ? _address == null
              ? Text(
                  tr(
                    'وصّل الموبايل بالواي فاي، وافتح التبويب ده تاني.',
                    'Connect the phone to Wi-Fi, then open this tab again.',
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'من لابتوب على نفس الواي فاي، افتح العنوان ده في كروم، '
                            'وامسح الـ QR من شاشته:',
                        'On a laptop on the same Wi-Fi, open this address in Chrome '
                            'and scan the QR code on its screen:',
                      ),
                    ),
                    SelectableText(
                      _address!,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(tr('الكود: ', 'Code: ')),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SelectableText(
                        code!,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontSize: 30,
                          letterSpacing: 3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('انسخ الكود', 'Copy code'),
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: code!.replaceAll('-', '')),
                      );
                      if (context.mounted) {
                        toast(context, tr('الكود اتنسخ', 'Code copied'));
                      }
                    },
                  ),
                ],
              ),
              Text(
                tr(
                  'افتح الواتساب بتاع الرقم ده: الأجهزة المرتبطة، ربط جهاز، '
                      'الربط برقم الهاتف، واكتب الكود.',
                  'Open the WhatsApp of this number: Linked devices, Link a '
                      'device, Link with phone number, then enter the code.',
                ),
              ),
            ],
          ),
  );
}
