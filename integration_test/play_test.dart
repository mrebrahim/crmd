import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sales_crm/chat_media.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

/// Needs a real Windows with something to play sound on.
void main() {
  // Draws when the app asks for it, as for a user, not when the test does.
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  VideoPlayerMediaKit.ensureInitialized(windows: true);

  testWidgets('a voice note and a video as WhatsApp sends them play', (
    t,
  ) async {
    Future<void> plays(String name, int seconds) async {
      final player = VideoPlayerController.file(
        File('${Directory.current.path}/test/files/$name'),
      );
      await t.pumpWidget(MaterialApp(home: VideoPlayer(player)));
      await preparePlayer(player);
      debugPrint('$name: ${player.value.duration} ${player.value.size}');
      expect(
        player.value.duration.inMilliseconds,
        closeTo(seconds * 1000, 400),
      );
      await player.play();
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 250));
        final v = player.value;
        debugPrint(
          'PLAY $name $i ${v.position} playing=${v.isPlaying} '
          'buffering=${v.isBuffering} done=${v.isCompleted} '
          'error=${v.errorDescription}',
        );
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
}
