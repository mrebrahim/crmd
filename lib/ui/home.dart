import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../store.dart';
import '../wa_hub.dart';
import 'accounts_page.dart';
import 'broadcast_page.dart';
import 'common.dart';
import 'contact_form.dart';
import 'contacts_tab.dart';
import 'import_page.dart';
import 'loading_page.dart';
import 'onboarding.dart';
import 'templates.dart';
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
  Status? _contactsStatus;
  bool _failed = false;
  late final AppLifecycleListener _lifecycle;
  DateTime _loadedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    // "Today" moves on while the app sits in the background.
    _lifecycle = AppLifecycleListener(
      onPause: () => Scope.metaOf(context).pause(),
      onResume: () {
        Scope.hubOf(context).resume();
        Scope.metaOf(context).resume();
        if (DateTime.now().difference(_loadedAt).inMinutes >= 5) _load();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      Scope.read(context).reminders.askPermission();
    });
  }

  @override
  void dispose() {
    _hub?.removeListener(_showLinking);
    _lifecycle.dispose();
    super.dispose();
  }

  WhatsAppHub? _hub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hub = Scope.hubOf(context);
    if (hub == _hub) return;
    _hub?.removeListener(_showLinking);
    _hub = hub..addListener(_showLinking);
  }

  void _showLinking() {
    if (_hub!.takeLinkAsk()) _select(_whatsApp);
  }

  void _select(int tab, [Status? status]) => setState(() {
    _tab = tab;
    _contactsStatus = status;
  });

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
    if (crm.loaded && crm.billing?.business == null) {
      return OnboardingPage(onDone: () => _select(_whatsApp));
    }
    final hub = Scope.hubOf(context);
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) =>
          crm.loaded && hub.loadingAll.isNotEmpty && !hub.skipped
          ? LoadingPage(hub)
          : crm.loaded && hub.lacking != null && !hub.skipped
          ? LackingPage(
              hub,
              hub.lacking!,
              onRelink: () => setState(() => _tab = _whatsApp),
            )
          : _home(context, crm, hub),
    );
  }

  Widget _home(BuildContext context, Crm crm, WhatsAppHub hub) {
    final whatsApp = _tab == _whatsApp;
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(0);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(const ['النهارده', 'العملاء', 'واتساب'][_tab]),
          actions: [
            if (crm.loaded && !whatsApp)
              IconButton(
                tooltip: 'عملاء من صورة أو ملف',
                icon: const Icon(Icons.document_scanner_outlined),
                onPressed: () => openImport(context),
              ),
            IconButton(
              tooltip: 'رسالة جماعية',
              icon: const Icon(Icons.campaign_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const BroadcastPage()),
              ),
            ),
            IconButton(
              tooltip: 'الرسايل الجاهزة',
              icon: const Icon(Icons.bolt),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const TemplatesPage()),
              ),
            ),
            IconButton(
              tooltip: 'الإعدادات',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const AccountsPage()),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            if (crm.loaded &&
                (hub.loadingAll.isNotEmpty || hub.lacking != null))
              LoadingBar(hub),
            Expanded(
              child: !crm.loaded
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
                  : whatsApp
                  ? WhatsAppTab(onShowContacts: () => _select(1))
                  : RefreshIndicator(
                      onRefresh: () async {
                        final meta = Scope.metaOf(context);
                        await _load();
                        await meta.lookAll();
                      },
                      child: _tab == 0
                          ? TodayTab(onInbox: () => _select(1, Status.inbox))
                          : ContactsTab(initialStatus: _contactsStatus),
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
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _select,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.today_outlined),
              selectedIcon: Icon(Icons.today),
              label: 'النهارده',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'العملاء',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_outlined),
              selectedIcon: Icon(Icons.chat),
              label: 'واتساب',
            ),
          ],
        ),
      ),
    );
  }
}
