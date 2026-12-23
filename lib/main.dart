import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'app.dart';
import 'autopilot.dart';
import 'channels.dart';
import 'chat_export.dart';
import 'config.dart';
import 'meta_hub.dart';
import 'reminders.dart';
import 'reply_watch.dart';
import 'store.dart';
import 'ui/login.dart';
import 'wa_hub.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  final crm = Crm(SupabaseApi(), Reminders());
  final hub = WhatsAppHub(crm);
  final meta = MetaHub(crm);
  final replies = ReplyWatch(crm, hub, meta);
  final shared = SharedChats();
  bool signedIn() => Supabase.instance.client.auth.currentSession != null;
  // Works without any page of the app on screen.
  Autopilot(crm, hub)
      .listen(
        signedIn: signedIn,
        onLook: () => replies.look().ignore(),
        onShared: () => shared.look().ignore(),
        onOpened: () => crm.reminders.opened().ignore(),
      )
      .catchError((Object e) => debugPrint('Auto: $e'));
  replies.start(signedIn: signedIn).ignore();
  shared.look().ignore();
  runApp(
    App(
      crm: crm,
      hub: hub,
      meta: meta,
      replies: replies,
      shared: shared,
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
