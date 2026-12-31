import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../desk.dart';
import '../channels.dart';
import '../chats.dart';
import '../models.dart';
import '../platform/device.dart';
import '../text_utils.dart';
import '../meta_hub.dart';
import 'chat_view.dart';
import 'common.dart';
import 'quote_pages.dart';
import 'contact_form.dart';
import 'result_sheet.dart';
import 'today_tab.dart';
import '../wa_hub.dart';
import '../words.dart';
import 'old_chat.dart';
import 'tour.dart';

class ContactPage extends StatefulWidget {
  const ContactPage({super.key, required this.id, this.onClose, this.back});
  final String id;

  /// Set where this is a part of the window and not a page over it.
  final VoidCallback? onClose;

  /// Goes back to the list, where the window has no room for both.
  final VoidCallback? back;

  @override
  State<ContactPage> createState() => _ContactPageState();
}

class _ContactPageState extends State<ContactPage> {
  final _comment = TextEditingController();
  List<Activity>? _activities;
  bool _failed = false;

  /// Runs on open and again after every change in the store.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Scope.watch(context);
    _load();
  }

  int _request = 0;

  Future<void> _load() async {
    final request = ++_request;
    try {
      final list = await Scope.read(context).activities(widget.id);
      if (!mounted || request != _request) return;
      setState(() {
        _activities = list;
        _failed = false;
      });
    } catch (e) {
      debugPrint('$e');
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _addComment() async {
    final text = _comment.text.trim();
    if (text.isEmpty) return;
    final ok = await attempt(
      context,
      () => Scope.read(context).log(widget.id, ActivityType.note, body: text),
    );
    if (ok) _comment.clear();
  }

  Future<void> _delete(Contact c) async {
    if (!await confirm(
      context,
      tr(
        'تمسح ${c.shownName} وكل الكومنتات والمواعيد بتاعته؟ مش هترجع تاني.'
            '${c.hasChat ? '\nالشات نفسه مش هيتمسح، والعميل هيتحط في "مش عميل".' : ''}',
        "Delete ${c.shownName} with all their notes and follow-ups? You "
            "can't undo "
            "this.${c.hasChat ? '\nThe chat itself stays, and the customer moves to "Not a customer".' : ''}",
      ),
      tr('امسح', 'Delete'),
    )) {
      return;
    }
    if (!mounted) return;
    final leave = widget.onClose ?? Navigator.of(context).pop;
    if (await attempt(context, () => Scope.read(context).deleteContact(c.id))) {
      leave();
    }
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final c = crm.contact(widget.id);
    if (c == null) return const Scaffold();
    final link = chatsWith(
      Scope.hubOf(context),
      Scope.metaOf(context),
      c,
    ).firstOrNull;
    final hasChat = c.hasChat || link?.chat != null;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return DefaultTabController(
      length: 2,
      initialIndex: hasChat ? 0 : 1,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: widget.onClose == null,
          leading: widget.back == null
              ? null
              : BackButton(onPressed: widget.back),
          titleSpacing: widget.onClose == null || widget.back != null ? 0 : 20,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.shownName, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (c.phone != null && c.name != localPhone(c.phone!))
                Text(
                  localPhone(c.phone!),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          actions: [
            if (Channel.whatsapp.availableFor(c))
              IconButton(
                tooltip: tr('افتحه في الواتساب', 'Open in WhatsApp'),
                icon: Icon(
                  ActivityType.whatsapp.icon,
                  color: Channel.whatsapp.color,
                ),
                onPressed: () => attempt(
                  context,
                  () => Scope.launcherOf(context).message(
                    c,
                    Channel.whatsapp,
                    '',
                    crm.account(c.accountId)?.whatsApp ?? WhatsAppApp.any,
                  ),
                ),
              ),
            IconButton(
              tooltip: tr('تعديل', 'Edit'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(c),
            ),
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (link?.session is WaSession)
                  PopupMenuItem(
                    value: () => showOldChatSteps(context, c),
                    child: Text(tr('هات الشات القديم', 'Bring the old chat')),
                  ),
                if (c.hasChat)
                  PopupMenuItem(
                    value: () => _setIgnored(c),
                    child: Text(
                      c.status == Status.ignored
                          ? tr('رجّعه للعملاء', 'Move back to customers')
                          : tr('مش عميل', 'Not a customer'),
                    ),
                  ),
                PopupMenuItem(
                  value: () => attempt(
                    context,
                    () =>
                        crm.saveContact(c.id, {'no_broadcast': !c.noBroadcast}),
                  ),
                  child: Text(
                    c.noBroadcast
                        ? tr(
                            'رجّعه للرسايل الجماعية',
                            'Include in broadcasts again',
                          )
                        : tr('من غير رسايل جماعية', 'Leave out of broadcasts'),
                  ),
                ),
                PopupMenuItem(
                  value: () => _delete(c),
                  child: Text(tr('امسح', 'Delete')),
                ),
              ],
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, box) {
            final head = typing ? const <Widget>[] : _head(c, link, hasChat);
            final chat = ChatView(key: _chat, contact: c);
            if (onDesktop && box.maxWidth >= 760) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: Pointed(Spot.chat, child: chat)),
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: 350,
                    child: Column(
                      children: [
                        ...head,
                        Expanded(child: _details(c)),
                      ],
                    ),
                  ),
                ],
              );
            }
            return Column(
              children: [
                ...head,
                TabBar(
                  tabs: [
                    Tab(text: tr('الشات', 'Chat')),
                    Tab(text: tr('المتابعة', 'Follow-up')),
                  ],
                ),
                Expanded(
                  child: TourTabs(
                    child: TabBarView(children: [chat, _details(c)]),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  final _chat = GlobalKey();

  /// What is done most often, above the rest. A phone hides it while the
  /// keyboard is up, to give the chat the room.
  List<Widget> _head(Contact c, ChatLink? link, bool hasChat) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () =>
                  c.phone == null ? _edit(c) : callContact(context, c),
              icon: Icon(c.phone == null ? Icons.add : callIcon),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  c.phone == null ? tr('ضيف الرقم', 'Add number') : callLabel,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: () => showSheet<void>(
                context,
                ResultSheet(
                  contact: c,
                  kind: FollowUpKind.message,
                  type: hasChat
                      ? link?.session.typeOf(link.chatId) ?? ActivityType.note
                      : ActivityType.note,
                ),
              ),
              icon: const Icon(Icons.flag_outlined),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tr(
                    'قيّم: ${c.status.label}',
                    'Set status: ${c.status.label}',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    if (c.hasChat)
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(spacing: 6, children: ChannelBadge.of(context, c)),
        ),
      ),
    if (c.nameless)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: OutlinedButton.icon(
          onPressed: () => showSheet<void>(context, _NameSheet(contact: c)),
          icon: const Icon(Icons.person_add_alt),
          label: Text(tr('الاسم مش باين. سجله', 'No name yet. Add it')),
        ),
      ),
  ];

  void _edit(Contact c) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => ContactForm(contact: c)),
  );

  Future<void> _setIgnored(Contact c) async {
    final leave = widget.onClose ?? Navigator.of(context).pop;
    final ignore = c.status != Status.ignored;
    final ok = await attempt(
      context,
      () => Scope.read(context).saveContact(c.id, {
        'status': (ignore ? Status.ignored : Status.inbox).name,
      }),
    );
    if (ok && ignore) leave();
  }

  Widget _details(Contact c) {
    final crm = Scope.read(context);
    final account = crm.account(c.accountId);
    final followUps = crm.followUpsOf(c.id);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (c.subtitle.isNotEmpty) Text(c.subtitle),
        Text(
          c.lastContactAt == null
              ? tr('لسه متكلمتوش', 'No contact yet')
              : tr(
                  'آخر تواصل ${formatWhen(c.lastContactAt!)}',
                  'Last contact ${formatWhen(c.lastContactAt!)}',
                ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (account != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AccountBadge(account),
          ),
        if (Channel.values.any((ch) => ch.availableFor(c))) ...[
          SectionTitle(tr('ابعتله من بره', 'Message them outside the app')),
          Wrap(
            spacing: 8,
            children: [
              for (final ch in Channel.values)
                if (ch.availableFor(c))
                  IconButton.filled(
                    tooltip: ch.type.label,
                    style: IconButton.styleFrom(
                      backgroundColor: ch.color,
                      foregroundColor: Colors.white,
                    ),
                    icon: Icon(ch.type.icon),
                    onPressed: () => messageContact(context, c, ch),
                  ),
            ],
          ),
        ],
        Pointed(
          Spot.status,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(tr('الحالة', 'Status')),
              StatusPicker(
                value: c.status,
                onChanged: (s) {
                  if (s == c.status) return;
                  attempt(
                    context,
                    () => crm.saveContact(c.id, {'status': s.name}),
                  );
                },
              ),
            ],
          ),
        ),
        SectionTitle(tr('عروض الأسعار', 'Quotes')),
        for (final q in crm.quotesOf(c.id))
          QuoteTile(q, onTap: () => openQuote(context, q)),
        OutlinedButton.icon(
          onPressed: () => newQuote(context, contact: c),
          icon: const Icon(Icons.request_quote_outlined),
          label: Text(tr('عرض سعر جديد', 'New quote')),
        ),
        Pointed(
          Spot.next,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(tr('الخطوة الجاية', 'Next step')),
              for (final f in followUps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FollowUpCard(
                    followUp: f,
                    contact: c,
                    showContact: false,
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () =>
                    showSheet<void>(context, FollowUpSheet(contact: c)),
                icon: const Icon(Icons.add_alert_outlined),
                label: Text(tr('حدد معاد', 'Set a time')),
              ),
            ],
          ),
        ),
        ..._facts(c),
        SectionTitle(tr('السجل', 'History')),
        TextField(
          controller: _comment,
          minLines: 1,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: tr('اكتب كومنت', 'Write a note'),
            suffixIcon: IconButton(
              tooltip: tr('ضيف الكومنت', 'Add note'),
              icon: const Icon(Icons.send),
              onPressed: _addComment,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_failed)
          TextButton(
            onPressed: _load,
            child: Text(
              tr(
                'مقدرتش أجيب السجل. جرب تاني',
                "Couldn't load the history. Try again",
              ),
            ),
          )
        else if (_activities == null)
          const Center(child: CircularProgressIndicator())
        else
          for (final a in _activities!)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(a.type.icon),
              title: Text(a.title),
              subtitle: Text(
                [?a.shownBody, formatWhen(a.createdAt)].join('\n'),
              ),
            ),
      ],
    );
  }

  List<Widget> _facts(Contact c) {
    final rows = {
      tr('الرقم', 'Number'): c.phone == null ? null : '+${c.phone}',
      tr('الإيميل', 'Email'): c.text('email'),
      tr('الموقع', 'Website'): c.text('website'),
      tr('المدينة', 'City'): c.text('city'),
      tr('العنوان', 'Address'): c.text('address'),
      tr('جه منين', 'Where they came from'): switch (c.text('source')) {
        final source? => shown(source),
        _ => null,
      },
      tr('قيمة الصفقة', 'Deal value'): c.text('deal_value'),
      tr('عنه', 'About'): switch (c.text('about')) {
        final about? => shown(about),
        _ => null,
      },
    }..removeWhere((_, v) => v == null);
    return [
      if (rows.isNotEmpty) SectionTitle(tr('بياناته', 'Details')),
      for (final r in rows.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 100,
                child: Text(
                  r.key,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: SelectableText(
                  r.value!,
                  textDirection: r.key == tr('الرقم', 'Number')
                      ? TextDirection.ltr
                      : null,
                  textAlign: english ? TextAlign.left : TextAlign.right,
                ),
              ),
            ],
          ),
        ),
    ];
  }
}

/// The quick way to register someone WhatsApp only knows by number.
class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.contact});
  final Contact contact;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  final _name = TextEditingController();
  late final _job = TextEditingController(text: widget.contact.job);

  @override
  void dispose() {
    _name.dispose();
    _job.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final job = _job.text.trim();
    if (name.isEmpty) return;
    final navigator = Navigator.of(context);
    final ok = await attempt(
      context,
      () => Scope.read(context).saveContact(widget.contact.id, {
        'name': name,
        'job': job.isEmpty ? null : job,
      }),
    );
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr(
          'سجل ${widget.contact.shownName}',
          'History of ${widget.contact.shownName}',
        ),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(labelText: tr('الاسم', 'Name')),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _job,
        decoration: InputDecoration(
          labelText: tr('شغال في إيه (اختياري)', 'What they do (optional)'),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(onPressed: _save, child: Text(tr('حفظ', 'Save'))),
    ],
  );
}
