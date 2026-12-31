import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'chats.dart';
import 'platform/device.dart';
import 'words.dart';

/// The logo and the files of ready-made messages. They stay on the phone; the
/// server only knows their paths.
class DeviceFiles {
  static const _mark = 'device/';

  static bool has(String path) => path.startsWith(_mark);

  Future<File> _file(String path) async => File(
    '${(await getApplicationSupportDirectory()).path}/files/'
    '${path.substring(_mark.length)}',
  );

  /// A new path each time, so whatever kept the old one never mixes them up.
  Future<String> save(String name, Uint8List bytes) async {
    final extension = RegExp(r'\.[A-Za-z0-9]{1,8}$').stringMatch(name) ?? '';
    final path = '$_mark${DateTime.now().microsecondsSinceEpoch}$extension';
    final file = await _file(path);
    await file.parent.create(recursive: true);
    // In one step, so a closed app never leaves half a file.
    final part = File('${file.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(file.path);
    return path;
  }

  /// Null when it is on another phone, or went with the app's data.
  Future<Uint8List?> read(String path) async {
    final file = await _file(path);
    return await file.exists() ? await file.readAsBytes() : null;
  }

  Future<void> remove(String path) async {
    final file = await _file(path);
    if (await file.exists()) await file.delete();
  }
}

class FileElsewhere extends ChatFailure {
  FileElsewhere(String name)
    : this._(
        '"$name" مش على ${onDesktop ? 'الكمبيوتر' : 'الموبايل'} ده. '
        'ارفعه تاني من الرسايل الجاهزة',
      );
  FileElsewhere._(this.saved) : super(shown(saved));

  /// As it is written on a follow-up that could not go out.
  final String saved;
}
