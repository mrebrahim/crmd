import 'package:material_ui/material_ui.dart';

import 'text_utils.dart';

enum Status {
  /// Arrived from a chat by itself; nobody looked at it yet.
  inbox('جديد', Color(0xFF0E7490)),
  lead('Lead', Color(0xFF2563EB)),
  qualified('Qualified', Color(0xFFB7860B)),
  negotiation('Negotiation', Color(0xFFEA580C)),
  meeting('Meeting', Color(0xFF7C3AED)),
  closed('Closed', Color(0xFF15803D)),
  lost('Lost', Color(0xFFDC2626)),

  /// Not a customer. Kept so that the chat does not add it again.
  ignored('مش عميل', Color(0xFF6B7280));

  const Status(this.label, this.color);
  final String label;
  final Color color;

  /// What the user can rate a customer as.
  static const ratings = [lead, qualified, negotiation, meeting, closed, lost];

  bool get isOpen => switch (this) {
    lead || qualified || negotiation || meeting => true,
    _ => false,
  };
}

/// A planned next step with a customer.
enum FollowUpKind {
  call('مكالمة', 'اتصل بـ', Icons.call),
  message('رسالة', 'ابعت رسالة لـ', Icons.chat),
  visit('زيارة', 'زور', Icons.directions_walk),
  meeting('ميتنج', 'ميتنج مع', Icons.groups);

  const FollowUpKind(this.label, this.verb, this.icon);
  final String label;
  final String verb;
  final IconData icon;
}

enum ActivityType {
  call('مكالمة', Icons.call),
  whatsapp('واتساب', Icons.chat),
  messenger('ماسنجر', Icons.forum),
  instagram('انستجرام', Icons.camera_alt),
  tiktok('تيك توك', Icons.music_note),
  visit('زيارة', Icons.directions_walk),
  meeting('ميتنج', Icons.groups),
  note('كومنت', Icons.notes),
  status('تغيير الحالة', Icons.flag);

