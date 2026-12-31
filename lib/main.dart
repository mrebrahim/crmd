import 'dart:io';

import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'app.dart';
import 'auto_reply.dart';
import 'autopilot.dart';
import 'channels.dart';
import 'chat_export.dart';
import 'config.dart';
import 'guide.dart';
import 'meta_hub.dart';
import 'platform/device.dart';
import 'platform/player.dart';
import 'reminders.dart';
import 'reply_watch.dart';
import 'store.dart';
import 'ui/login.dart';
import 'wa_hub.dart';
import 'words.dart';

/// When the program was opened, for finding out why it did not. Nothing of the
/// user or a customer is ever in it.
Future<File?> _note(String what, [File? to]) async {
  if (!onDesktop) return null;
  try {
    final file =
        to ??
        File('${(await getApplicationCacheDirectory()).path}/zabonak.log');
    await file.parent.create(recursive: true);
    if (what == 'start' &&
        await file.exists() &&
        await file.length() > 100 * 1024) {
      await file.delete();
    }
    await file.writeAsString(
      '${DateTime.now().toIso8601String()} $what\n',
      mode: FileMode.append,
      flush: true,
    );
    return file;
  } catch (e) {
    debugPrint('Log: $e');
    return null;
  }
}

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage(args);
  // Windows itself does not play what WhatsApp records. Phones do.
  useDesktopPlayer();
  final from = await _note('start');
  for (final l in Lang.values) {
    await initializeDateFormatting(l.name);
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  final crm = Crm(SupabaseApi(), Reminders());
  final hub = WhatsAppHub(crm);
  final meta = MetaHub(crm);
  final replies = ReplyWatch(crm, hub, meta);
  final shared = SharedChats();
  final guide = onDesktop ? Guide() : null;
  await guide?.load();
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
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => _note('shown signedIn=${signedIn()}', from).ignore(),
  );
  replies.start(signedIn: signedIn).ignore();
  shared.look().ignore();
  final auto = onDesktop ? AutoReply(crm, hub, meta) : null;
  auto?.start().ignore();
  runApp(
    App(
      crm: crm,
      hub: hub,
      meta: meta,
      replies: replies,
      shared: shared,
      launcher: Launcher(),
      guide: guide,
      auto: auto,
      onSignOut: () async {
        // Never the next user's customers.
        await auto?.turn(false);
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
