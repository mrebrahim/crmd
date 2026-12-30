import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'chats.dart';
import 'platform/device.dart';
import 'wa_hub.dart';

/// Videos and documents from the chats, kept for a while in the phone's cache
/// so that a second look needs no second download.
class ChatMedia {
  ChatMedia({Future<Directory> Function()? folder})
    : _folder = folder ?? inCache;

  static const _native = MethodChannel('sales_crm/native');
  static const _room = 300 * 1024 * 1024;

  static Future<Directory> inCache() async =>
      Directory('${(await getApplicationCacheDirectory()).path}/media');

  final Future<Directory> Function() _folder;

  Future<File> get(
    WaSession session,
    Message m, {
    void Function(double done)? onProgress,
  }) async {
    final folder = await _folder();
    // One folder each, so the file can keep the name the customer gave it.
    final own = Directory(
      '${folder.path}/${base64Url.encode(utf8.encode(m.id)).replaceAll('=', '')}',
    );
    if (await own.exists()) {
      final there = await own
          .list()
          .where((f) => f is File && !f.path.endsWith('.part'))
          .cast<File>()
          .toList();
      if (there.isNotEmpty) return there.first;
    }
    await own.create(recursive: true);
    final part = File('${own.path}/.part');
    final sink = await part.open(mode: FileMode.write);
    final String? mime;
    try {
      mime = await session.download(m, sink.writeFrom, onProgress: onProgress);
    } finally {
      await sink.close();
    }
    final file = await part.rename('${own.path}/${_name(m, mime)}');
    await _makeRoom(folder, own);
    return file;
  }

  static String _name(Message m, String? mime) {
    final given = (m.fileName ?? '')
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim();
    if (given.isNotEmpty && !given.startsWith('.')) {
      // File systems count bytes, and an Arabic letter is two of them.
      return given.length <= 80 ? given : given.substring(given.length - 80);
    }
    final kind = (mime ?? m.mime)?.split(';').first;
    final extension = kind == null ? null : extensionFromMime(kind);
    return '${m.kind.name}.${extension ?? (m.kind == MessageKind.video ? 'mp4' : 'bin')}';
  }

  /// The oldest go when it gets too much.
  Future<void> _makeRoom(Directory folder, Directory keep) async {
    final all = [
      await for (final f in folder.list(recursive: true))
        if (f is File) (file: f, stat: await f.stat()),
    ]..sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
    var size = all.fold(0, (sum, f) => sum + f.stat.size);
    for (final f in all) {
      if (size <= _room) return;
      if (f.file.parent.path == keep.path) continue;
      size -= f.stat.size;
      await f.file.parent.delete(recursive: true);
    }
  }

  /// In whatever app the device has for it. Whether there is one.
  static Future<bool> openOutside(File file, {String? mime}) async {
    if (onDesktop) {
      // Something that could be a program is shown in its folder instead.
      if (!safeToOpen(file.path)) return launchUrl(Uri.file(file.parent.path));
      await markForeign(file);
      return launchUrl(Uri.file(file.path));
    }
    return await _native.invokeMethod<bool>('openFile', {
          'path': file.path,
          'mime': mime ?? lookupMimeType(file.path),
        }) ??
        false;
  }
}

/// Gets [player] ready. On a computer it waits for the screen to be drawn once
/// and does not ask for that, so on a still screen it would wait for ever.
Future<void> preparePlayer(VideoPlayerController player) async {
  final draw = onDesktop
      ? Timer.periodic(
          const Duration(milliseconds: 50),
          (_) => WidgetsBinding.instance.scheduleFrame(),
        )
      : null;
  try {
    // It says nothing when it cannot.
    await player.initialize().timeout(const Duration(seconds: 20));
  } finally {
    draw?.cancel();
  }
}