  const ActivityType(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum CallOutcome {
  answered('رد'),
  noAnswer('مردش'),
  busy('مشغول'),
  off('مقفول'),
  wrongNumber('رقم غلط');

  const CallOutcome(this.label);
  final String label;
}

/// Which WhatsApp app a sales line lives in.
enum WhatsAppApp {
  any('حسب الموبايل'),
  personal('واتساب العادي'),
  business('واتساب بيزنس');

  const WhatsAppApp(this.label);
  final String label;
}

const sources = [
  'واتساب',
  'ماسنجر',
  'انستجرام',
  'تيك توك',
  'فيسبوك',
  'جوجل',
  'زيارة ميدانية',
  'ترشيح',
  'تاني',
];

DateTime? _date(Object? v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();

/// One line of business (courses, services, ...), each with its own WhatsApp.
class Account {
  Account.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      name = m['name'] as String,
      color = Color(m['color'] as int),
      whatsApp = WhatsAppApp.values.byName(m['whatsapp_app'] as String);

  final String id;
  final String name;
  final Color color;
  final WhatsAppApp whatsApp;
}

/// A linked Facebook Page, with the Instagram that belongs to it.
class MetaPage {
  MetaPage.fromMap(Map<String, dynamic> m)
    : id = m['page_id'] as String,
      name = m['name'] as String,
      instagram = m['instagram'] as String?,
      accountId = m['account_id'] as String?,
      active = m['active'] as bool;

  final String id;
  final String name;
  final String? instagram;

  /// Whether its chats come in; a token reaches Pages nobody asked for.
  final bool active;
  final String? accountId;
}

class Contact {
  Contact.fromMap(this.map)
    : id = map['id'] as String,
      name = map['name'] as String,
      status = Status.values.byName(map['status'] as String),
      lastContactAt = _date(map['last_contact_at']),
      createdAt = _date(map['created_at'])!;

  final Map<String, dynamic> map;
  final String id;
  final String name;
  final Status status;
  final DateTime? lastContactAt;
  final DateTime createdAt;

  static const noName = 'عميل واتساب';
  static const noMetaName = 'عميل من ميتا';

  /// Listed under a stand-in, because the chat did not say the name.
  bool get nameless =>
      name == noName ||
      name == noMetaName ||
      (phone != null && name == localPhone(phone!));

  String? text(String field) => map[field]?.toString();
  String? get accountId => text('account_id');
  String? get phone => text('phone');
  String? get job => text('job');
  String? get company => text('company');
  String? get messenger => text('messenger');
  String? get instagram => text('instagram');
  String? get tiktok => text('tiktok');

  /// Somebody already talked to them, from here or from the chat itself.
  bool get contacted => map['replied'] == true || lastContactAt != null;

  /// Asked not to get messages that go to many.
  bool get noBroadcast => map['no_broadcast'] == true;

  String? get waName => text('wa_name');

  /// The WhatsApp chat of this customer, in the account's own WhatsApp.
  String? get waId => text('wa_id');

  /// "messenger:123" or "instagram:123": who this is to the Page [metaPage].
  String? get metaId => text('meta_id');
  String? get metaPage => text('meta_page');

  /// Came from a chat, which would bring them back if they were deleted.
  bool get hasChat => waId != null || metaId != null;

  String get subtitle => [?job, ?company].join(' · ');
}

class Activity {
  Activity.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      type = ActivityType.values.byName(m['type'] as String),
      outcome = m['outcome'] as String?,
      body = m['body'] as String?,
      createdAt = _date(m['created_at'])!;

  final String id;
  final ActivityType type;
  final String? outcome;
  final String? body;
  final DateTime createdAt;

  String get title => switch (type) {
    ActivityType.status =>
      'الحالة بقت ${Status.values.asNameMap()[outcome]?.label ?? outcome}',
    ActivityType.call when outcome != null =>
      'مكالمة · ${CallOutcome.values.asNameMap()[outcome]?.label ?? outcome}',
    _ => type.label,
  };
}

class TemplateFile {
  const TemplateFile(this.path, this.name, this.mime);
  TemplateFile.fromMap(Map<String, dynamic> m)
    : this(m['path'] as String, m['name'] as String, m['mime'] as String);

  /// Where the storage keeps it.
  final String path;
  final String name;
  final String mime;

  Map<String, dynamic> toMap() => {'path': path, 'name': name, 'mime': mime};
}

/// A ready-made message.
class Template {
  Template.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      title = m['title'] as String,
      body = m['body'] as String?,
      files = [
        for (final f in m['files'] as List)
          TemplateFile.fromMap(f as Map<String, dynamic>),
      ];

  final String id;
  final String title;
  final String? body;
  final List<TemplateFile> files;
}

/// Something the assistant may tell customers.
class Knowledge {
  Knowledge.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      title = m['title'] as String,
      body = m['body'] as String;

  final String id;
  final String title;
  final String body;
}

/// Something customers ask. The assistant uses it once it is approved.
class Question {
  Question.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      question = m['question'] as String,
      answer = m['answer'] as String,
      approved = m['approved'] == true;

  final String id;
  final String question;

  /// Empty until somebody answers it.
  final String answer;
  final bool approved;
}

class FollowUp {
  FollowUp.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      contactId = m['contact_id'] as String,
      kind = FollowUpKind.values.byName(m['kind'] as String),
      dueAt = _date(m['due_at'])!,
      note = m['note'] as String?,
      templateIds = [...?(m['template_ids'] as List?)?.cast<String>()],
      send = switch (m['send_state']) {
        final String s => SendState.values.byName(s),
        _ => null,
      },
      sendNote = m['send_note'] as String?;

  final String id;
  final String contactId;
  final FollowUpKind kind;
  final DateTime dueAt;
  final String? note;

  /// The ready-made messages that go out by themselves when it is due.
  final List<String> templateIds;

  /// Null when it only reminds.
  final SendState? send;

  /// Why it did not go out.
  final String? sendNote;
}

enum SendState { waiting, sending, sent, failed }

enum TargetState {
  waiting('مستني'),
  sent('اتبعتت'),
  failed('مش مؤكدة'),
  skipped('اتساب');

  const TargetState(this.label);
  final String label;
}

/// One customer of a [Broadcast], with the code only they get.
class Target {
  Target.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      contactId = m['contact_id'] as String,
      code = m['code'] as String,
      state = TargetState.values.byName(m['state'] as String),
      at = _date(m['at']);

  final String id;
  final String contactId;
  final String code;
  TargetState state;
  DateTime? at;
}

/// One message on its way to many customers.
class Broadcast {
  Broadcast.fromMap(Map<String, dynamic> m)
    : id = m['id'] as String,
      body = m['body'] as String,
      everySeconds = m['every_seconds'] as int,
      daily = m['daily'] as int,
      targets = [
        for (final t in m['broadcast_targets'] as List)
          Target.fromMap(t as Map<String, dynamic>),
      ];

  final String id;
  final String body;
  final int everySeconds;
  final int daily;
  final List<Target> targets;

  int count(TargetState s) => targets.where((t) => t.state == s).length;
}
