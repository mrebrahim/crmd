// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Not a check: tells what the player does with a video, in several ways.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  MediaKit.ensureInitialized();
  for (final (name, picture, hardware, set, first, wait) in [
    ('at once', true, true, <String, String>{}, false, 0),
    ('after a voice', true, true, <String, String>{}, true, 0),
    ('after a voice, later', true, true, <String, String>{}, true, 1000),
  ]) {
    testWidgets(name, (t) async {
      final from = Stopwatch()..start();
      void say(Object? what) =>
          debugPrint('WHY $name ${from.elapsedMilliseconds}: $what');
      final player = Player(
        configuration: const PlayerConfiguration(logLevel: MPVLogLevel.v),
      );
      player.stream.log.listen((l) {
        if (RegExp('ao|vo|vd|cplayer|libmpv').hasMatch(l.prefix)) {
          say('${l.prefix} ${l.level} ${l.text.trim()}');
        }
      });
      player.stream.completed.listen((c) => say('completed $c'));
      player.stream.playing.listen((c) => say('playing $c'));
      final draw = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => WidgetsBinding.instance.scheduleFrame(),
      );
      if (picture) {
        final video = VideoController(
          player,
          configuration: VideoControllerConfiguration(
            enableHardwareAcceleration: hardware,
          ),
        );
        await t.pumpWidget(MaterialApp(home: Video(controller: video)));
      }
      for (final e in set.entries) {
        await (player.platform! as dynamic).setProperty(e.key, e.value);
      }
      if (first) {
        final voice = Player();
        VideoController(voice);
        await voice.open(
          Media(
            Uri.file('${Directory.current.path}/test/files/voice.ogg')
                .toString(),
          ),
        );
        await Future<void>.delayed(const Duration(seconds: 1));
        await voice.dispose();
        say('voice gone');
      }
      await player.open(
        Media(
          Uri.file('${Directory.current.path}/test/files/video.mp4').toString(),
        ),
        play: false,
      );
      await Future<void>.delayed(Duration(milliseconds: wait));
      await player.play();
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        say('position ${player.state.position}');
      }
      draw.cancel();
      await t.pumpWidget(const SizedBox());
      await player.dispose();
    });
  }
}
