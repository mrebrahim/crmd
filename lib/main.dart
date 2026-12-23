import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'app.dart';
import 'autopilot.dart';
import 'channels.dart';
import 'config.dart';
import 'meta_hub.dart';
import 'reminders.dart';
import 'store.dart';
import 'ui/login.dart';
import 'wa_hub.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  final crm = Crm(SupabaseApi(), Reminders());
  final hub = WhatsAppHub(crm);
  // Works without any page of the app on screen.
  Autopilot(crm, hub)
      .listen(
        signedIn: () => Supabase.instance.client.auth.currentSession != null,
        onOpened: () => crm.reminders.opened().ignore(),
      )
      .catchError((Object e) => debugPrint('Auto: $e'));
  runApp(
    App(
      crm: crm,
      hub: hub,
      meta: MetaHub(crm),
      launcher: Launcher(),
      onSignOut: () async {
        crm.clear();
        await Supabase.instance.client.auth.signOut();
      },
      gate: (home) => StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, _) =>
            Supabase.instance.client.auth.currentSession == null
            ? const LoginPage()
            : home,
      ),
    ),
  );
}
