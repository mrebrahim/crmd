import 'package:flutter/foundation.dart';

import 'api.dart';
import 'models.dart';
import 'reminders.dart';
import 'text_utils.dart';
import 'wa_hub.dart';

/// Everything on screen reads from here; every change goes through here.
class Crm extends ChangeNotifier {
  Crm(this.api, this.reminders);

  final Api api;
  final Reminders reminders;

  bool loaded = false;
  int callsToday = 0;
  List<Account> accounts = [];
  Map<String, Contact> _contacts = {};
  List<FollowUp> _followUps = [];

  List<Contact> get contacts => _contacts.values.toList();
  List<FollowUp> get followUps => _followUps;

  Contact? contact(String id) => _contacts[id];
  Account? account(String? id) => accounts.where((a) => a.id == id).firstOrNull;
  List<FollowUp> followUpsOf(String contactId) =>
      _followUps.where((f) => f.contactId == contactId).toList();
  Contact? byPhone(String phone) =>
      _contacts.values.where((c) => c.phone == phone).firstOrNull;

  /// WhatsApp arrivals nobody looked at yet.
  int get inboxCount =>
      _contacts.values.where((c) => c.status == Status.inbox).length;

  /// Open customers nobody planned a next step for: the ones that get lost.
  List<Contact> get withoutNextStep {
    final planned = {for (final f in _followUps) f.contactId};
    return contacts
        .where((c) => c.status.isOpen && !planned.contains(c.id))
        .toList();
  }

  Future<void>? _running;

  /// Loading and importing both replace the list of customers, so they take
  /// turns.
  Future<void> _inTurn(Future<void> Function() work) {
    final before = _running;
    final run = () async {
      if (before != null) await before;
      await work();
    }();
    _running = run.catchError((_) {});
    return run;
  }

  Future<void> load() => _inTurn(_load);

  Future<void> _load() async {
    final (a, c, f, calls) = await (
      api.accounts(),
      api.contacts(),
      api.openFollowUps(),
      api.callsSince(dayOf(DateTime.now())),
    ).wait;
    accounts = a.map(Account.fromMap).toList();
    _contacts = {
      for (final row in c) row['id'] as String: Contact.fromMap(row),
    };
    _followUps = f.map(FollowUp.fromMap).toList();
    callsToday = calls;
    loaded = true;
    _changed();
  }

  void _changed() {
    _followUps.sort((a, b) => a.dueAt.compareTo(b.dueAt));
    notifyListeners();
    reminders.sync(_followUps, _contacts);
  }

  /// Creates the contact when [id] is null.
  Future<Contact> saveContact(String? id, Row values) async {
    final row = id == null
        ? await api.insert('contacts', values)
        : await api.update('contacts', id, values);
    final contact = Contact.fromMap(row);
    _contacts = id == null
        ? {contact.id: contact, ..._contacts}
        : {..._contacts, contact.id: contact};
    _changed();
    return contact;
  }

  /// Makes a customer out of every chat that does not have one yet, and fills
  /// in what WhatsApp knows about the existing ones. Safe to repeat.
  Future<void> importChats(String accountId, List<WaChat> chats) =>
      _inTurn(() => _import(accountId, chats));

  static const _nameless = 'عميل واتساب';

  Future<void> _import(String accountId, List<WaChat> chats) async {
    if (!loaded || account(accountId) == null) return;
    final byWaId = <String, Contact>{};
    final byNumber = <String, Contact>{};
    final byTitle = <String, Contact>{};
    for (final c in _contacts.values) {
      if (c.phone case final p?) byNumber[p] = c;
      if (c.accountId != accountId) continue;
      if (c.waId case final w?) {
        byWaId[w] = c;
      } else if (c.waName case final n?) {
        byTitle[n] = c;
      }
    }
    final numbers = byNumber.keys.toSet();
    final fresh = <Row>[];
    for (final chat in chats) {
      final phone = chat.phone;
      final known =
          byWaId[chat.id] ??
          (phone == null ? byTitle[chat.name] : byNumber[phone]);
      if (known != null) {
        final free = known.accountId == null || known.accountId == accountId;
        final nameless =
            known.status == Status.inbox &&
            (known.name == _nameless ||
                (known.phone != null &&
                    known.name == localPhone(known.phone!)));
        final better =
            chat.name ??
            (known.name == _nameless && phone != null
                ? localPhone(phone)
                : null);
        final changes = {
          if (nameless && better != null && better != known.name)
            'name': better,
          if (known.waId == null && free) ...{
            'wa_id': chat.id,
            'account_id': accountId,
          },
          if (known.phone == null && phone != null && numbers.add(phone))
            'phone': phone,
        };
        if (changes.isNotEmpty) await saveContact(known.id, changes);
        continue;
      }
      // The same number can sit in two chats, an old one and a new one.
      if (phone != null && !numbers.add(phone)) continue;
      fresh.add({
        'name': chat.name ?? (phone == null ? _nameless : localPhone(phone)),
        'phone': phone,
        'account_id': accountId,
        'wa_id': chat.id,
        'source': sources.first,
        'status': Status.inbox.name,
        'created_at': chat.time.toUtc().toIso8601String(),
      });
    }
    if (fresh.isEmpty) return;
    for (var i = 0; i < fresh.length; i += 200) {
      final rows = await api.insertAll(
        'contacts',
        fresh.sublist(i, i + 200 > fresh.length ? fresh.length : i + 200),
      );
      _contacts = {
        for (final r in rows) r['id'] as String: Contact.fromMap(r),
        ..._contacts,
      };
      _changed();
    }
  }

