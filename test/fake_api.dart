import 'dart:typed_data';

import 'package:sales_crm/device_files.dart';
import 'package:sales_crm/api.dart';

/// In-memory stand-in for the database, triggers included.
class FakeApi implements Api {
  final tables = <String, List<Row>>{
    'accounts': [],
    'contacts': [],
    'activities': [],
    'followups': [],
    'templates': [],
    'meta_pages': [],
    'knowledge': [],
    'questions': [],
    'companies': [],
    'quotes': [],
    'broadcasts': [],
    'broadcast_targets': [],
  };

  /// Stands in for the edge function.
  Future<Row> Function(Row body)? onMeta;
  Future<Row> Function(Row body)? onAssistant;
  final files = <String, Uint8List>{};
  int _id = 0;

  /// What the server says about the user; most tests are not about paying.
  final plan = <String, dynamic>{
    'user_id': 'u1',
    'email': 'a@b.c',
    'profile': {'business': 'النور', 'sector': 'عقارات'},
    'subscription': {'source': 'gift', 'until': '2099-01-01T00:00:00Z'},
    'payment': null,
    'admin': false,
    'waiting': 0,
    'settings': <String, dynamic>{
      'monthly_link': 'https://buy.stripe.com/m',
      'yearly_link': 'https://buy.stripe.com/y',
      'instapay_phone': '+20100',
      'instapay_link': 'https://ipn.eg/x',
    },
  };
  final payments = <Row>[];

  @override
  Future<Row> billing() async => plan;

  @override
  Future<void> saveProfile(Row row) async => plan['profile'] = row;

  @override
  Future<void> addPayment(Row row) async {
    payments.add({
      ...row,
      'id': '${++_id}',
      'created_at': DateTime.now().toIso8601String(),
    });
    plan['payment'] = 'waiting';
  }

  @override
  Future<void> deleteMe() async => tables.forEach((_, rows) => rows.clear());

  @override
  Future<List<Row>> waitingPayments() async => [...payments];

  @override
  Future<void> decidePayment(String id, bool approve) async {
    payments.removeWhere((p) => p['id'] == id);
    plan['payment'] = approve ? 'approved' : 'refused';
  }

  @override
  Future<void> saveEgpPrices(int month, int year) async {
    (plan['settings'] as Row).addAll({'egp_month': month, 'egp_year': year});
  }

  bool offline = false;

  Future<void> _net() async {
    if (offline) throw Exception('offline');
  }

  @override
  Future<List<Row>> accounts() async {
    await _net();
    return [...tables['accounts']!];
  }

  @override
  Future<Row?> openBroadcast() async {
    final b = tables['broadcasts']!
        .where((b) => b['ended_at'] == null)
        .firstOrNull;
    return b == null
        ? null
        : {
            ...b,
            'broadcast_targets': [
              for (final t in tables['broadcast_targets']!)
                if (t['broadcast_id'] == b['id']) {'state': 'waiting', ...t},
            ],
          };
  }

  @override
  Future<bool> claimFollowUp(String id) async {
    await _net();
    final row = _row('followups', id);
    if (row['send_state'] != 'waiting' || row['done_at'] != null) return false;
    row['send_state'] = 'sending';
    return true;
  }

  @override
  Future<bool> claimTarget(String id, DateTime at) async {
    await _net();
    final row = _row('broadcast_targets', id);
    if ((row['state'] ?? 'waiting') != 'waiting') return false;
    row.addAll({'state': 'failed', 'at': at.toUtc().toIso8601String()});
    return true;
  }

  @override
  Future<int> broadcastsSince(DateTime since) async =>
      tables['broadcast_targets']!
          .where((t) => {'sent', 'failed'}.contains(t['state']))
          .length;

  @override
  Future<void> markReplied(List<String> contactIds) async {
    for (final id in contactIds) {
      _row('contacts', id)['replied'] = true;
    }
  }

  @override
  Future<List<Row>> metaPages() async => [...tables['meta_pages']!];

