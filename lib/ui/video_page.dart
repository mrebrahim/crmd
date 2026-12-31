import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../chat_media.dart';
import '../words.dart';
import 'common.dart';

/// What the program does, in a minute. On the site, so that a better one needs
/// no update.
final film = Uri.https('apps.n8nar.com', '/films/zabonak.mp4');

Future<void> openFilm(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => VideoPage.at(film),
  ),
);

/// A video on the whole screen: a customer's, or one of ours from the site.
class VideoPage extends StatefulWidget {
  const VideoPage(File this.file, {super.key}) : address = null;
  const VideoPage.at(Uri this.address, {super.key}) : file = null;
  final File? file;
  final Uri? address;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  late final _video = switch (widget.file) {
    final file? => VideoPlayerController.file(file),
    null => VideoPlayerController.networkUrl(widget.address!),
  };
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await preparePlayer(_video);
      if (!mounted) return;
      setState(() {});
      await _video.play();
    } catch (e) {
      debugPrint('Video: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _video.dispose().ignore();
    super.dispose();
  }

  Future<void> _outside() async {
    await _video.pause().catchError((Object _) {});
    final file = widget.file;
    final ok = file == null
        ? await launchUrl(widget.address!, mode: LaunchMode.externalApplication)
        : await ChatMedia.openOutside(file);
    if (!ok && mounted) {
      toast(
        context,
        tr(
          'مفيش برنامج هنا يفتح الفيديو ده',
          "There's no app here that can open this video",
        ),
      );
    }
  }

  void _toggle() {
    final v = _video.value;
    if (v.isPlaying) {
      _video.pause();
    } else {
      if (v.isCompleted) _video.seekTo(Duration.zero);
      _video.play();
    }
  }

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      actions: [
        IconButton(
          tooltip: tr('افتحه في تطبيق تاني', 'Open in another app'),
          icon: const Icon(Icons.open_in_new),
          onPressed: _outside,
        ),
      ],
    ),
    body: SafeArea(
      child: _failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.file == null
                        ? tr(
                            'الفيديو محتاج نت. اتأكد منه وجرب تاني',
                            'The video needs internet. Check it and try again',
                          )
                        : tr(
                            'الفيديو ده مش بيشتغل هنا',
                            "This video doesn't play here",
                          ),
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _outside,
                    child: Text(
                      tr('افتحه في تطبيق تاني', 'Open in another app'),
                    ),
                  ),
                ],
              ),
            )
          : ValueListenableBuilder(
              valueListenable: _video,
              builder: (context, v, _) => !v.isInitialized
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _toggle,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                AspectRatio(
                                  aspectRatio: v.aspectRatio,
                                  child: VideoPlayer(_video),
                                ),
                                if (!v.isPlaying)
                                  const Icon(
                                    Icons.play_circle,
                                    size: 72,
                                    color: Colors.white70,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        // Time runs from left to right in any language.
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: v.isPlaying
                                    ? tr('وقف', 'Pause')
                                    : tr('شغّل', 'Play'),
                                color: Colors.white,
                                icon: Icon(
                                  v.isPlaying ? Icons.pause : Icons.play_arrow,
                                ),
                                onPressed: _toggle,
                              ),
                              Expanded(
                                child: VideoProgressIndicator(
                                  _video,
                                  allowScrubbing: true,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Text(
                                  '${_clock(v.position)} / ${_clock(v.duration)}',
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
    ),
  );
}
