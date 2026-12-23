import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'chat_media.dart';

/// The last messages of each opened chat, so it opens before WhatsApp answers.
/// They stay on the phone, in the folder that backups leave out.
class ChatCache {
  ChatCache(this.accountId);
  final String accountId;

  Future<Directory> get _folder async => Directory(
    '${(await getApplicationCacheDirectory()).path}/chats/$accountId',
  );

  Future<File> _file(String chatId) async =>
      File('${(await _folder).path}/${base64Url.encode(utf8.encode(chatId))}');

  Future<List<Map<String, dynamic>>?> read(String chatId) async {
    try {
      final file = await _file(chatId);
      if (!await file.exists()) return null;
      return (jsonDecode(await file.readAsString()) as List)
          .cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('Cache: $e');
      return null;
    }
  }

  Future<void> write(String chatId, List<Map<String, dynamic>> messages) async {
    try {
      final file = await _file(chatId);
      await file.parent.create(recursive: true);
      // In one step, so a closed app never leaves half a file.
      final part = File('${file.path}.part');
      await part.writeAsString(jsonEncode(messages));
      await part.rename(file.path);
    } catch (e) {
      debugPrint('Cache: $e');
    }
  }

  Future<void> clear() async {
    try {
      final folder = await _folder;
      if (await folder.exists()) await folder.delete(recursive: true);
      // What was downloaded from the chats goes with them.
      final media = await ChatMedia.inCache();
      if (await media.exists()) await media.delete(recursive: true);
    } catch (e) {
      debugPrint('Cache: $e');
    }
  }
}
