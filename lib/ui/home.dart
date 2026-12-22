import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'contact_form.dart';
import 'contacts_tab.dart';
import 'today_tab.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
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
      _load();
      Scope.read(context).reminders.askPermission();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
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
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? 'النهارده' : 'العملاء'),
        actions: [
          IconButton(
            tooltip: 'الأكونتات',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AccountsPage()),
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
          : RefreshIndicator(
              onRefresh: _load,
              child: _tab == 0 ? const TodayTab() : const ContactsTab(),
            ),
      floatingActionButton: !crm.loaded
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
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today), label: 'النهارده'),
          NavigationDestination(icon: Icon(Icons.people), label: 'العملاء'),
        ],
      ),
    );
  }
}
