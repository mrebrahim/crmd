import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart';

import 'quotes.dart';

const _ink = PdfColor.fromInt(0xFF16302B);
const _soft = PdfColor.fromInt(0xFFF1F5F4);
const _grey = PdfColor.fromInt(0xFF5B6B67);

bool _arabic(String s) => RegExp('[\u0600-\u06FF]').hasMatch(s);

/// Text in its own direction, whatever stands around it.
Text _t(String s, {TextStyle? style, TextAlign? align}) => Text(
  s,
  style: style,
  textAlign: align,
  textDirection: _arabic(s) ? TextDirection.rtl : TextDirection.ltr,
);

/// The quotation as the customer gets it.
Future<Uint8List> quotePdf(
  Quote quote,
  Company company,
  Uint8List? logo,
) async {
  final base = Font.ttf(
    await rootBundle.load('assets/fonts/Cairo_400Regular.ttf'),
  );
  final bold = Font.ttf(
    await rootBundle.load('assets/fonts/Cairo_700Bold.ttf'),
  );
  final sums = quote.sums;
  final date = DateFormat('yyyy/MM/dd', 'en');
  const small = TextStyle(fontSize: 9, color: _grey);
  final strong = TextStyle(fontBold: bold, fontWeight: FontWeight.bold);

  Widget cell(String s, {TextStyle? style, bool start = false}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: _t(
      s,
      style: style,
      align: start ? TextAlign.right : TextAlign.center,
    ),
  );

  Widget sum(String label, double value, {bool last = false}) {
    final style = last
        ? strong.copyWith(fontSize: 13, color: PdfColors.white)
        : const TextStyle();
    return Container(
      color: last ? _ink : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _t(label, style: style),
          Row(
            children: [
              _t(amount(value), style: style),
              SizedBox(width: 4),
              _t(company.currency, style: style),
            ],
          ),
        ],
      ),
    );
  }

  final head = strong.copyWith(color: PdfColors.white, fontSize: 10);
  final document = Document(title: quote.fileName, author: company.name)
    ..addPage(
      MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const EdgeInsets.all(36),
        textDirection: TextDirection.rtl,
        theme: ThemeData.withFont(base: base, bold: bold).copyWith(
          defaultTextStyle: TextStyle(
            font: base,
            fontBold: bold,
            fontSize: 11,
            color: _ink,
          ),
        ),
        footer: (context) => context.pagesCount == 1
            ? SizedBox()
            : Center(
                child: _t(
                  '${context.pageNumber} / ${context.pagesCount}',
                  style: small,
                ),
              ),
        build: (context) => [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (logo != null) ...[
                Container(
                  width: 72,
                  height: 72,
                  child: Image(MemoryImage(logo), fit: BoxFit.contain),
                ),
                SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _t(company.name, style: strong.copyWith(fontSize: 17)),
                    for (final line in [
                      company.address,
                      company.phone,
                      company.email,
                      if (company.taxNumber case final n?)
                        'رقم التسجيل الضريبي: $n',
                    ])
                      if (line != null) _t(line, style: small),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _t('عرض سعر', style: strong.copyWith(fontSize: 22)),
                  for (final (label, value) in [
                    ('رقم', '${quote.number}'),
                    ('التاريخ', date.format(quote.createdAt)),
                    if (quote.validUntil case final d?)
                      ('ساري حتى', date.format(d)),
                  ])
                    Row(
                      children: [
                        _t(label, style: small),
                        SizedBox(width: 6),
                        _t(value, style: small.copyWith(color: _ink)),
                      ],
                    ),
                ],
              ),
            ],
          ),
          SizedBox(height: 18),
          Container(
            width: double.infinity,
            color: _soft,
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                _t('مقدم إلى', style: small),
                SizedBox(width: 8),
                Expanded(child: _t(quote.customer, style: strong)),
              ],
            ),
          ),
          SizedBox(height: 14),
          // The first column stands on the left, so they go in reverse.
          Table(
            columnWidths: const {
              0: FlexColumnWidth(2),
              1: FlexColumnWidth(1.8),
              2: FlexColumnWidth(1.2),
              3: FlexColumnWidth(5),
              4: FixedColumnWidth(30),
            },
            border: const TableBorder(
              horizontalInside: BorderSide(color: PdfColors.grey300, width: .5),
              bottom: BorderSide(color: PdfColors.grey300, width: .5),
            ),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                repeat: true,
                decoration: const BoxDecoration(color: _ink),
                children: [
                  cell('الإجمالي', style: head),
                  cell('السعر', style: head),
                  cell('الكمية', style: head),
                  cell('البند', style: head, start: true),
                  cell('م', style: head),
                ],
              ),
              for (final (i, item) in quote.items.indexed)
                TableRow(
                  children: [
                    cell(amount(item.total)),
                    cell(amount(item.price)),
                    cell(plain(item.quantity)),
                    cell(item.name, start: true),
                    cell('${i + 1}', style: small),
                  ],
                ),
            ],
          ),
          SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: SizedBox()),
              SizedBox(
                width: 230,
                child: Column(
                  children: [
                    if (sums.off != 0 || sums.tax != 0)
                      sum('المجموع', sums.subtotal),
                    if (sums.off != 0)
                      sum(
                        quote.percent ? 'خصم ${plain(quote.discount)}%' : 'خصم',
                        -sums.off,
                      ),
                    if (sums.tax != 0)
                      sum('ضريبة ${plain(quote.taxRate)}%', sums.tax),
                    sum('الإجمالي', sums.total, last: true),
                  ],
                ),
              ),
            ],
          ),
          if (quote.notes case final notes?) ...[
            SizedBox(height: 20),
            _t('ملاحظات وشروط', style: strong),
            SizedBox(height: 4),
            for (final line in notes.split('\n'))
              if (line.trim().isNotEmpty)
                SizedBox(
                  width: double.infinity,
                  child: _t(line.trim(), align: TextAlign.right),
                ),
          ],
        ],
      ),
    );
  return document.save();
}
