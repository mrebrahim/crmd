import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'platform/folders.dart';

/// What was explained on this computer already, so that nobody is asked to link
/// WhatsApp before knowing what for, and nobody is told twice.
class Guide {
  Guide({this.welcomed = false, this.trusted = false, this.keep = true});

  /// Whether to remember it for the next time.
  final bool keep;

  /// Whether the program introduced itself.
  bool welcomed;

  /// Whether it said what happens to the chats.
  bool trusted;

  Future<File> get _file async =>
      File('${(await privateFolder()).path}/guide.json');

  Future<void> load() async {
    try {
      final file = await _file;
      if (!await file.exists()) return;
      final m = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      welcomed = m['welcomed'] == true;
      trusted = m['trusted'] == true;
    } catch (e) {
      debugPrint('Guide: $e');
    }
  }

  void welcome() {
    welcomed = true;
    _save();
  }

  void trust() {
    trusted = true;
    _save();
  }

  Future<void> _save() async {
    if (!keep) return;
    try {
      final file = await _file;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({'welcomed': welcomed, 'trusted': trusted}),
      );
    } catch (e) {
      debugPrint('Guide: $e');
    }
  }
}
