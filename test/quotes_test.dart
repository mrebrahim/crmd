import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sales_crm/quote_pdf.dart';
import 'package:sales_crm/quotes.dart';

Quote quote({int lines = 3, double discount = 10, bool percent = true}) =>
    Quote.fromMap({
      'id': 'q',
      'number': 12,
      'contact_id': null,
      'customer': 'شركة النور / Al Nour',
      'items': [
        for (var i = 0; i < lines; i++)
          {
            'name': [
              'تصوير فيديو 4K لمدة يومين كاملين شامل المعدات وفريق العمل '
                  'والانتقالات داخل القاهرة الكبرى',
              'Logo design (3 revisions)',
              'باقة إعلانات 30 يوم - Meta Ads',
            ][i % 3],
            'quantity': i == 1 ? 2.5 : 1,
            'price': i == 1 ? 99.99 : 5000,
          },
      ],
      'discount': discount,
      'discount_percent': percent,
      'tax_rate': 14,
      'notes': 'الدفع 50% مقدم والباقي عند التسليم.\nالعرض لا يشمل السفر.',
      'valid_until': '2027-01-07',
      'created_at': '2026-12-23T10:00:00Z',
    });

final company = Company.fromMap({
  'id': 'c',
  'name': 'النور للإنتاج الإعلامي',
  'address': '12 شارع التحرير، الدقي، الجيزة',
  'phone': '+20 100 123 4567',
  'email': 'info@example.com',
  'tax_number': '123-456-789',
  'currency': 'جنيه',
  'terms': null,
  'logo': null,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeDateFormatting);

  test('the discount comes off first, then the tax goes on', () {
    final s = quote().sums;
    expect(s.subtotal, 10249.98); // 5000 + 249.98 + 5000
    expect(s.off, 1025);
    expect(s.tax, 1291.5);
    expect(s.total, 10516.48);
    expect(quote(discount: 249.98, percent: false).sums.off, 249.98);
    expect(amount(10516.48), '10,516.48');
    expect(amount(1500), '1,500');
    expect(plain(2.5), '2.5');
    expect(quote().fileName, 'عرض سعر 12 - شركة النور   Al Nour.pdf');
  });

  test('a quotation of one page and of many comes out as a PDF', () async {
    final logo = (await rootBundle.load('assets/brand/mark.png')).buffer
        .asUint8List();
    for (final (name, lines) in [('short', 3), ('long', 60)]) {
      final bytes = await quotePdf(quote(lines: lines), company, logo);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      if (Platform.environment['QUOTES'] case final folder?) {
        File('$folder/$name.pdf').writeAsBytesSync(bytes);
      }
    }
  });
}
