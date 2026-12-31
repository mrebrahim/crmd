import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'chats.dart';
import 'text_utils.dart';
import 'words.dart';

typedef Sheet = List<List<String>>;

/// Somebody found in a picture or a file, before the user agrees to keep them.
class Lead {
  Lead({required this.name, required String phone, this.extra = const {}})
    : written = phone.trim() {
    final all = phonesIn(phone);
    this.phone = all.firstOrNull;
    others = all.skip(1).toList();
  }

  String name;

  /// The number as it was found, and what was made of it.
  final String written;
  String? phone;
  late final List<String> others;

  /// Other columns of a customer, by name.
  final Map<String, String> extra;

  /// The AI was not certain of every digit.
  bool unclear = false;
  bool picked = true;

  /// A digit is probably missing or too many.
  bool get odd =>
      phone != null &&
      phone!.startsWith('20') &&
      !RegExp(r'^20(1[0125]\d{8}|[2-9]\d{7,8})$').hasMatch(phone!);
}

/// Every phone number in one cell; people often put two in it.
List<String> phonesIn(String cell) {
  final text = latinDigits(cell);
  if (_cut.hasMatch(text)) return const [];
  final found = <String>{};
  for (final part in text.split(RegExp(r'[/\\,،;؛|\n]|\s-\s'))) {
    if (normalizePhone(part) case final phone?) {
      found.add(phone);
    } else {
      // Two numbers with only a space between them.
      final digits = part.replaceAll(RegExp(r'\D'), '');
      for (final m in RegExp(r'(?:0020|20|0)1[0125]\d{8}').allMatches(digits)) {
        found.add(normalizePhone(m[0]!)!);
      }
    }
  }
  return found.toList();
}

/// "2.01E+11": Excel threw the digits away when it saved the file.
final _cut = RegExp(r'^\s*\d(\.\d+)?E\+?\d+\s*$', caseSensitive: false);

/// Numbers as Excel stores them, without the exponent or the ".0".
String _plain(String cell) {
  final s = cell.trim();
  if (RegExp(r'^\d+\.0+$').hasMatch(s)) return s.split('.').first;
  if (!_cut.hasMatch(s)) return s;
  final parts = s.toUpperCase().split('E');
  final decimals = parts[0].length - (parts[0].contains('.') ? 2 : 1);
  return decimals < int.parse(parts[1].replaceFirst('+', '')) - 3
      ? s
      : double.parse(s).toStringAsFixed(0);
}

/// Reads an Excel or CSV file. The sheet with the most numbers wins.
Sheet readTable(Uint8List bytes) {
  bool starts(List<int> with_) =>
      bytes.length >= with_.length &&
      with_.indexed.every((x) => bytes[x.$1] == x.$2);
  if (starts([0xD0, 0xCF, 0x11, 0xE0])) {
    throw ChatFailure(
      tr(
        'ده ملف Excel قديم (xls). افتحه واحفظه xlsx أو CSV وجرب تاني',
        'This is an old Excel file (xls). Open it, save it as xlsx or '
            'CSV, and try again',
      ),
    );
  }
  final List<Sheet> sheets;
  try {
    sheets = starts([0x50, 0x4B]) ? _xlsx(bytes) : [_csv(_decode(bytes))];
  } catch (_) {
    throw ChatFailure(
      tr(
        'مقدرتش أقرا الملف. ابعته Excel أو CSV',
        "Couldn't read the file. Use Excel or CSV",
      ),
    );
  }
  int count(Sheet t) => t.expand((r) => r).where(_looksLikePhone).length;
  final best = sheets.fold<Sheet>([], (a, b) => count(b) > count(a) ? b : a);
  if (best.isNotEmpty) return best;
  final cut = sheets.any((t) => t.expand((r) => r).any(_cut.hasMatch));
  throw ChatFailure(
    cut
        ? tr(
            'Excel قصّ الأرقام في الملف ده (شكلها 2.01E+11). ارفع ملف الـ xlsx الأصلي',
            'Excel cut the numbers short in this file (they look like '
                '2.01E+11). Upload the original xlsx file',
          )
        : tr(
            'ملقتش أرقام تليفونات في الملف',
            'No phone numbers found in the file',
          ),
  );
}

