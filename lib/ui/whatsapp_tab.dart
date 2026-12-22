import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../app.dart';
import '../models.dart';
import '../whatsapp_page.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'contact_form.dart';
import 'result_sheet.dart';

/// WhatsApp itself, one linked session per sales account, with the open
/// chat's customer underneath.
class WhatsAppTab extends StatefulWidget {
  const WhatsAppTab({super.key, required this.onChatOpen});

  /// Lets the page around give the open chat the whole screen.
  final ValueChanged<bool> onChatOpen;

  @override
  State<WhatsAppTab> createState() => WhatsAppTabState();
}

class WhatsAppTabState extends State<WhatsAppTab> {
  static const _native = MethodChannel('sales_crm/native');

  WebViewController? _web;
  String? _accountId;
  ChatState _chat = const ChatState();
  bool _fullPage = false;
  String? _error;

  bool get inChat => _chat.inChat;

  void _setChat(ChatState chat) {
    if (!mounted) return;
    setState(() => _chat = chat);
    widget.onChatOpen(chat.inChat);
  }

  /// Back from the chat to the list.
  void closeChat() => _web?.runJavaScript('window.__crm && __crm.back()');

  /// Opens [accountId]'s WhatsApp, on [contact]'s chat when given.
  Future<void> open(String accountId, [Contact? contact]) async {
    final url = Uri.https(
      'web.whatsapp.com',
      contact == null ? '/' : '/send',
      contact == null ? null : {'phone': contact.phone},
    );
    if (_accountId == accountId && _web != null) {
      if (contact != null) {
        _setChat(const ChatState());
        await _web!.loadRequest(url);
      }
      return;
    }
    _setChat(const ChatState());
    setState(() {
      _accountId = accountId;
      _error = null;
      _web = null;
    });
    try {
      final web = await _create(accountId);
      if (!mounted || _accountId != accountId) return;
      setState(() => _web = web);
      await web.loadRequest(url);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.message == 'outdated'
            ? 'حدّث "Android System WebView" و Chrome من جوجل بلاي وجرب تاني'
            : 'مقدرتش أفتح الواتساب. جرب تاني',
      );
      debugPrint('$e');
    }
  }

  Future<WebViewController> _create(String accountId) async {
    final web = WebViewController();
    final android = web.platform as AndroidWebViewController;
    // Has to come first: a used web view cannot change its profile.
    await _native.invokeMethod<void>('prepareWebView', {
      'id': android.webViewIdentifier,
      'profile': 'account-$accountId',
    });
    await web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await web.addJavaScriptChannel(
      'CRM',
      onMessageReceived: (m) {
        if (identical(web, _web)) _setChat(ChatState.parse(m.message));
      },
    );
    await web.setNavigationDelegate(
      NavigationDelegate(
        // The page moves on by itself while loading, so ask more than once;
        // the script runs only the first time on each page.
        onPageFinished: (_) => _inject(web),
        onProgress: (progress) {
          if (progress > 60) _inject(web);
        },
        onUrlChange: (_) => _inject(web),
        onNavigationRequest: (request) {
          final uri = Uri.parse(request.url);
          if (uri.host == 'web.whatsapp.com' || uri.scheme == 'blob') {
            return NavigationDecision.navigate;
          }
          if (request.isMainFrame) {
            unawaited(
              launchUrl(
                uri,
                mode: LaunchMode.externalApplication,
              ).then((_) {}, onError: (Object e) => debugPrint('$e')),
            );
          }
          return NavigationDecision.prevent;
        },
      ),
    );
    await web.platform.setOnPlatformPermissionRequest((request) async {
      final voiceOnly = request.types.every(
        (t) => t == WebViewPermissionResourceType.microphone,
      );
      if (voiceOnly && await _native.invokeMethod<bool>('microphone') == true) {
        await request.grant();
      } else {
        await request.deny();
      }
    });
    await android.setMediaPlaybackRequiresUserGesture(false);
    await android.setOnShowFileSelector((params) async {
      final many = params.mode == FileSelectorMode.openMultiple;
      return _pickFiles(many);
    });
    return web;
  }

  Future<void> _inject(WebViewController web) async {
    try {
      await web.runJavaScript('window.__crmFull = $_fullPage;$whatsAppScript');
    } on PlatformException catch (e) {
      debugPrint('$e');
    }
  }

  Future<List<String>> _pickFiles(bool many) async {
    final files = many
        ? await FilePicker.pickFiles()
        : [?await FilePicker.pickFile()];
    return [for (final f in files) f.uri.toString()];
  }

  Future<void> _toggleFullPage() async {
    final web = _web;
    if (web == null) return;
    setState(() => _fullPage = !_fullPage);
    await (web.platform as AndroidWebViewController).setUseWideViewPort(
      _fullPage,
    );
    await web.reload();
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Center(
        child: EmptyState(Icons.chat, 'الواتساب بيفتح على الأندرويد بس'),
      );
    }
    if (crm.accounts.isEmpty) {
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
    final gone = crm.account(_accountId) == null;
    if (gone) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final first = crm.accounts.firstOrNull;
        if (mounted && first != null && crm.account(_accountId) == null) {
          open(first.id);
        }
      });
    }
    return Column(
      children: [
        if (!_chat.inChat)
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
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
                            selected: a.id == _accountId,
                            onSelected: (_) => open(a.id),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: _fullPage ? 'عرض الموبايل' : 'عرض الصفحة كاملة',
                  isSelected: _fullPage,
                  icon: const Icon(Icons.desktop_windows_outlined),
                  onPressed: _toggleFullPage,
                ),
                IconButton(
                  tooltip: 'حمّل تاني',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _web?.reload(),
                ),
              ],
            ),
          ),
        Expanded(
          child: _error != null
              ? Center(
                  child: EmptyState(
                    Icons.error_outline,
                    _error!,
                    action: FilledButton(
                      onPressed: () => open(_accountId!),
                      child: const Text('جرب تاني'),
                    ),
                  ),
                )
              : _web == null
              ? const Center(child: CircularProgressIndicator())
              : WebViewWidget(key: ObjectKey(_web), controller: _web!),
        ),
        if (_chat.linked == false) LinkHint(code: _chat.code),
        if (_chat.inChat)
          CustomerBar(chat: _chat, accountId: _accountId!, onBack: closeChat),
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

