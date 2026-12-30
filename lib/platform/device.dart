import 'dart:io';

import 'package:flutter/foundation.dart';

bool get onAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// A computer: a window of any size, a mouse and a keyboard, and no calls.
bool get onDesktop => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.macOS ||
  TargetPlatform.linux => true,
  _ => false,
};

/// What this device is called when the user is told about it.
String get deviceName => onDesktop ? 'الكمبيوتر' : 'الموبايل';

/// Files that only show something. Whatever else a customer sends may be a
/// program, and a double click in the chat must never run one.
const _readable = {
  'pdf', 'txt', 'csv', 'rtf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', //
  'odt', 'ods', 'odp', 'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'bmp', //
  'mp4', 'mov', '3gp', 'mkv', 'webm', 'mp3', 'm4a', 'aac', 'ogg', 'opus', //
  'wav', 'zip', 'rar', '7z',
};

bool safeToOpen(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  // Windows drops dots and spaces at the end, so "a.exe. " is a program.
  if (name.endsWith('.') || name.endsWith(' ')) return false;
  final dot = name.lastIndexOf('.');
  return dot > 0 && _readable.contains(name.substring(dot + 1).toLowerCase());
}

/// Tells Windows that the file came from outside, so that Office opens it
/// without running what is in it.
Future<void> markForeign(File file) async {
  if (defaultTargetPlatform != TargetPlatform.windows) return;
  try {
    await File('${file.path}:Zone.Identifier')
        .writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n');
  } catch (e) {
    debugPrint('Mark: $e');
  }
}
