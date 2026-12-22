import 'package:supabase_flutter/supabase_flutter.dart';

typedef Row = Map<String, dynamic>;

/// The storage operations the app needs; tests swap in an in-memory one.
abstract class Api {
  Future<List<Row>> accounts();
  Future<List<Row>> contacts();
  Future<List<Row>> openFollowUps();
  Future<List<Row>> activities(String contactId);
  Future<int> callsSince(DateTime since);
  Future<Row> insert(String table, Row row);
  Future<List<Row>> insertAll(String table, List<Row> rows);
  Future<Row> update(String table, String id, Row row);
  Future<void> delete(String table, String id);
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
  Future<List<Row>> accounts() =>
      _db.from('accounts').select().order('created_at');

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
}
