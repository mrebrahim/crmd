import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../desk.dart';
import '../models.dart';
import '../platform/device.dart';
import '../store.dart';
import '../wa_hub.dart';
import 'accounts_page.dart';
import 'brand.dart';
import 'broadcast_page.dart';
import 'common.dart';
import 'contact_form.dart';
import 'contact_page.dart';
import 'contacts_tab.dart';
import 'import_page.dart';
import 'loading_page.dart';
import 'onboarding.dart';
import 'templates.dart';
import 'today_tab.dart';
import 'tour.dart';
import 'video_page.dart';
import 'welcome.dart';
import 'whatsapp_tab.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _contacts = 1, _whatsApp = 2;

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
    _desk?.removeListener(_followDesk);
    _lifecycle.dispose();
    super.dispose();
  }

  WhatsAppHub? _hub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final desk = Scope.deskOf(context);
    if (desk != _desk) {
      _desk?.removeListener(_followDesk);
      _desk = desk..addListener(_followDesk);
    }
    final hub = Scope.hubOf(context);
    if (hub == _hub) return;
    _hub?.removeListener(_showLinking);
    _hub = hub..addListener(_showLinking);
  }

  Desk? _desk;

  /// A customer opened from anywhere stands in the customers' own place.
  void _followDesk() {
    final find = _desk!.takeSearch();
    final place = _desk!.takePlace();
    if (place != null) return _select(place);
    setState(() {
      if (find || _desk!.contact != null) _tab = _contacts;
    });
    if (!find) return;
    if (!_wide && _desk!.contact != null) _desk!.open(null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _desk!.search.requestFocus();
    });
  }

  bool get _wide => MediaQuery.sizeOf(context).width >= 1000;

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
    final guide = Scope.guideOf(context);
    if (guide != null && !guide.welcomed) {
      return WelcomePage(onDone: () => setState(guide.welcome));
    }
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
          : onDesktop
          ? _window(context, crm, hub)
          : _home(context, crm, hub),
    );
  }

  final _open = GlobalKey();

  /// The places of a computer's side menu, in their order.
  static const _places = [
    (Icons.today_outlined, Icons.today, 'النهارده'),
    (Icons.people_outline, Icons.people, 'العملاء'),
    (Icons.chat_outlined, Icons.chat, 'واتساب'),
    (Icons.bolt_outlined, Icons.bolt, 'رسايل جاهزة'),
    (Icons.campaign_outlined, Icons.campaign, 'رسالة جماعية'),
    (Icons.settings_outlined, Icons.settings, 'الإعدادات'),
  ];

  Widget _window(BuildContext context, Crm crm, WhatsAppHub hub) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NavigationRail(
            backgroundColor: colors.surface,
            labelType: NavigationRailLabelType.all,
            scrollable: true,
            selectedIndex: _tab,
            onDestinationSelected: _select,
            leading: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: Brand.gradient,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const BrandMark(),
              ),
            ),
            // Not inside the tour itself.
            trailing: Scope.guideOf(context) == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      children: [
                        TextButton(
                          onPressed: () => openTour(context),
                          child: const Text('إزاي بيشتغل؟'),
                        ),
                        TextButton(
                          onPressed: () => openFilm(context),
                          child: const Text('الفيديو'),
                        ),
                      ],
                    ),
                  ),
            destinations: [
              for (final (icon, selected, label) in _places)
                NavigationRailDestination(
                  icon: Icon(icon),
                  selectedIcon: Icon(selected),
                  label: Text(label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              children: [
                if (crm.loaded &&
                    (hub.loadingAll.isNotEmpty || hub.lacking != null))
                  LoadingBar(hub),
                Expanded(
                  child: !crm.loaded
                      ? _waiting()
                      : switch (_tab) {
                          0 => _middle(
                            TodayTab(
                              onInbox: () => _select(_contacts, Status.inbox),
                            ),
                          ),
                          _contacts => _customers(context, crm),
                          _whatsApp => WhatsAppTab(
                            onShowContacts: () => _select(_contacts),
                          ),
                          3 => _middle(const TemplatesPage()),
                          4 => _middle(const BroadcastPage()),
                          _ => _middle(const AccountsPage()),
                        },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _middle(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: child,
    ),
  );

  /// The list, the chat, and what is known of the customer, side by side while
  /// there is room.
  Widget _customers(BuildContext context, Crm crm) {
    final id = _desk!.contact;
    final wide = _wide;
    final page = id == null || crm.contact(id) == null
        ? null
        : KeyedSubtree(
            key: _open,
            child: ContactPage(
              key: ValueKey(id),
              id: id,
              onClose: () => _desk!.open(null),
              back: wide ? null : () => _desk!.open(null),
            ),
          );
    if (!wide && page != null) return page;
    final list = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const ContactForm(),
                    ),
                  ),
                  icon: const Icon(Icons.person_add),
                  label: const Text('عميل جديد'),
                ),
              ),
              IconButton(
                tooltip: 'عملاء من صورة أو ملف',
                icon: const Icon(Icons.document_scanner_outlined),
                onPressed: () => openImport(context),
              ),
              IconButton(
                tooltip: 'حدّث',
                icon: const Icon(Icons.refresh),
                onPressed: () async {
                  final meta = Scope.metaOf(context);
                  await _load();
                  await meta.lookAll();
                },
              ),
            ],
          ),
        ),
        Expanded(child: ContactsTab(initialStatus: _contactsStatus)),
      ],
    );
    if (!wide) return list;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 370, child: Pointed(Spot.list, child: list)),
        const VerticalDivider(width: 1),
        Expanded(
          child:
              page ??
              const Center(
                child: EmptyState(
                  Icons.chat_outlined,
                  'اختار عميل من القايمة، والشات وبياناته هيفتحوا هنا.',
                ),
              ),
        ),
      ],
    );
  }

  Widget _waiting() => Center(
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
  );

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
                  ? _waiting()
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
