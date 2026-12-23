import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app.dart';
import '../qr_server.dart';
import '../chats.dart';
import '../wa_hub.dart';
import 'accounts_page.dart';
import 'common.dart';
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
      return const Center(
        child: EmptyState(Icons.chat, 'الواتساب بيشتغل على الأندرويد بس'),
      );
    }
    final account = crm.account(_accountId) ?? crm.accounts.firstOrNull;
    if (account == null) {
      return Center(
        child: EmptyState(
          Icons.chat,
          'ضيف أكونت الأول، زي فرع أو قسم مبيعات، وبعدها اربط الواتساب بتاعه.',
          action: FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AccountsPage()),
            ),
            child: const Text('ضيف أكونت'),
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
                        'المجاني فيه رقم واتساب واحد. عملاء "${account.name}" '
                        'محفوظين، والرقم هيرجع يشتغل مع Unlimited.',
                        action: FilledButton(
                          onPressed: () => openPlans(context),
                          child: const Text('شوف Unlimited'),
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
      builder: (context) => AlertDialog(
        title: const Text('تربط الواتساب من جديد؟'),
        content: const Text(
          'هيتفك الربط الحالي وتربط تاني من هنا. عملاءك وتقييماتهم مش '
          'هيتمسحوا. سيب التطبيق مفتوح بعد الربط لحد ما النقل يخلص.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('اربط من جديد'),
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
          session.error ?? 'مقدرتش أفتح الواتساب',
          action: FilledButton(
            onPressed: () => hub.retry(session),
            child: const Text('جرب تاني'),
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
            'الواتساب مربوط.\n'
            '${session.chats.length} شات من آخر 90 يوم موجودين في "العملاء"، '
            'وأي حد جديد يبعت هيظهر هناك.',
            action: Column(
              children: [
                FilledButton(
                  onPressed: widget.onShowContacts,
                  child: const Text('افتح العملاء'),
                ),
                TextButton(
                  onPressed: () => _relink(hub, session),
                  child: const Text('شاتات ناقصة؟ اربط من جديد'),
                ),
                TextButton(
                  onPressed: () => setState(() => _showPage = true),
                  child: const Text('افتح صفحة واتساب ويب'),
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
            'الواتساب مربوط، وبسحب الشاتات. أول مرة ممكن تاخد كام دقيقة. '
            'سيب الأبلكيشن مفتوح.',
            action: Column(
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => hub.reload(session),
                  child: const Text('حمّل تاني'),
                ),
                TextButton(
                  onPressed: () => setState(() => _showPage = true),
                  child: const Text('افتح صفحة واتساب ويب'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      children: [
        Row(
          children: [
            if (_showPage)
              TextButton.icon(
                icon: const Icon(Icons.arrow_back),
                label: Text(session.page.inChat ? 'الشاتات' : 'رجوع'),
                onPressed: () => session.page.inChat
                    ? web.runJavaScript('window.__crm && __crm.back()')
                    : setState(() => _showPage = false),
              ),
            const Spacer(),
            IconButton(
              tooltip: session.fullPage ? 'عرض الموبايل' : 'عرض الصفحة كاملة',
              isSelected: session.fullPage,
              icon: const Icon(Icons.desktop_windows_outlined),
              onPressed: () => hub.toggleFullPage(session),
            ),
            IconButton(
              tooltip: 'حمّل تاني',
              icon: const Icon(Icons.refresh),
              onPressed: () => hub.reload(session),
            ),
          ],
        ),
        Expanded(
          child: _Page(key: ObjectKey(web), web: web),
        ),
        if (session.status == LinkStatus.needsLink)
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
  Widget build(BuildContext context) => _here
      ? WebViewWidget(controller: widget.web)
      : const Center(child: CircularProgressIndicator());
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
              ? const Text('وصّل الموبايل بالواي فاي، وافتح التبويب ده تاني.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'من لابتوب على نفس الواي فاي، افتح العنوان ده في كروم، '
                      'وامسح الـ QR من شاشته:',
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
                  const Text('الكود: '),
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
                    tooltip: 'انسخ الكود',
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: code!.replaceAll('-', '')),
                      );
                      if (context.mounted) toast(context, 'الكود اتنسخ');
                    },
                  ),
                ],
              ),
              const Text(
                'افتح الواتساب بتاع الرقم ده: الأجهزة المرتبطة، ربط جهاز، '
                'الربط برقم الهاتف، واكتب الكود.',
              ),
            ],
          ),
  );
}
