import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/app.dart';
import 'package:sales_crm/channels.dart';
import 'package:sales_crm/meta_hub.dart';
import 'package:sales_crm/reminders.dart';
import 'package:sales_crm/reply_watch.dart';
import 'package:sales_crm/store.dart';
import 'package:sales_crm/wa_hub.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

import '../test/fake_api.dart';

/// On a real Windows, with nobody signed in and nothing linked.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  VideoPlayerMediaKit.ensureInitialized(windows: true);

  testWidgets('a voice note and a video as WhatsApp sends them play', (
    t,
  ) async {
    Future<void> plays(String name, int seconds) async {
      final player = VideoPlayerController.file(
        File('${Directory.current.path}/test/files/$name'),
      );
      await t.pumpWidget(MaterialApp(home: VideoPlayer(player)));
      await player.initialize().timeout(const Duration(seconds: 30));
      debugPrint('$name: ${player.value.duration} ${player.value.size}');
      expect(
        player.value.duration.inMilliseconds,
        closeTo(seconds * 1000, 400),
      );
      await player.play();
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 250));
        if (player.value.position > const Duration(milliseconds: 500)) break;
      }
      expect(
        player.value.position,
        greaterThan(const Duration(milliseconds: 500)),
      );
      if (name.endsWith('mp4')) expect(player.value.size.width, 160);
      await player.pause();
      await t.pumpWidget(const SizedBox());
      await player.dispose();
    }

    await plays('voice.ogg', 3);
    await plays('video.mp4', 2);
  });

  testWidgets('the whole app shows the code to link WhatsApp with', (t) async {
    await initializeDateFormatting('ar');
    final crm = Crm(FakeApi(), Reminders());
    await crm.saveAccount(null, {
      'name': 'الفرع الرئيسي',
      'color': 0xFF2563EB,
      'whatsapp_app': 'any',
    });
    final hub = WhatsAppHub(crm);
    final meta = MetaHub(crm);
    expect(hub.supported, isTrue);
    await t.pumpWidget(
      App(
        crm: crm,
        hub: hub,
        meta: meta,
        replies: ReplyWatch(crm, hub, meta),
        launcher: Launcher(),
        onSignOut: () async {},
        gate: (home) => home,
      ),
    );
    Future<void> until(Finder what) async {
      for (var i = 0; i < 240 && what.evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(what, findsWidgets);
    }

    await until(find.text('واتساب'));
    await t.tap(find.text('واتساب').first);
    await until(find.bySemanticsLabel('كود الربط'));
    debugPrint('code shown: ${hub.sessions.single.status}');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
