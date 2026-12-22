import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app.dart';
import '../wa_hub.dart';
import 'accounts_page.dart';
import 'common.dart';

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
          'ضيف أكونت الأول (كورسات، بوند...) وبعدها اربط الواتساب بتاعه.',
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
              child: session == null
                  ? const Center(child: CircularProgressIndicator())
                  : _body(hub, session),
            ),
          ],
        );
      },
    );
  }

  Widget _body(WhatsAppHub hub, WaSession session) {
    final web = session.web;
    if (session.status == WaStatus.failed) {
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
    if (!_showPage && session.status == WaStatus.ready) {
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
                  onPressed: () => setState(() => _showPage = true),
                  child: const Text('افتح صفحة واتساب ويب'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!_showPage && session.status == WaStatus.syncing) {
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
          child: WebViewWidget(key: ObjectKey(web), controller: web),
        ),
        if (session.status == WaStatus.needsLink)
          LinkHint(code: session.page.code),
      ],
    );
  }
}

/// How to link, on the same phone, without a second screen for the QR code.
class LinkHint extends StatelessWidget {
  const LinkHint({super.key, this.code});
  final String? code;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    padding: const EdgeInsets.all(12),
    child: code == null
        ? const Text(
            'دوس في الصفحة على "Log in with phone number" '
            '(الدخول برقم الهاتف)، واختار مصر واكتب رقم الأكونت ده. '
            'هيطلعلك كود تربط بيه.',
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
