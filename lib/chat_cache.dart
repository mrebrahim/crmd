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

  /// The chats there is something of.
  Future<List<String>> ids() async {
    try {
      final folder = await _folder;
      if (!await folder.exists()) return [];
      return [
        await for (final f in folder.list())
          if (f is File && !f.path.split('/').last.contains('.'))
            // An empty list is two characters.
            if (await f.length() > 2)
              utf8.decode(base64Url.decode(f.path.split('/').last)),
      ];
    } catch (e) {
      debugPrint('Cache: $e');
      return [];
    }
  }

  Future<File> get _mark async => File('${(await _folder).path}/.prepared');

  /// Whether all chats were got once, after linking.
  Future<bool> prepared() async => (await _mark).exists();

  Future<void> markPrepared([bool done = true]) async {
    try {
      final mark = await _mark;
      if (done) {
        await mark.create(recursive: true);
      } else if (await mark.exists()) {
        await mark.delete();
      }
    } catch (e) {
      debugPrint('Cache: $e');
    }
  }

  /// What the user brought of a chat from WhatsApp's own "Export chat". Unlike
  /// the rest it cannot be got again, so it is not in the folder the phone
  /// empties when it is full, yet in one that backups leave out as well.
  Future<Directory> get _oldFolder async => Directory(
    '${(await getApplicationSupportDirectory()).parent.path}'
    '/no_backup/chats/$accountId',
  );

  Future<File> _oldFile(String chatId) async => File(
    '${(await _oldFolder).path}/${base64Url.encode(utf8.encode(chatId))}',
  );

  Future<List<Map<String, dynamic>>> readOld(String chatId) async {
    try {
      final file = await _oldFile(chatId);
      if (!await file.exists()) return const [];
      return (jsonDecode(await file.readAsString()) as List)
          .cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('Cache: $e');
      return const [];
    }
  }

  /// Fails if it cannot be kept: the user has to know.
  Future<void> writeOld(
    String chatId,
    List<Map<String, dynamic>> messages,
  ) async {
    final file = await _oldFile(chatId);
    await file.parent.create(recursive: true);
    final part = File('${file.path}.part');
    await part.writeAsString(jsonEncode(messages));
    await part.rename(file.path);
  }

  Future<void> clearOld() async {
    try {
      final folder = await _oldFolder;
      if (await folder.exists()) await folder.delete(recursive: true);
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
