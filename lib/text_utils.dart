import 'package:intl/intl.dart' as intl;

import 'words.dart';

String latinDigits(String s) => s.replaceAllMapped(
  RegExp('[٠-٩۰-۹]'),
  (m) =>
      '${(m[0]!.codeUnitAt(0) - (m[0]!.codeUnitAt(0) >= 0x6F0 ? 0x6F0 : 0x660))}',
);

/// Turns whatever was typed or pasted into international digits without "+",
/// the form wa.me needs. Local numbers are taken as Egyptian.
/// Returns null when it cannot be a phone number.
String? normalizePhone(String input) {
  final s = latinDigits(input).trim();
  final international = RegExp(r'^\D*\+').hasMatch(s);
  var d = s.replaceAll(RegExp(r'\D'), '');
  if (!international) {
    if (d.startsWith('00')) {
      d = d.substring(2);
    } else if (d.startsWith('0')) {
      d = '20${d.substring(1)}';
    } else if (RegExp(r'^1[0125]\d{8}$').hasMatch(d)) {
      d = '20$d';
    }
  }
  // "+20 010..." is a common way of writing it.
  if (RegExp(r'^2001[0125]\d{8}$').hasMatch(d)) d = '20${d.substring(3)}';
  return d.length < 8 || d.length > 15 ? null : d;
}

/// How people here write a number: 01... in Egypt, 00 and the country code
/// elsewhere. No "+", which lands on the wrong side in right-to-left text.
String localPhone(String phone) =>
    phone.startsWith('20') ? '0${phone.substring(2)}' : '00$phone';

/// Accepts "@name", "name" or a full profile link and keeps the user name.
String? profileHandle(String input) {
  var s = input.trim();
  if (s.isEmpty) return null;
  if (s.contains('/')) {
    final uri = Uri.tryParse(s.contains('://') ? s : 'https://$s');
    if (uri == null) return null;
    final id = uri.queryParameters['id'];
    if (id != null && id.isNotEmpty) return id;
    final parts = uri.pathSegments
        .where((p) => p.isNotEmpty && p != 'm' && p != 't')
        .toList();
    if (parts.isEmpty) return null;
    s = parts.first;
  }
  s = s.replaceFirst(RegExp('^@'), '');
  return s.isEmpty || s.contains(RegExp(r'\s')) ? null : s;
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

int daysFromToday(DateTime d) {
  final n = DateTime.now();
  return DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
}

String formatWhen(DateTime d) {
  final time = intl.DateFormat('h:mm a', language.value.name).format(d);
  final day = switch (daysFromToday(d)) {
    0 => tr('النهارده', 'Today'),
    1 => tr('بكرة', 'Tomorrow'),
    -1 => tr('امبارح', 'Yesterday'),
    _ when d.year != DateTime.now().year => intl.DateFormat(
      'd MMM y',
      language.value.name,
    ).format(d),
    _ => intl.DateFormat('EEE d MMM', language.value.name).format(d),
  };
  return latinDigits('$day $time');
}
