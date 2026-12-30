import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'assistant.dart';
import 'chats.dart';
import 'meta_hub.dart';

typedef Row = Map<String, dynamic>;

/// The storage operations the app needs; tests swap in an in-memory one.
abstract class Api {
  /// The user's business, plan and how to pay.
  Future<Row> billing();
  Future<void> saveProfile(Row row);
  Future<void> addPayment(Row row);
  Future<void> deleteMe();

  // For admins only; the server refuses everybody else.
  Future<List<Row>> waitingPayments();
  Future<void> decidePayment(String id, bool approve);
  Future<void> saveEgpPrices(int month, int year);

  Future<List<Row>> accounts();
  Future<List<Row>> contacts();
  Future<List<Row>> templates();
  Future<List<Row>> knowledge();
  Future<List<Row>> questions();
  Future<Row?> company();
  Future<List<Row>> quotes();
  Future<void> approveQuestions(List<String> ids);
  Future<List<Row>> openFollowUps();

  /// Whether this phone is the one to send it.
  Future<bool> claimFollowUp(String id);
  Future<List<Row>> activities(String contactId);
  Future<int> callsSince(DateTime since);
  Future<Row> insert(String table, Row row);
  Future<List<Row>> insertAll(String table, List<Row> rows);
  Future<Row> update(String table, String id, Row row);
  Future<void> delete(String table, String id);

  /// The unfinished broadcast, with its targets.
  Future<Row?> openBroadcast();
  Future<int> broadcastsSince(DateTime since);

  /// Takes a customer's turn in a broadcast. False when another device did.
  Future<bool> claimTarget(String id, DateTime at);
  Future<void> markReplied(List<String> contactIds);

  Future<List<Row>> metaPages();
  Future<void> updateMetaPage(String pageId, Row row);
  Future<void> deleteMetaPage(String pageId);

  /// Removes the customers a Page brought in that nobody worked on.
  Future<int> removeUntouched(String pageId);

  /// Asks the "meta" edge function. Throws a [ChatFailure] when Meta refuses.
  Future<Row> meta(Row body);

  /// Asks the "assistant" edge function; a [ChatFailure] says what is wrong.
  Future<Row> assistant(Row body);

  /// Stores a file and returns where.
  Future<String> upload(String name, String mime, Uint8List bytes);
  Future<Uint8List> download(String path);
  Future<void> removeFiles(List<String> paths);
}

class SupabaseApi implements Api {
  SupabaseClient get _db => Supabase.instance.client;

  /// The server caps a response at 1000 rows, so read page by page.
  Future<List<Row>> _pages(
    PostgrestTransformBuilder<List<Row>> Function() query,
  ) async {
    const size = 1000;
    final rows = <Row>[];
    while (true) {
      final page = await query().range(rows.length, rows.length + size - 1);
      rows.addAll(page);
      if (page.length < size) return rows;
    }
  }

  @override
  Future<Row> billing() => _db.rpc<Row>('billing');

  @override
  Future<void> saveProfile(Row row) => _db.from('profiles').upsert({
    'user_id': _db.auth.currentUser!.id,
    ...row,
  });

  @override
  Future<void> addPayment(Row row) => _db.from('payments').insert(row);

  @override
  Future<void> deleteMe() => _db.rpc<void>('delete_me');

  @override
  Future<List<Row>> waitingPayments() async =>
      (await _db.rpc<List<dynamic>>('waiting_payments')).cast<Row>();

  @override
  Future<void> decidePayment(String id, bool approve) => _db.rpc<void>(
    'decide_payment',
    params: {'payment': id, 'approve': approve},
  );

  @override
  Future<void> saveEgpPrices(int month, int year) =>
      _db.rpc<void>('save_egp_prices', params: {'month': month, 'year': year});

  @override
  Future<List<Row>> accounts() =>
      _db.from('accounts').select().order('created_at', ascending: true);

  @override
  Future<List<Row>> templates() =>
      _db.from('templates').select().order('created_at', ascending: true);

  @override
  Future<List<Row>> knowledge() =>
      _db.from('knowledge').select().order('created_at', ascending: true);

  @override
  Future<List<Row>> questions() => _pages(
    () => _db
        .from('questions')
        .select()
        .order('created_at', ascending: true)
        .order('id', ascending: true),
  );

  @override
  Future<Row?> company() => _db.from('companies').select().maybeSingle();

  @override
  Future<List<Row>> quotes() =>
      _pages(() => _db.from('quotes').select().order('number'));

  @override
  Future<void> approveQuestions(List<String> ids) async {
    // They travel in the address, which has a limit.
    for (var i = 0; i < ids.length; i += 100) {
      await _db
          .from('questions')
          .update({'approved': true})
          .inFilter('id', ids.skip(i).take(100).toList());
    }
  }