List<Sheet> _xlsx(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  XmlDocument? open(String name) => switch (zip.findFile(name)) {
    final file? => XmlDocument.parse(utf8.decode(file.readBytes()!)),
    _ => null,
  };
  Iterable<XmlElement> all(XmlNode? node, String name) =>
      node?.findAllElements(name, namespaceUri: '*') ?? const [];
  // "rPh" is how a word is pronounced, not part of it.
  String words(XmlElement e) => all(e, 't')
      .where((t) => t.parentElement?.name.local != 'rPh')
      .map((t) => t.innerText)
      .join();

  final shared = [
    for (final si in all(open('xl/sharedStrings.xml'), 'si')) words(si),
  ];
  final sheets = [
    for (final f in zip.files)
      if (RegExp(r'^xl/worksheets/[^/]+\.xml$').hasMatch(f.name)) f.name,
  ];
  if (sheets.isEmpty) throw const FormatException('not a workbook');
  return [
    for (final name in sheets)
      [
        for (final row in all(open(name), 'row'))
          () {
            final cells = <String>[];
            for (final c in all(row, 'c')) {
              // Empty cells are left out, so the address says the column.
              final at = _column(c.getAttribute('r')) ?? cells.length;
              while (cells.length < at) {
                cells.add('');
              }
              final value = all(c, 'v').firstOrNull?.innerText ?? '';
              cells.add(switch (c.getAttribute('t')) {
                's' => shared[int.parse(value)].trim(),
                'inlineStr' => words(c).trim(),
                'str' => value.trim(),
                _ => _plain(value),
              });
            }
            return cells;
          }(),
      ].where((r) => r.any((c) => c.isNotEmpty)).toList(),
  ];
}

int? _column(String? address) {
  final letters = RegExp('^[A-Z]{1,3}').stringMatch(address ?? '');
  return letters == null
      ? null
      : letters.codeUnits.fold(0, (n, c) => n * 26 + c - 64) - 1;
}

String _decode(Uint8List b) {
  if (b.length > 1 && b[0] == 0xFF && b[1] == 0xFE) {
    return String.fromCharCodes([
      for (var i = 2; i + 1 < b.length; i += 2) b[i] | b[i + 1] << 8,
    ]);
  }
  try {
    return utf8.decode(b).replaceFirst('\uFEFF', '');
  } on FormatException {
    // What Arabic Windows writes when Excel saves plain "CSV".
    return String.fromCharCodes([
      for (final c in b) c < 128 ? c : _windows1256.codeUnitAt(c - 128),
    ]);
  }
}

const _windows1256 =
    '€پ‚ƒ„…†‡ˆ‰ٹ‹Œچژڈگ‘’“”•–—ک™ڑ›œ\u200c\u200dں\u00a0،¢£¤¥¦§¨©ھ«¬\u00ad®¯'
    '°±²³´µ¶·¸¹؛»¼½¾؟ہءآأؤإئابةتثجحخدذرزسشصض×طظعغـفقكàلâمنهوçèéêëىيîï'
    '\u064b\u064c\u064d\u064eô\u064f\u0650÷\u0651ù\u0652ûü\u200e\u200fے';

Sheet _csv(String text) {
  final firstLine = text.split(RegExp(r'[\r\n]')).first;
  int count(String s) => s.allMatches(firstLine).length;
  final separator = [
    '\t',
    ';',
    ',',
  ].reduce((a, b) => count(b) > count(a) ? b : a);

  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(_plain('$cell'));
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write(c);
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == separator) {
      endCell();
    } else if (c == '\n' || c == '\r') {
      endRow();
    } else {
      cell.write(c);
    }
  }
  endRow();
  return rows;
}

