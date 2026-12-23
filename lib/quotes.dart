import 'package:intl/intl.dart' hide TextDirection;

import 'text_utils.dart';

/// What stands at the top of every quotation.
class Company {
  Company.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      name = m['name'] as String,
      address = m['address'] as String?,
      phone = m['phone'] as String?,
      email = m['email'] as String?,
      taxNumber = m['tax_number'] as String?,
      currency = m['currency'] as String,
      terms = m['terms'] as String?,
      logo = m['logo'] as String?;

  final String id;
  final String name;
  final String? address;
  final String? phone;
  final String? email;
  final String? taxNumber;
  final String currency;

  /// Goes under every new quotation unless it is changed there.
  final String? terms;

  /// Where its picture is stored.
  final String? logo;
}

/// To the hundredth, as amounts are written.
double _round(double v) => (v * 100).roundToDouble() / 100;

class QuoteItem {
  const QuoteItem(this.name, this.quantity, this.price);
  QuoteItem.fromMap(Map<String, dynamic> m)
    : name = m['name'] as String,
      quantity = (m['quantity'] as num).toDouble(),
      price = (m['price'] as num).toDouble();

  final String name;
  final double quantity;
  final double price;

  double get total => _round(quantity * price);

  Map<String, dynamic> toMap() => {
    'name': name,
    'quantity': quantity,
    'price': price,
  };
}

/// The sums of a quotation: the discount comes off first, then the tax goes on.
class QuoteSums {
  QuoteSums(
    List<QuoteItem> items, {
    required double discount,
    required bool percent,
    required double tax,
  }) : subtotal = _round(items.fold(0, (sum, i) => sum + i.total)) {
    off = _round(percent ? subtotal * discount / 100 : discount);
    this.tax = _round((subtotal - off) * tax / 100);
    total = _round(subtotal - off + this.tax);
  }

  final double subtotal;
  late final double off;
  late final double tax;
  late final double total;
}

class Quote {
  Quote.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      number = m['number'] as int,
      contactId = m['contact_id'] as String?,
      customer = m['customer'] as String,
      items = [
        for (final i in m['items'] as List)
          QuoteItem.fromMap(i as Map<String, dynamic>),
      ],
      discount = (m['discount'] as num).toDouble(),
      percent = m['discount_percent'] as bool,
      taxRate = (m['tax_rate'] as num).toDouble(),
      notes = m['notes'] as String?,
      validUntil = m['valid_until'] == null
          ? null
          : DateTime.parse(m['valid_until'] as String),
      createdAt = DateTime.parse(m['created_at'] as String).toLocal();

  final String id;
  final int number;
  final String? contactId;
  final String customer;
  final List<QuoteItem> items;
  final double discount;

  /// Whether [discount] is a percentage rather than an amount.
  final bool percent;
  final double taxRate;
  final String? notes;
  final DateTime? validUntil;
  final DateTime createdAt;

  late final sums = QuoteSums(
    items,
    discount: discount,
    percent: percent,
    tax: taxRate,
  );

  String get fileName => 'عرض سعر $number - $customer.pdf'.replaceAll(
    RegExp(r'[\\/:*?"<>|\n]'),
    ' ',
  );
}

/// 1500 as 1,500 and 99.5 as 99.50.
String amount(double v) =>
    NumberFormat(v == v.roundToDouble() ? '#,##0' : '#,##0.00', 'en').format(v);

/// 3 as 3 and 2.5 as 2.5.
String plain(double v) => NumberFormat('0.###', 'en').format(v);

/// A number as people type it: Arabic digits, and commas between thousands.
double? parseNumber(String text) {
  final clean = latinDigits(text.trim())
      .replaceAll('٫', '.')
      .replaceAll(RegExp('[,٬ ]'), '');
  final value = double.tryParse(clean);
  return value == null || !value.isFinite || value < 0 || value > 1e12
      ? null
      : value;
}
