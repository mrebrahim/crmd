import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../chat_media.dart';
import 'common.dart';

/// A customer's video, on the whole screen.
class VideoPage extends StatefulWidget {
  const VideoPage(this.file, {super.key});
  final File file;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  late final _video = VideoPlayerController.file(widget.file);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await _video.initialize().timeout(const Duration(seconds: 20));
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
    final ok = await ChatMedia.openOutside(widget.file);
    if (!ok && mounted) {
      toast(context, 'مفيش برنامج هنا يفتح الفيديو ده');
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
          tooltip: 'افتحه في تطبيق تاني',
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
                  const Text(
                    'الفيديو ده مش بيشتغل هنا',
                    style: TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _outside,
                    child: const Text('افتحه في تطبيق تاني'),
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
                                tooltip: v.isPlaying ? 'وقف' : 'شغّل',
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