/// Prices, dates and ID numbers have digits too.
bool _looksLikePhone(String cell) {
  final found = phonesIn(cell);
  if (found.isEmpty) return false;
  if (RegExp(r'^201[0125]\d{8}$').hasMatch(found.first)) return true;
  if (RegExp('[A-Za-z\u0621-\u064a]{3}').hasMatch(cell)) return false;
  final s = latinDigits(cell);
  if (RegExp(r'^\s*\d{1,4}([-/.])\d{1,2}\1\d{1,4}\b').hasMatch(s)) return false;
  return RegExp(r'^\D*(\+|0)').hasMatch(s)
      ? found.first.length >= 9
      : RegExp(r'^\d{10,13}$').hasMatch(s.replaceAll(RegExp(r'[\s()-]'), ''));
}

/// Which column of a table holds what.
class Columns {
  Columns._(this.titles, this.header, this.phone, this.name, this.extra);

  factory Columns.guess(Sheet table) {
    final width = table.fold(0, (n, r) => r.length > n ? r.length : n);
    String cell(List<String> r, int c) => c < r.length ? r[c] : '';
    int most(int Function(int column) score, [int? not]) {
      var best = -1, top = 0;
      for (var c = 0; c < width; c++) {
        if (c == not) continue;
        final n = score(c);
        if (n > top) (best, top) = (c, n);
      }
      return best;
    }

    final phone = most(
      (c) => table.where((r) => _looksLikePhone(cell(r, c))).length,
    );
    // Titles sit right above the first row that has a number.
    final first = table.indexWhere((r) => _looksLikePhone(cell(r, phone)));
    final head = first > 0 ? table[first - 1] : const <String>[];
    int? titled(String words, [String not = r'$^']) {
      for (var c = 0; c < head.length; c++) {
        final t = head[c].toLowerCase();
        if (c != phone &&
            RegExp(words).hasMatch(t) &&
            !RegExp(not).hasMatch(t)) {
          return c;
        }
      }
      return null;
    }

    final extra = {
      'company': ?titled('شرك|company|organi[sz]ation'),
      'job': ?titled('وظيف|مهن|شغل|job|occupation'),
      'email': ?titled('mail|ايميل|إيميل|بريد'),
      'city': ?titled('مدين|محافظ|city'),
      'address': ?titled('عنوان|address', 'mail'),
      'about': ?titled('ملاحظ|كومنت|تعليق|note|comment'),
    };
    final name =
        titled(
          'اسم|إسم|عميل|name|customer|client',
          'شرك|company|user|file|last|middle|رقم|كود|'
              'campaign|form|ad_|adset|ad name|page|code|id',
        ) ??
        most(
          (c) => extra.containsValue(c)
              ? 0
              : {
                  for (final r in table.skip(first))
                    if (RegExp('[A-Za-z\u0621-\u064a]{2}').hasMatch(cell(r, c)))
                      cell(r, c),
                }.length,
          phone,
        );
    return Columns._(
      [
        for (var c = 0; c < width; c++)
          cell(head, c).isNotEmpty
              ? cell(head, c)
              : tr(
                  'عمود ${c + 1}: ${cell(table[first], c)}',
                  'Column ${c + 1}: ${cell(table[first], c)}',
                ),
      ],
      first,
      phone,
      name < 0 ? null : name,
      extra,
    );
  }

  final List<String> titles;

  /// How many rows come before the first customer.
  final int header;
  int phone;
  int? name;
  final Map<String, int> extra;

  List<Lead> read(Sheet table) {
    String cell(List<String> r, int? c) =>
        c == null || c >= r.length ? '' : r[c].trim();
    // Google splits a name over columns.
    final last = titles.indexWhere(
      (t) => RegExp('^last.?name').hasMatch(t.toLowerCase()),
    );
    final split =
        last >= 0 &&
        name != null &&
        titles[name!].toLowerCase().startsWith('first');
    return [
      for (final r in table.skip(header))
        if (cell(r, phone).isNotEmpty || cell(r, name).isNotEmpty)
          Lead(
            name: [cell(r, name), if (split) cell(r, last)].join(' ').trim(),
            phone: cell(r, phone),
            extra: {
              for (final MapEntry(:key, :value) in extra.entries)
                if (value != phone &&
                    value != name &&
                    cell(r, value).isNotEmpty)
                  key: cell(r, value),
            },
          ),
    ];
  }
}
