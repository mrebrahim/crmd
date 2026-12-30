import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'platform/device.dart';
import 'text_utils.dart';

/// A file that WhatsApp's "Export chat" made, as it was shared with the app.
typedef SharedChat = ({String name, String text});

/// What was shared and not dealt with yet.
class SharedChats extends ValueNotifier<List<SharedChat>> {
  SharedChats() : super(const []);

  static const _native = MethodChannel('sales_crm/native');

  Future<void> look() async {
    if (!onAndroid) return;
    try {
      final all = await _native.invokeListMethod<Object?>('takeShared');
      if (all == null || all.isEmpty) return;
      value = [
        ...value,
        for (final m in all.cast<Map<Object?, Object?>>())
          (name: m['name'] as String, text: m['text'] as String),
      ];
    } catch (e) {
      debugPrint('Shared: $e');
    }
  }

  List<SharedChat> take() {
    final all = value;
    // Nobody has to hear that they were taken.
    if (all.isNotEmpty) value = const [];
    return all;
  }
}

/// The same from a file on a computer: the text itself, or the zip it came in.
SharedChat? sharedFile(String name, Uint8List bytes) {
  var text = bytes;
  var called = name;
  if (name.toLowerCase().endsWith('.zip')) {
    final inside = ZipDecoder()
        .decodeBytes(bytes)
        .files
        .where((f) => f.isFile && f.name.toLowerCase().endsWith('.txt'))
        .firstOrNull;
    // A chat of many years is a few MB.
    if (inside == null || inside.size > 50 * 1024 * 1024) return null;
    text = inside.readBytes() ?? Uint8List(0);
    called = '${name.substring(0, name.length - 4)}.txt';
  }
  return (name: called, text: utf8.decode(text, allowMalformed: true));
}

typedef ExportLine = ({String sender, DateTime time, String text});

/// A chat read from such a file.
class ChatExport {
  ChatExport._(this.title, this.lines, this.senders);

  /// Who the chat is with, as far as the file's name tells.
  final String? title;
  final List<ExportLine> lines;

  /// Those who wrote in it, whoever wrote most first.
  final List<String> senders;

  bool get isGroup => senders.length > 2;

  /// The one who is most likely the customer.
  String? get customer => senders.contains(title)
      ? title
      : senders.length == 1 && title != null
      ? null
      : senders.firstOrNull;

  // Marks for the direction of the text, which differ from phone to phone.
  static final _marks = RegExp(
    '[\u200e\u200f\u061c\u202a-\u202e\u2066-\u2069\ufeff]',
  );
  static final _spaces = RegExp('[\u00a0\u202f\u2009]');
  static final _head = RegExp(
    r'^\[?(\d{1,4})\s?[/.\-]\s?(\d{1,2})\s?[/.\-]\s?(\d{1,4})[,،]?\s+'
    r'(\d{1,2}):(\d{2})(?::(\d{2}))?'
    r'\s?(ص|م|صباحًا|مساءً|[ap]\.?\s?m\.?)?'
    r'(?:\]\s?|\s[-–]\s)(.*)$',
    caseSensitive: false,
  );
  static final _name = RegExp(
    r'(?:واتساب|whatsapp).*?\s(?:مع|with|-)\s+(.+)$',
    caseSensitive: false,
  );
  static final _file = RegExp(
    r'(IMG|VID|PTT|AUD|STK|DOC|PHOTO|VIDEO|AUDIO|STICKER)-[\w\-]+\.\w{2,5}'
    r'(?:\s?\([^)]*\))?',
  );
  static final _omitted = RegExp(
    r'^<[^<>]*(?:omitted|الوسائط)[^<>]*>$',
    caseSensitive: false,
  );