  @override
  Future<List<Row>> contacts() => _pages(
    () => _db
        .from('contacts')
        .select()
        .order('created_at', ascending: false)
        .order('id'),
  );

  @override
  Future<List<Row>> openFollowUps() => _pages(
    () => _db
        .from('followups')
        .select()
        .isFilter('done_at', null)
        .order('due_at', ascending: true)
        .order('id'),
  );

  @override
  Future<bool> claimFollowUp(String id) async =>
      (await _db
              .from('followups')
              .update({'send_state': 'sending'})
              .eq('id', id)
              .eq('send_state', 'waiting')
              .isFilter('done_at', null)
              .select('id'))
          .isNotEmpty;

  @override
  Future<List<Row>> activities(String contactId) => _db
      .from('activities')
      .select()
      .eq('contact_id', contactId)
      .order('created_at', ascending: false)
      .limit(300);

  @override
  Future<int> callsSince(DateTime since) => _db
      .from('activities')
      .count()
      .eq('type', 'call')
      .gte('created_at', since.toUtc().toIso8601String());

  @override
  Future<Row> insert(String table, Row row) =>
      _db.from(table).insert(row).select().single();

  @override
  Future<List<Row>> insertAll(String table, List<Row> rows) =>
      _db.from(table).insert(rows).select();

  @override
  Future<Row> update(String table, String id, Row row) =>
      _db.from(table).update(row).eq('id', id).select().single();

  @override
  Future<void> delete(String table, String id) =>
      _db.from(table).delete().eq('id', id);

  @override
  Future<Row?> openBroadcast() => _db
      .from('broadcasts')
      .select('*, broadcast_targets(*)')
      .isFilter('ended_at', null)
      .order('id', referencedTable: 'broadcast_targets', ascending: true)
      .maybeSingle();

  @override
  Future<bool> claimTarget(String id, DateTime at) async =>
      (await _db
              .from('broadcast_targets')
              .update({'state': 'failed', 'at': at.toUtc().toIso8601String()})
              .eq('id', id)
              .eq('state', 'waiting')
              .select('id'))
          .isNotEmpty;

  @override
  Future<int> broadcastsSince(DateTime since) => _db
      .from('broadcast_targets')
      .count()
      .inFilter('state', ['sent', 'failed'])
      .gte('at', since.toUtc().toIso8601String());

  @override
  Future<void> markReplied(List<String> contactIds) async {
    // They travel in the address, which has a limit.
    for (var i = 0; i < contactIds.length; i += 100) {
      await _db
          .from('contacts')
          .update({'replied': true})
          .inFilter('id', contactIds.skip(i).take(100).toList());
    }
  }

  @override
  Future<List<Row>> metaPages() =>
      _db.from('meta_pages').select().order('created_at', ascending: true);

  @override
  Future<void> updateMetaPage(String pageId, Row row) =>
      _db.from('meta_pages').update(row).eq('page_id', pageId);

  @override
  Future<void> deleteMetaPage(String pageId) =>
      _db.from('meta_pages').delete().eq('page_id', pageId);

  @override
  Future<int> removeUntouched(String pageId) =>
      _db.rpc<int>('remove_untouched', params: {'page': pageId});

  @override
  Future<Row> meta(Row body) => _invoke(
    'meta',
    body,
    (code, message) => ChatFailure(
      metaProblem(code, message),
      code: code,
      elsewhere: code == 'permission' || code == 'window',
    ),
  );

  @override
  Future<Row> assistant(Row body) => _invoke(
    'assistant',
    body,
    (code, _) => ChatFailure(assistantProblem(code), code: code),
  );

  Future<Row> _invoke(
    String function,
    Row body,
    ChatFailure Function(String code, String? message) problem,
  ) async {
    try {
      final answer = await _db.functions.invoke(function, body: body);
      return answer.data as Row;
    } on FunctionException catch (e) {
      if (e.details case {'code': final String code}) {
        throw problem(code, (e.details as Map)['message'] as String?);
      }
      rethrow;
    }
  }

  StorageFileApi get _files => _db.storage.from('templates');

  @override
  Future<String> upload(String name, String mime, Uint8List bytes) async {
    // The storage refuses Arabic names, so the path has only the extension.
    final extension = RegExp(r'\.[A-Za-z0-9]{1,8}$').stringMatch(name) ?? '';
    final path =
        '${_db.auth.currentUser!.id}/'
        '${DateTime.now().microsecondsSinceEpoch}$extension';
    await _files.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mime),
    );
    return path;
  }

  @override
  Future<Uint8List> download(String path) => _files.download(path);

  @override
  Future<void> removeFiles(List<String> paths) => _files.remove(paths);
}
