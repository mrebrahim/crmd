import 'words.dart';

/// The two ways to pay for Unlimited.
enum Plan {
  month(Words('شهري', 'Monthly'), 29, Words('في الشهر', 'a month')),
  year(Words('سنوي', 'Yearly'), 300, Words('في السنة', 'a year'));

  const Plan(this._label, this.usd, this._per);
  final Words _label;
  final int usd;
  final Words _per;

  String get label => _label.now;
  String get per => _per.now;

  /// What a year costs when paid by the month.
  static int get yearByMonth => month.usd * 12;
}

/// Who the user is to us: their business, and what they paid for. The server
/// holds the limits itself; this is for showing them.
class Billing {
  Billing.fromMap(Map<String, dynamic> m)
    : userId = m['user_id'] as String,
      email = m['email'] as String?,
      business = (m['profile'] as Map?)?['business'] as String?,
      sector = (m['profile'] as Map?)?['sector'] as String?,
      source = (m['subscription'] as Map?)?['source'] as String?,
      renews = (m['subscription'] as Map?)?['renews'] == true,
      until = switch (m['subscription']) {
        {'until': final String at} => DateTime.parse(at).toLocal(),
        _ => null,
      },
      payment = m['payment'] as String?,
      admin = m['admin'] == true,
      waiting = m['waiting'] as int? ?? 0,
      settings = m['settings'] as Map<String, dynamic>? ?? const {};

  final String userId;
  final String? email;
  final String? business;
  final String? sector;

  /// Where the subscription came from: stripe, instapay or gift.
  final String? source;
  final bool renews;
  final DateTime? until;

  /// The state of the last InstaPay payment: waiting, approved or refused.
  final String? payment;

  /// Approves the InstaPay payments; [waiting] is how many there are.
  final bool admin;
  final int waiting;
  final Map<String, dynamic> settings;

  bool get pro => until?.isAfter(DateTime.now()) ?? false;

  String? _text(String key) => settings[key] as String?;
  String? get instapayPhone => _text('instapay_phone');
  Uri? get instapayLink => _uri('instapay_link');
  Uri? get portalLink => _uri('portal_link');
  Uri? _uri(String key) => _text(key) == null ? null : Uri.parse(_text(key)!);

  int? egp(Plan plan) => settings['egp_${plan.name}'] as int?;

  /// Stripe's page. The user's id on it tells the server who paid.
  Uri? checkout(Plan plan) => _uri('${plan.name}ly_link')?.replace(
    queryParameters: {'client_reference_id': userId, 'prefilled_email': ?email},
  );
}

/// An InstaPay payment an admin has to look up.
class Payment {
  Payment.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      plan = Plan.values.byName(m['plan'] as String),
      sender = m['sender'] as String,
      reference = m['reference'] as String,
      email = m['email'] as String?,
      business = m['business'] as String?,
      createdAt = DateTime.parse(m['created_at'] as String).toLocal();

  final String id;
  final Plan plan;
  final String sender;
  final String reference;
  final String? email;
  final String? business;
  final DateTime createdAt;
}
