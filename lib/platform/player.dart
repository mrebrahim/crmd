import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
// ignore: implementation_imports
import 'package:video_player_media_kit/src/media_kit_video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Windows has no player of its own.
void useDesktopPlayer() {
  VideoPlayerMediaKit.ensureInitialized(windows: true);
  if (Platform.isWindows) VideoPlayerPlatform.instance = _Player();
}

/// Once something is open the player still reports things it goes on without,
/// such as a graphics card that cannot help with the video. `video_player`
/// takes any report for the end: the picture disappears while it plays.
class _Player extends MediaKitVideoPlayer {
  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => super
      .videoEventsFor(textureId)
      .handleError((Object e) => debugPrint('Player: $e'));
}