  /// A deleted WhatsApp customer leaves a bare "not a customer" row behind:
  /// the chat still exists and would bring them right back.
  Future<void> deleteContact(String id) async {
    final old = _contacts[id];
    await api.delete('contacts', id);
    _contacts = {..._contacts}..remove(id);
    if (old?.waId != null) {
      final row = await api.insert('contacts', {
        for (final k in ['name', 'phone', 'account_id', 'wa_id'])
          k: old!.map[k],
        'status': Status.ignored.name,
      });
      _contacts[row['id'] as String] = Contact.fromMap(row);
    }
    _followUps = _followUps.where((f) => f.contactId != id).toList();
    _changed();
  }

  Future<List<Activity>> activities(String contactId) async =>
      (await api.activities(contactId)).map(Activity.fromMap).toList();

  Future<Activity> log(
    String contactId,
    ActivityType type, {
    String? outcome,
    String? body,
  }) async {
    final activity = Activity.fromMap(
      await api.insert('activities', {
        'contact_id': contactId,
        'type': type.name,
        'outcome': outcome,
        'body': body,
      }),
    );
    if (type == ActivityType.call) callsToday++;
    // The database stamps last_contact_at itself; mirror it here.
    if (type != ActivityType.note && type != ActivityType.status) {
      if (_contacts[contactId] case final c?) {
        _contacts[contactId] = Contact.fromMap({
          ...c.map,
          'last_contact_at': activity.createdAt.toUtc().toIso8601String(),
        });
      }
    }
    _changed();
    return activity;
  }

  Future<void> updateActivity(
    String id, {
    String? outcome,
    String? body,
  }) async {
    await api.update('activities', id, {'outcome': outcome, 'body': body});
    notifyListeners();
  }

  Future<void> addFollowUp(
    String contactId,
    FollowUpKind kind,
    DateTime dueAt,
    String? note,
  ) async {
    final row = await api.insert('followups', {
      'contact_id': contactId,
      'kind': kind.name,
      'due_at': dueAt.toUtc().toIso8601String(),
      'note': note,
    });
    _followUps = [..._followUps, FollowUp.fromMap(row)];
    _changed();
  }

  Future<void> reschedule(FollowUp f, DateTime dueAt) async {
    final row = await api.update('followups', f.id, {
      'due_at': dueAt.toUtc().toIso8601String(),
    });
    _followUps = [
      for (final x in _followUps) x.id == f.id ? FollowUp.fromMap(row) : x,
    ];
    _changed();
  }

  Future<void> completeFollowUp(FollowUp f) async {
    await api.update('followups', f.id, {
      'done_at': DateTime.now().toUtc().toIso8601String(),
    });
    _followUps = _followUps.where((x) => x.id != f.id).toList();
    _changed();
  }

  /// Saves how a step with the customer went: result, comment, status and the
  /// next step. [activity] is the timeline entry when it is already recorded;
  /// [type] overrides what gets recorded when it is not.
  /// [followUp] is the reminder being ticked off, if that is how we got here.
  Future<void> finishStep(
    Contact contact,
    FollowUpKind kind, {
    ActivityType? type,
    Activity? activity,
    FollowUp? followUp,
    CallOutcome? outcome,
    String? comment,
    required Status status,
    DateTime? nextAt,
    FollowUpKind nextKind = FollowUpKind.call,
    String? nextNote,
  }) async {
    final due = followUpsOf(contact.id)
        .where((f) => f.kind == kind && daysFromToday(f.dueAt) <= 0)
        .toList();
    // Steps that are safe to repeat go first, so pressing save again after a
    // dropped connection does not record things twice.
    if (status != contact.status) {
      await saveContact(contact.id, {'status': status.name});
    }
    if (activity == null) {
      await log(
        contact.id,
        type ??
            switch (kind) {
              FollowUpKind.call => ActivityType.call,
              FollowUpKind.visit => ActivityType.visit,
              FollowUpKind.meeting => ActivityType.meeting,
              FollowUpKind.message => ActivityType.note,
            },
        outcome: outcome?.name,
        body:
            comment ??
            (type == null && kind == FollowUpKind.message
                ? 'اتبعتت رسالة'
                : null),
      );
    } else if (outcome != null || comment != null) {
      await updateActivity(
        activity.id,
        outcome: outcome?.name,
        body: comment ?? activity.body,
      );
    }
    if (nextAt != null) {
      await addFollowUp(contact.id, nextKind, nextAt, nextNote);
    }
    // An unanswered call with nothing new planned stays on today's list.
    final unreached =
        kind == FollowUpKind.call && outcome != CallOutcome.answered;
    final done = {if (!unreached || nextAt != null) ...due, ?followUp};
    for (final f in done) {
      await completeFollowUp(f);
    }
  }

  Future<void> saveAccount(String? id, Row values) async {
    final account = Account.fromMap(
      id == null
          ? await api.insert('accounts', values)
          : await api.update('accounts', id, values),
    );
    accounts = id == null
        ? [...accounts, account]
        : [for (final a in accounts) a.id == id ? account : a];
    _changed();
  }

  Future<void> deleteAccount(String id) async {
    await api.delete('accounts', id);
    accounts = accounts.where((a) => a.id != id).toList();
    _contacts = {
      for (final c in _contacts.values)
        c.id: c.accountId == id
            ? Contact.fromMap({...c.map, 'account_id': null})
            : c,
    };
    _changed();
  }

  void clear() {
    loaded = false;
    accounts = [];
    _contacts = {};
    _followUps = [];
    callsToday = 0;
    _changed();
  }
}
