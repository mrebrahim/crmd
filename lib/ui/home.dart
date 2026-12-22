import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../store.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'contact_form.dart';
import 'contacts_tab.dart';
import 'today_tab.dart';
import 'whatsapp_tab.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _whatsApp = 2;

  int _tab = 0;
  final _whatsAppKey = GlobalKey<WhatsAppTabState>();
  bool _whatsAppUsed = false;
  bool _inChat = false;
  late final Crm _crm = Scope.read(context);
  bool _failed = false;
  late final AppLifecycleListener _lifecycle;
  DateTime _loadedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    // "Today" moves on while the app sits in the background.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (DateTime.now().difference(_loadedAt).inMinutes >= 5) _load();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _crm.chatRequest.addListener(_openChat);
      _load();
      Scope.read(context).reminders.askPermission();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _crm.chatRequest.removeListener(_openChat);
    super.dispose();
  }

  void _select(int tab) => setState(() {
    _tab = tab;
    if (tab == _whatsApp) _whatsAppUsed = true;
  });

  void _openChat() {
    final contact = _crm.chatRequest.value;
    if (contact?.accountId == null) return;
    _crm.chatRequest.value = null;
    _select(_whatsApp);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _whatsAppKey.currentState?.open(contact!.accountId!, contact),
    );
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _failed = false);
    try {
      await Scope.read(context).load();
      _loadedAt = DateTime.now();
    } catch (e) {
      debugPrint('$e');
      if (!mounted) return;
      setState(() => _failed = true);
      if (Scope.read(context).loaded) {
        toast(context, 'مقدرتش أحدث البيانات. اتأكد من النت');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final whatsApp = _tab == _whatsApp;
    final fullScreen = whatsApp && _inChat;
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (fullScreen) {
          _whatsAppKey.currentState?.closeChat();
        } else {
          _select(0);
        }
      },
      child: Scaffold(
        appBar: whatsApp
            ? null
            : AppBar(
                title: Text(_tab == 0 ? 'النهارده' : 'العملاء'),
                actions: [
                  IconButton(
                    tooltip: 'الأكونتات',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const AccountsPage(),
                      ),
                    ),
                  ),
                ],
              ),
        body: !crm.loaded
            ? Center(
                child: _failed
                    ? EmptyState(
                        Icons.cloud_off,
                        'مقدرتش أجيب البيانات. اتأكد من النت',
                        action: FilledButton(
                          onPressed: _load,
                          child: const Text('جرب تاني'),
                        ),
                      )
                    : const CircularProgressIndicator(),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (!whatsApp)
                    RefreshIndicator(
                      onRefresh: _load,
                      child: _tab == 0 ? const TodayTab() : const ContactsTab(),
                    ),
                  // Stays alive behind the other tabs: WhatsApp takes a few
                  // seconds to load.
                  if (_whatsAppUsed)
                    Offstage(
                      offstage: !whatsApp,
                      child: SafeArea(
                        child: WhatsAppTab(
                          key: _whatsAppKey,
                          onChatOpen: (open) => setState(() => _inChat = open),
                        ),
                      ),
                    ),
                ],
              ),
        floatingActionButton: !crm.loaded || whatsApp
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const ContactForm()),
                ),
                icon: const Icon(Icons.person_add),
                label: const Text('عميل جديد'),
              ),
        bottomNavigationBar: fullScreen
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.today),
                    label: 'النهارده',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.people),
                    label: 'العملاء',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.chat),
                    label: 'واتساب',
                  ),
                ],
              ),
      ),
    );
  }
}