  static String? titleOf(String fileName) {
    final name = fileName
        .replaceAll(_marks, '')
        .replaceAll(_spaces, ' ')
        .replaceFirst(RegExp(r'\.(txt|zip)$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'\s?\(\d+\)$'), '')
        .trim();
    return _name.firstMatch(name)?[1]?.trim();
  }

  /// Null when there is no chat in it.
  static ChatExport? read(SharedChat file) {
    final title = titleOf(file.name);
    final found = <({List<int> date, int hour, int minute, String rest})>[];
    final more = <int, StringBuffer>{};
    for (final raw in file.text.split('\n')) {
      final line = raw
          .replaceAll(_marks, '')
          .replaceAll(_spaces, ' ')
          .replaceFirst(RegExp(r'\r$'), '');
      final m = _head.firstMatch(latinDigits(line));
      if (m == null) {
        if (found.isNotEmpty) {
          (more[found.length - 1] ??= StringBuffer()).write('\n$line');
        }
        continue;
      }
      final half = m[7]?.toLowerCase();
      var hour = int.parse(m[4]!);
      if (half != null) {
        hour = hour % 12;
        if (half.startsWith('p') || half.startsWith('م')) hour += 12;
      }
      found.add((
        date: [int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)],
        hour: hour,
        minute: int.parse(m[5]!),
        // As written: only its date was made readable.
        rest: line.substring(line.length - m[8]!.length),
      ));
    }
    if (found.isEmpty) return null;
    final order = _order([for (final f in found) f.date]);
    final lines = <ExportLine>[];
    for (final (i, f) in found.indexed) {
      final known = title != null && f.rest.startsWith('$title:');
      final at = known ? title.length : f.rest.indexOf(': ');
      // What WhatsApp itself says has nobody before it.
      if (at <= 0) continue;
      final said = '${f.rest.substring(at + 1)}${more[i] ?? ''}'.trim();
      if (said.isEmpty) continue;
      final [y, mo, d] = order(f.date);
      lines.add((
        sender: f.rest.substring(0, at).trim(),
        time: DateTime(y, mo, d, f.hour, f.minute),
        text: _readable(said),
      ));
    }
    if (lines.isEmpty) return null;
    final counts = <String, int>{};
    for (final l in lines) {
      counts[l.sender] = (counts[l.sender] ?? 0) + 1;
    }
    // A notice of WhatsApp with a colon in it is nobody.
    final senders = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final real = [
      for (final (i, s) in senders.indexed)
        if (i < 2 || counts[s]! > 2) s,
    ];
    return ChatExport._(title, [
      for (final l in lines)
        if (real.contains(l.sender)) l,
    ], real);
  }

  static String _readable(String text) {
    if (_omitted.hasMatch(text)) return '📎 صورة أو فويس أو ملف';
    return text.replaceFirstMapped(
      _file,
      (m) => switch (m[1]) {
        'IMG' || 'PHOTO' => '📷 صورة',
        'VID' || 'VIDEO' => '🎬 فيديو',
        'PTT' => '🎤 فويس',
        'AUD' || 'AUDIO' => '🎵 صوت',
        'DOC' => '📄 ملف',
        _ => 'ستيكر',
      },
    );
  }

  /// Phones write dates in different orders; all in one file are alike.
  static List<int> Function(List<int>) _order(List<List<int>> dates) {
    int year(int y) => y < 100 ? 2000 + y : y;
    List<int> dayFirst(List<int> d) => [year(d[2]), d[1], d[0]];
    List<int> monthFirst(List<int> d) => [year(d[2]), d[0], d[1]];
    if (dates.any((d) => d[0] > 31)) return (d) => d;
    if (dates.any((d) => d[0] > 12)) return dayFirst;
    if (dates.any((d) => d[1] > 12)) return monthFirst;
    int back(List<int> Function(List<int>) read) {
      var n = 0;
      var last = 0;
      for (final date in dates) {
        final [y, m, d] = read(date);
        final at = y * 10000 + m * 100 + d;
        if (at < last) n++;
        last = at;
      }
      return n;
    }

    return back(monthFirst) < back(dayFirst) ? monthFirst : dayFirst;
  }

  /// As the chat keeps messages, the newest ten thousand of them.
  List<Map<String, dynamic>> messages(String? customer) => [
    for (final (i, l)
        in lines.skip(lines.length > 10000 ? lines.length - 10000 : 0).indexed)
      {
        'id': 'old:$i',
        'fromMe': l.sender != customer,
        'kind': 'chat',
        'text': l.text,
        't': l.time.millisecondsSinceEpoch ~/ 1000,
        'ack': 3,
      },
  ];
}