/// The CRM side of the open chat.
class CustomerBar extends StatelessWidget {
  const CustomerBar({
    super.key,
    required this.chat,
    required this.accountId,
    required this.onBack,
  });
  final ChatState chat;
  final String accountId;
  final VoidCallback onBack;

  void _register(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ContactForm(
        initial: {
          'name': chat.title == null || chat.title!.startsWith('+')
              ? null
              : chat.title,
          'phone': chat.phone == null ? null : '+${chat.phone}',
          'account_id': accountId,
          'source': sources.first,
          'wa_name': chat.title,
        },
      ),
    ),
  );

  Future<void> _link(BuildContext context) async {
    final contact = await showSheet<Contact>(context, const _ContactPicker());
    if (contact == null || !context.mounted) return;
    await attempt(
      context,
      () => Scope.read(context).saveContact(contact.id, {
        'wa_name': chat.title,
        'account_id': accountId,
        if (contact.phone == null && chat.phone != null) 'phone': chat.phone,
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final contact = Scope.watch(context)
        .byChat(phone: chat.phone, title: chat.title, accountId: accountId);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: 'رجوع للشاتات',
              icon: const Icon(Icons.arrow_back),
              onPressed: onBack,
            ),
            if (chat.isGroup)
              const Expanded(child: Text('جروب'))
            else if (contact == null) ...[
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _register(context),
                  icon: const Icon(Icons.person_add),
                  label: const Text('سجل العميل'),
                ),
              ),
              TextButton(
                onPressed: () => _link(context),
                child: const Text('متسجل قبل كده'),
              ),
            ] else ...[
              Expanded(
                child: InkWell(
                  onTap: () => openContact(context, contact.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        contact.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      StatusBadge(contact.status),
                    ],
                  ),
                ),
              ),
              if (contact.phone != null)
                IconButton.filledTonal(
                  tooltip: 'اتصل',
                  icon: const Icon(Icons.call),
                  onPressed: () => callContact(context, contact),
                ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: () => showSheet<void>(
                  context,
                  ResultSheet(
                    contact: contact,
                    kind: FollowUpKind.message,
                    type: ActivityType.whatsapp,
                  ),
                ),
                child: const Text('قيّم'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContactPicker extends StatefulWidget {
  const _ContactPicker();

  @override
  State<_ContactPicker> createState() => _ContactPickerState();
}

class _ContactPickerState extends State<_ContactPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final found = Scope.read(context).contacts
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              (c.phone?.contains(q.replaceFirst(RegExp('^0'), '')) ?? false),
        )
        .take(20);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'مين العميل ده؟ اسم أو رقم',
          ),
        ),
        for (final c in found)
          ListTile(
            title: Text(c.name),
            subtitle: c.phone == null
                ? null
                : Text(
                    '+${c.phone}',
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.right,
                  ),
            onTap: () => Navigator.pop(context, c),
          ),
      ],
    );
  }
}
