import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'billing.dart';
import 'assistant.dart';
import 'chats.dart';
import 'device_files.dart';
import 'leads.dart';
import 'models.dart';
import 'quotes.dart';
import 'reminders.dart';
import 'text_utils.dart';
import 'words.dart';

/// Everything on screen reads from here; every change goes through here.
class Crm extends ChangeNotifier {
  Crm(this.api, this.reminders, {DeviceFiles? files})
    : files = files ?? DeviceFiles();

  final Api api;
  final Reminders reminders;
  final DeviceFiles files;
  late final assistant = Assistant(api);

  bool loaded = false;
  int callsToday = 0;
  List<Account> accounts = [];
  Billing? billing;

  /// Without a plan only the first account's WhatsApp runs. The others stay,
  /// with their customers, for when the user subscribes again.
  bool get pro => billing?.pro ?? false;
  bool get canAddAccount => pro || accounts.isEmpty;
  bool isLive(String accountId) => pro || accounts.firstOrNull?.id == accountId;
  List<Template> templates = [];
  List<Knowledge> knowledge = [];
  List<Question> questions = [];

  /// What goes at the top of [quotes], once the user filled it in.
  Company? company;
  List<Quote> quotes = [];
  List<MetaPage> metaPages = [];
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

  /// Arrivals from the chats nobody looked at yet.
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
    final offered = (api.company(), api.quotes()).wait;
    // Awaited below; until then a failure of it is not lost, only waiting.
    offered.ignore();
    final (b, a, c, f, t, p, k, q, calls) = await (
      api.billing(),
      api.accounts(),
      api.contacts(),
      api.openFollowUps(),
      api.templates(),
      api.metaPages(),
      api.knowledge(),
      api.questions(),
      api.callsSince(dayOf(DateTime.now())),
    ).wait;
    billing = Billing.fromMap(b);
    accounts = a.map(Account.fromMap).toList();
    _contacts = {
      for (final row in c) row['id'] as String: Contact.fromMap(row),
    };
    _followUps = f.map(FollowUp.fromMap).toList();
    templates = t.map(Template.fromMap).toList();
    metaPages = p.map(MetaPage.fromMap).toList();
    knowledge = k.map(Knowledge.fromMap).toList();
    questions = q.map(Question.fromMap).toList();
    final (firm, offers) = await offered;
    company = firm == null ? null : Company.fromMap(firm);
    quotes = offers.map(Quote.fromMap).toList();
    callsToday = calls;
    loaded = true;
    _changed();
  }

  void _changed() {
    _followUps.sort((a, b) => a.dueAt.compareTo(b.dueAt));
    notifyListeners();
    remindAgain();
  }

  /// What is scheduled was written in the language of its time.
  void remindAgain() => reminders.sync(_followUps, _contacts).ignore();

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
  Future<void> importChats(String accountId, List<Chat> chats) =>
      _inTurn(() => _import(accountId, chats));

  Future<void> _import(String accountId, List<Chat> chats) async {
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
    final answered = <String>[];
    for (final chat in chats) {
      final phone = chat.phone;
      final known =
          byWaId[chat.id] ??
          (phone == null ? byTitle[chat.name] : byNumber[phone]);
      if (known != null) {
        if (chat.replied) answered.add(known.id);
        final free = known.accountId == null || known.accountId == accountId;
        final better =
            chat.name ??
            (known.name == Contact.noName && phone != null
                ? localPhone(phone)
                : null);
        final changes = {
          if (known.nameless && better != null && better != known.name)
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
        'name':
            chat.name ?? (phone == null ? Contact.noName : localPhone(phone)),
        'phone': phone,
        'account_id': accountId,
        'wa_id': chat.id,
        'source': sources.first,
        'status': Status.inbox.name,
        'replied': chat.replied,
        'created_at': chat.time.toUtc().toIso8601String(),
      });
    }
    await _addAll(fresh);
    await _markReplied(answered);
  }

  Future<void> _markReplied(List<String> ids) async {
    final news = {
      for (final id in ids)
        if (_contacts[id]?.map['replied'] != true) id,
    };
    if (news.isEmpty) return;
    await api.markReplied(news.toList());
    _contacts = {
      for (final MapEntry(:key, :value) in _contacts.entries)
        key: news.contains(key)
            ? Contact.fromMap({...value.map, 'replied': true})
            : value,
    };
    _changed();
  }

  Future<void> _addAll(List<Row> fresh) async {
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

  /// Whoever is in a picture or a PDF, for the user to check.
  Future<List<Lead>> findLeads(String mime, Uint8List bytes) async {
    final answer = await api.assistant({
      'action': 'leads',
      'mime': mime,
      'data': base64Encode(bytes),
    });
    return [
      for (final m in (answer['leads'] as List).cast<Row>())
        Lead(
          name: m['name'] as String,
          phone: m['phone'] as String,
          extra: {
            for (final k in ['company', 'job', 'city', 'about'])
              if (m[k] case final String v when v.isNotEmpty) k: v,
          },
        )..unclear = m['sure'] != true,
    ];
  }

  /// Returns how many were new; a number that is already here stays as it is.
  Future<int> addLeads(
    List<Lead> leads, {
    String? accountId,
    String? source,
  }) async {
    var count = 0;
    await _inTurn(() async {
      // Another phone may have added some of them meanwhile.
      await _load();
      final numbers = {for (final c in _contacts.values) ?c.phone};
      final fresh = <Row>[
        for (final l in leads)
          if (l.phone case final phone? when numbers.add(phone))
            {
              'name': l.name.isEmpty ? localPhone(phone) : l.name,
              'phone': phone,
              for (final k in ['company', 'job', 'email', 'city', 'address'])
                k: l.extra[k],
              'about': switch ([
                ?l.extra['about'],
                for (final p in l.others) 'رقم تاني: ${localPhone(p)}',
              ].join('\n')) {
                '' => null,
                final about => about,
              },
              'account_id': accountId,
              'source': source,
              'status': Status.lead.name,
            },
      ];
      await _addAll(fresh);
      count = fresh.length;
    });
    return count;
  }

  /// The same for the chats of a Page.
  Future<void> importMetaChats(MetaPage page, List<Chat> chats) =>
      _inTurn(() async {
        if (!loaded || metaPages.every((p) => p.id != page.id || !p.active)) {
          return;
        }
        final known = {
          for (final c in _contacts.values)
            if (c.metaPage == page.id) c.metaId: c,
        };
        final byInstagram = {
          for (final c in _contacts.values)
            if (c.metaId == null) ?c.instagram?.toLowerCase(): c,
        };
        final fresh = <Row>[];
        final answered = <String>[];
        for (final chat in chats) {
          final link = {'meta_id': chat.id, 'meta_page': page.id};
          if (known[chat.id] case final c?) {
            if (chat.replied) answered.add(c.id);
            if (c.nameless && chat.name != null && c.phone == null) {
              await saveContact(c.id, {'name': chat.name});
            }
          } else if (byInstagram.remove(chat.username?.toLowerCase())
              case final c?) {
            if (chat.replied) answered.add(c.id);
            await saveContact(c.id, link);
          } else {
            final instagram = chat.id.startsWith('instagram:');
            fresh.add({
              ...link,
              'name': chat.name ?? Contact.noMetaName,
              'instagram': chat.username,
              'account_id': page.accountId,
              'source': instagram ? 'انستجرام' : 'ماسنجر',
              'status': Status.inbox.name,
              'replied': chat.replied,
              'created_at': chat.time.toUtc().toIso8601String(),
            });
          }
        }
        await _addAll(fresh);
        await _markReplied(answered);
      });

  Future<void> loadMetaPages() async {
    metaPages = (await api.metaPages()).map(MetaPage.fromMap).toList();
    notifyListeners();
  }

  /// Which account the customers of [page] belong to, those already here too.
  Future<void> setPageAccount(MetaPage page, String? accountId) async {
    await api.updateMetaPage(page.id, {'account_id': accountId});
    await loadMetaPages();
    for (final c in contacts) {
      if (c.metaPage == page.id && c.accountId == page.accountId) {
        if (c.waId == null) await saveContact(c.id, {'account_id': accountId});
      }
    }
  }

  Future<void> setPageActive(MetaPage page, bool active) async {
    await api.updateMetaPage(page.id, {'active': active});
    await loadMetaPages();
  }

  /// Takes its turn, so an import that is still running cannot undo it.
  Future<int> removeUntouched(MetaPage page) async {
    var count = 0;
    await _inTurn(() async {
      count = await api.removeUntouched(page.id);
      await _load();
    });
    return count;
  }

  /// The new customers of [page] nobody worked on, as far as is known here.
  int untouchedOf(MetaPage page) {
    final planned = {for (final f in _followUps) f.contactId};
    return _contacts.values
        .where(
          (c) =>
              c.metaPage == page.id &&
              c.status == Status.inbox &&
              c.lastContactAt == null &&
              c.phone == null &&
              c.waId == null &&
              !planned.contains(c.id),
        )
        .length;
  }

  /// The customers stay; only the chats stop coming.
  Future<void> unlinkPage(MetaPage page) async {
    await api.deleteMetaPage(page.id);
    metaPages = metaPages.where((p) => p.id != page.id).toList();
    notifyListeners();
  }

  /// A deleted customer who came from a chat leaves a bare "not a customer" row behind:
  /// the chat still exists and would bring them right back.
  Future<void> deleteContact(String id) async {
    final old = _contacts[id];
    await api.delete('contacts', id);
    _contacts = {..._contacts}..remove(id);
    if (old?.hasChat ?? false) {
      final row = await api.insert('contacts', {
        for (final k in [
          'name',
          'phone',
          'account_id',
          'wa_id',
          'meta_id',
          'meta_page',
          'instagram',
        ])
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
    String? note, {
    List<String>? templateIds,
  }) async {
    final row = await api.insert('followups', {
      'contact_id': contactId,
      'kind': kind.name,
      'due_at': dueAt.toUtc().toIso8601String(),
      'note': note,
      if (templateIds != null) ...{
        'template_ids': templateIds,
        'send_state': SendState.waiting.name,
      },
    });
    _followUps = [..._followUps, FollowUp.fromMap(row)];
    _changed();
  }

  Future<void> reschedule(FollowUp f, DateTime dueAt) async {
    await _updateFollowUp(f, {
      'due_at': dueAt.toUtc().toIso8601String(),
      if (f.send != null) ...{
        'send_state': SendState.waiting.name,
        'send_note': null,
      },
    });
  }

  Future<void> _updateFollowUp(FollowUp f, Row values) async {
    final row = await api.update('followups', f.id, values);
    _followUps = [
      for (final x in _followUps) x.id == f.id ? FollowUp.fromMap(row) : x,
    ];
    _changed();
  }

  /// Takes an automatic follow-up before sending it. False when another phone
  /// has it, or it was cancelled there.
  Future<bool> claimAuto(FollowUp f) => api.claimFollowUp(f.id);

  Future<void> autoFailed(FollowUp f, String why) async {
    await _updateFollowUp(f, {
      'send_state': SendState.failed.name,
      'send_note': why,
    });
    if (_contacts[f.contactId] case final c?) {
      await reminders.tell(
        c,
        tr(
          'المتابعة التلقائية لـ ${c.shownName} وقفت',
          'The automatic follow-up with ${c.shownName} was stopped',
        ),
        shown(why),
      );
    }
  }

  Future<void> autoSent(FollowUp f, String what) async {
    await api.update('followups', f.id, {
      'send_state': SendState.sent.name,
      'done_at': DateTime.now().toUtc().toIso8601String(),
    });
    _followUps = _followUps.where((x) => x.id != f.id).toList();
    _changed();
    await log(
      f.contactId,
      ActivityType.whatsapp,
      body: 'متابعة تلقائية: $what',
    );
    if (_contacts[f.contactId] case final c?) {
      await reminders.tell(
        c,
        tr(
          'اتبعتت المتابعة لـ ${c.shownName}',
          'Follow-up sent to ${c.shownName}',
        ),
        what,
      );
    }
  }

  Future<void> completeFollowUp(FollowUp f) async {
    await api.update('followups', f.id, {
      'done_at': DateTime.now().toUtc().toIso8601String(),
    });
    _followUps = _followUps.where((x) => x.id != f.id).toList();
    _changed();
  }

  /// It was not meant to be. One that may be going out this minute is closed
  /// instead, so that what was sent is still written down.
  Future<void> deleteFollowUp(FollowUp f) async {
    if (f.send == SendState.sending) return completeFollowUp(f);
    await api.delete('followups', f.id);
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
    List<String>? nextTemplates,
  }) async {
    // One that sends itself later today is not done by writing now.
    final due = followUpsOf(contact.id)
        .where(
          (f) =>
              f.kind == kind && f.send == null && daysFromToday(f.dueAt) <= 0,
        )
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
      await addFollowUp(
        contact.id,
        nextKind,
        nextAt,
        nextNote,
        templateIds: nextTemplates,
      );
    }
    // An unanswered call with nothing new planned stays on today's list.
    final unreached =
        kind == FollowUpKind.call && outcome != CallOutcome.answered;
    final done = {if (!unreached || nextAt != null) ...due, ?followUp};
    for (final f in done) {
      await completeFollowUp(f);
    }
  }

  Future<void> loadBilling() async {
    billing = Billing.fromMap(await api.billing());
    _changed();
  }

  /// The first account comes with it, so linking WhatsApp is the next step.
  Future<void> saveProfile(String business, String sector) async {
    if (accounts.isEmpty) {
      await saveAccount(null, {
        'name': business,
        'color': 0xFF2447D8,
        'whatsapp_app': WhatsAppApp.any.name,
      });
    }
    await api.saveProfile({'business': business, 'sector': sector});
    await loadBilling();
  }

  Future<void> reportPayment(Plan plan, String sender, String reference) async {
    await api.addPayment({
      'plan': plan.name,
      'sender': sender,
      'reference': reference,
    });
    await loadBilling();
  }

  Future<void> deleteMe() async {
    final files = [
      for (final t in templates) ...t.files.map((f) => f.path),
      ?company?.logo,
    ];
    await loadBilling();
    if (billing!.renews) throw ChatFailure(stillRenewing);
    final cloud = files.where((f) => !DeviceFiles.has(f)).toList();
    if (cloud.isNotEmpty) await api.removeFiles(cloud);
    await api.deleteMe();
    _remove(files.where(DeviceFiles.has));
  }

  static String get stillRenewing => tr(
    'اشتراكك لسه شغال وهيفضل يتخصم. الغيه الأول من صفحة الاشتراك، '
        'وبعدها امسح الحساب',
    'Your subscription is still active and will keep charging you. '
        'Cancel it from the subscription page first, then delete the '
        'account',
  );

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

  /// Creates the template when [old] is null. New files are kept first and
  /// dropped ones go away last, so a failure never leaves a file missing.
  Future<void> saveTemplate(
    Template? old, {
    required String title,
    required String? body,
    required List<TemplateFile> keep,
    required List<({String name, String mime, Uint8List bytes})> add,
  }) async {
    final uploaded = <TemplateFile>[];
    late final Template saved;
    try {
      for (final f in add) {
        final path = await files.save(f.name, f.bytes);
        uploaded.add(TemplateFile(path, f.name, f.mime));
      }
      final values = {
        'title': title,
        'body': body,
        'files': [
          for (final f in [...keep, ...uploaded]) f.toMap(),
        ],
      };
      saved = Template.fromMap(
        old == null
            ? await api.insert('templates', values)
            : await api.update('templates', old.id, values),
      );
    } catch (_) {
      _removeFiles(uploaded);
      rethrow;
    }
    templates = old == null
        ? [...templates, saved]
        : [for (final t in templates) t.id == old.id ? saved : t];
    notifyListeners();
    if (old != null) {
      _removeFiles([
        for (final f in old.files)
          if (!keep.contains(f)) f,
      ]);
    }
  }

  Future<void> deleteTemplate(Template t) async {
    await api.delete('templates', t.id);
    templates = templates.where((x) => x.id != t.id).toList();
    notifyListeners();
    _removeFiles(t.files);
  }

  /// Creates it when [old] is null.
  Future<void> saveKnowledge(Knowledge? old, String title, String body) async {
    final values = {'title': title, 'body': body};
    final saved = Knowledge.fromMap(
      old == null
          ? await api.insert('knowledge', values)
          : await api.update('knowledge', old.id, values),
    );
    knowledge = old == null
        ? [...knowledge, saved]
        : [for (final k in knowledge) k.id == old.id ? saved : k];
    notifyListeners();
  }

  Future<void> deleteKnowledge(Knowledge k) async {
    await api.delete('knowledge', k.id);
    knowledge = knowledge.where((x) => x.id != k.id).toList();
    notifyListeners();
  }

  /// Keeps what the assistant gathered, for the user to go through.
  Future<void> addQuestions(List<Row> found) async {
    if (found.isEmpty) return;
    final rows = await api.insertAll('questions', [
      for (final q in found)
        {'question': q['question'], 'answer': q['answer'], 'approved': false},
    ]);
    questions = [...questions, ...rows.map(Question.fromMap)];
    notifyListeners();
  }

  /// Approves it as well. Creates it when [old] is null.
  Future<void> saveQuestion(
    Question? old,
    String question,
    String answer,
  ) async {
    final values = {'question': question, 'answer': answer, 'approved': true};
    final saved = Question.fromMap(
      old == null
          ? await api.insert('questions', values)
          : await api.update('questions', old.id, values),
    );
    questions = old == null
        ? [...questions, saved]
        : [for (final q in questions) q.id == old.id ? saved : q];
    notifyListeners();
  }

  Future<void> approveQuestions(List<Question> list) async {
    await api.approveQuestions([for (final q in list) q.id]);
    questions = (await api.questions()).map(Question.fromMap).toList();
    notifyListeners();
  }

  Future<void> deleteQuestion(Question q) async {
    await api.delete('questions', q.id);
    questions = questions.where((x) => x.id != q.id).toList();
    notifyListeners();
  }

  List<Quote> quotesOf(String contactId) =>
      quotes.where((q) => q.contactId == contactId).toList();

  /// The new logo is kept first and the old one goes away last.
  Future<void> saveCompany(
    Row values,
    ({String name, String mime, Uint8List bytes})? logo,
  ) async {
    final old = company;
    final path = logo == null ? null : await files.save(logo.name, logo.bytes);
    try {
      final row = {...values, 'logo': ?path};
      company = Company.fromMap(
        old == null
            ? await api.insert('companies', row)
            : await api.update('companies', old.id, row),
      );
    } catch (_) {
      if (path != null) _remove([path]);
      rethrow;
    }
    if (logo != null) {
      _logo = (path!, logo.bytes);
      if (old?.logo case final before?) _remove([before]);
    }
    notifyListeners();
  }

  /// By its path, so a changed one is read again.
  (String, Uint8List)? _logo;

  /// Null as well when it was put in on another phone.
  Future<Uint8List?> logo() async {
    final path = company?.logo;
    if (path == null) return null;
    if (_logo case (final p, final bytes) when p == path) return bytes;
    if (DeviceFiles.has(path)) {
      final bytes = await files.read(path);
      if (bytes != null) _logo = (path, bytes);
      return bytes;
    }
    final bytes = await api.download(path);
    _logo = (path, bytes);
    _bringLogo(path, bytes).catchError((Object e) => debugPrint('Logo: $e'));
    return bytes;
  }

  /// One from before logos stayed on the phone. It leaves the server only
  /// once the phone has it and the company points at that.
  Future<void> _bringLogo(String from, Uint8List bytes) async {
    final id = company!.id;
    final to = await files.save(from, bytes);
    if (company?.logo != from) return _remove([to]);
    final row = await api.update('companies', id, {'logo': to});
    if (company?.id == id) {
      company = Company.fromMap(row);
      _logo = (to, bytes);
    }
    _remove([from]);
  }

  /// Creates it, with the next number, when [old] is null.
  Future<Quote> saveQuote(Quote? old, Row values) async {
    final saved = Quote.fromMap(
      old == null
          ? await api.insert('quotes', values)
          : await api.update('quotes', old.id, values),
    );
    quotes = old == null
        ? [saved, ...quotes]
        : [for (final q in quotes) q.id == old.id ? saved : q];
    notifyListeners();
    return saved;
  }

  Future<void> deleteQuote(Quote q) async {
    await api.delete('quotes', q.id);
    quotes = quotes.where((x) => x.id != q.id).toList();
    notifyListeners();
  }

  /// The text in a file, which waits in the storage only while it is read.
  Future<String> readFile(String name, String mime, Uint8List bytes) async {
    final path = await api.upload(name, mime, bytes);
    try {
      final answer = await api.assistant({
        'action': 'read',
        'path': path,
        'mime': mime,
      });
      return answer['text'] as String;
    } finally {
      api.removeFiles([path]).ignore();
    }
  }

  /// Nothing points at these any more; one left behind does no harm.
  void _removeFiles(List<TemplateFile> files) {
    _remove(files.map((f) => f.path));
  }

  void _remove(Iterable<String> paths) {
    void failed(Object e) => debugPrint('$e');
    for (final p in paths.where(DeviceFiles.has)) {
      files.remove(p).catchError(failed);
    }
    // From before files stayed on the phone.
    final cloud = paths.where((p) => !DeviceFiles.has(p)).toList();
    if (cloud.isNotEmpty) api.removeFiles(cloud).catchError(failed);
  }

  final _downloaded = <String, Uint8List>{};

  /// The last few stay in memory: the same price list goes out all day.
  Future<Uint8List> templateFile(TemplateFile f) async {
    final bytes =
        _downloaded.remove(f.path) ??
        (DeviceFiles.has(f.path)
            ? await files.read(f.path)
            : await api.download(f.path));
    if (bytes == null) throw FileElsewhere(f.name);
    _downloaded[f.path] = bytes;
    if (_downloaded.length > 5) _downloaded.remove(_downloaded.keys.first);
    return bytes;
  }

  void clear() {
    loaded = false;
    billing = null;
    accounts = [];
    templates = [];
    metaPages = [];
    knowledge = [];
    questions = [];
    company = null;
    quotes = [];
    _logo = null;
    assistant.clear();
    _downloaded.clear();
    _contacts = {};
    _followUps = [];
    callsToday = 0;
    _changed();
  }
}