  @override
  Future<void> updateMetaPage(String pageId, Row row) async =>
      tables['meta_pages']!
          .firstWhere((p) => p['page_id'] == pageId)
          .addAll(row);

  @override
  Future<void> deleteMetaPage(String pageId) async =>
      tables['meta_pages']!.removeWhere((p) => p['page_id'] == pageId);

  @override
  Future<int> removeUntouched(String pageId) async {
    final contacts = tables['contacts']!;
    final before = contacts.length;
    contacts.removeWhere(
      (c) =>
          c['meta_page'] == pageId &&
          c['status'] == 'inbox' &&
          c['last_contact_at'] == null,
    );
    return before - contacts.length;
  }

  @override
  Future<Row> meta(Row body) => onMeta!(body);

  @override
  Future<Row> assistant(Row body) => onAssistant!(body);

  @override
  Future<Row?> company() async => tables['companies']!.firstOrNull;

  @override
  Future<List<Row>> quotes() async => tables['quotes']!.reversed.toList();

  @override
  Future<List<Row>> questions() async => [...tables['questions']!];

  @override
  Future<void> approveQuestions(List<String> ids) async {
    for (final id in ids) {
      _row('questions', id)['approved'] = true;
    }
  }

  @override
  Future<List<Row>> knowledge() async => [...tables['knowledge']!];

  @override
  Future<List<Row>> templates() async => [...tables['templates']!];

  @override
  Future<String> upload(String name, String mime, Uint8List bytes) async {
    await _net();
    final path = 'u/${++_id}';
    files[path] = bytes;
    return path;
  }

  @override
  Future<Uint8List> download(String path) async => files[path]!;

  @override
  Future<void> removeFiles(List<String> paths) async =>
      paths.forEach(files.remove);

  @override
  Future<List<Row>> contacts() async => tables['contacts']!.reversed.toList();

  @override
  Future<List<Row>> openFollowUps() async =>
      tables['followups']!.where((f) => f['done_at'] == null).toList();

  @override
  Future<List<Row>> activities(String contactId) async => tables['activities']!
      .where((a) => a['contact_id'] == contactId)
      .toList()
      .reversed
      .toList();

  @override
  Future<int> callsSince(DateTime since) async =>
      tables['activities']!.where((a) => a['type'] == 'call').length;

  @override
  Future<Row> insert(String table, Row row) async {
    await _net();
    final now = DateTime.now().toUtc().toIso8601String();
    final saved = {
      if (table == 'contacts') 'status': 'lead',
      if (table == 'companies') 'currency': 'جنيه',
      if (table == 'quotes') 'number': tables['quotes']!.length + 1,
      'created_at': now,
      ...row,
      'id': '${++_id}',
    };
    tables[table]!.add(saved);
    if (table == 'activities' && !{'note', 'status'}.contains(row['type'])) {
      _row('contacts', row['contact_id'] as String)['last_contact_at'] = now;
    }
    return {...saved};
  }

  @override
  Future<List<Row>> insertAll(String table, List<Row> rows) async => [
    for (final r in rows) await insert(table, r),
  ];

  Row _row(String table, String id) =>
      tables[table]!.firstWhere((r) => r['id'] == id);

  @override
  Future<Row> update(String table, String id, Row row) async {
    await _net();
    final saved = _row(table, id);
    final before = saved['status'];
    saved.addAll(row);
    if (table == 'contacts' && saved['status'] != before) {
      await insert('activities', {
        'contact_id': id,
        'type': 'status',
        'outcome': saved['status'],
        'body': null,
      });
    }
    return {...saved};
  }

  @override
  Future<void> delete(String table, String id) async {
    await _net();
    tables[table]!.removeWhere((r) => r['id'] == id);
  }
}

/// Keeps files in memory.
class FakeFiles extends DeviceFiles {
  final files = <String, Uint8List>{};
  int _id = 0;

  @override
  Future<String> save(String name, Uint8List bytes) async {
    final path = 'device/${++_id}';
    files[path] = bytes;
    return path;
  }

  @override
  Future<Uint8List?> read(String path) async => files[path];

  @override
  Future<void> remove(String path) async => files.remove(path);
}
