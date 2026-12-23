import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sales_crm/chats.dart';
import 'package:sales_crm/leads.dart';

List<Lead> leads(List<int> bytes) {
  final sheet = readTable(Uint8List.fromList(bytes));
  return Columns.guess(sheet).read(sheet);
}

void main() {
  test('Excel: finds the sheet, the titles and the right columns', () {
    final all = leads(File('test/files/customers.xlsx').readAsBytesSync());
    expect(all.map((l) => l.name), [
      'أحمد علي',
      'منى',
      'سارة',
      'خالد',
      'من غير رقم',
    ]);
    expect(all.map((l) => l.phone), [
      '201012345678',
      '201112345678',
      '20101234567',
      '966501234567',
      null,
    ]);
    expect(all[0].extra, {'company': 'النور', 'about': 'عايز شقة'});
    expect(all[1].others, ['201298765432']);
    expect(all.map((l) => l.odd), [false, false, true, false, false]);
  });

  test('CSV from Arabic Windows, with semicolons and quotes', () {
    // "الاسم;رقم" and "منى" in Windows-1256.
    final all = leads([
      ...[0xC7, 0xE1, 0xC7, 0xD3, 0xE3, 0x3B, 0xD1, 0xDE, 0xE3, 13, 10],
      ...[0x22, 0xE3, 0xE4, 0xEC, 0x3B, 0x22, 0x3B],
      ...ascii.encode('01012345678\r\n'),
    ]);
    expect(all.single.name, 'منى;');
    expect(all.single.phone, '201012345678');
  });

  test('CSV from Facebook lead ads and from Google contacts', () {
    const facebook =
        'id\tcampaign_name\tfull_name\tphone_number\n'
        'l:1\tعقارات\tمنى\tp:+201012345678\n';
    expect(
      leads([
        0xFF,
        0xFE,
        for (final c in facebook.codeUnits) ...[c & 255, c >> 8],
      ]).map((l) => (l.name, l.phone)),
      [('منى', '201012345678')],
    );
    expect(
      leads(
        utf8.encode(
          '\uFEFFFirst Name,Last Name,Phone 1 - Value\nMona,Ali,+20 10 12345678\n',
        ),
      ).map((l) => (l.name, l.phone)),
      [('Mona Ali', '201012345678')],
    );
  });

  test('a file without titles, dates or prices taken for numbers', () {
    final all = leads(
      utf8.encode(
        '01-02-2026,1500,٠١٠١٢٣٤٥٦٧٨,أحمد\n02-02-2026,900,0111 234 5678,منى\n',
      ),
    );
    expect(all.map((l) => (l.name, l.phone)), [
      ('أحمد', '201012345678'),
      ('منى', '201112345678'),
    ]);
  });

  test('digits Excel threw away are not made up', () {
    Matcher says(String text) => throwsA(
      isA<ChatFailure>().having((e) => e.message, 'message', contains(text)),
    );
    expect(
      () => leads(utf8.encode('name,phone\nMona,2.01E+11\n')),
      says('قصّ'),
    );
    expect(phonesIn('2.01012E+11'), isEmpty);
    expect(() => leads(utf8.encode('a,b\n1,2\n')), says('ملقتش'));
    expect(() => leads([0xD0, 0xCF, 0x11, 0xE0]), says('xls'));
    expect(() => leads([0x50, 0x4B, 3, 4, 9]), says('مقدرتش'));
  });
}
