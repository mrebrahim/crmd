import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../channels.dart';
import '../models.dart';
import '../text_utils.dart';
import 'common.dart';
import 'contact_form.dart';
import 'result_sheet.dart';
import 'today_tab.dart';

class ContactPage extends StatefulWidget {
  const ContactPage({super.key, required this.id});
  final String id;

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
      'تمسح ${c.name} وكل الكومنتات والمواعيد بتاعته؟ مش هترجع تاني.',
      'امسح',
    )) {
      return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => Scope.read(context).deleteContact(c.id))) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final c = crm.contact(widget.id);
    if (c == null) return const Scaffold();
    final account = crm.account(c.accountId);
    final followUps = crm.followUpsOf(c.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(c.name),
        actions: [
          IconButton(
            tooltip: 'تعديل',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => ContactForm(contact: c)),
            ),
          ),
          IconButton(
            tooltip: 'مسح',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(c),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (c.subtitle.isNotEmpty) Text(c.subtitle),
          Text(
            c.lastContactAt == null
                ? 'لسه متكلمتوش'
                : 'آخر تواصل ${formatWhen(c.lastContactAt!)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (account != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AccountBadge(account),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (c.phone != null)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => callContact(context, c),
                    icon: const Icon(Icons.call),
                    label: const Text('اتصل'),
                  ),
                ),
              for (final ch in Channel.values)
                if (ch.availableFor(c))
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: IconButton.filled(
                      tooltip: ch.type.label,
                      style: IconButton.styleFrom(
                        backgroundColor: ch.color,
                        foregroundColor: Colors.white,
                      ),
                      icon: Icon(ch.type.icon),
                      onPressed: () => messageContact(context, c, ch),
                    ),
                  ),
            ],
          ),
          const SectionTitle('الحالة'),
          StatusPicker(
            value: c.status,
            onChanged: (s) {
              if (s == c.status) return;
              attempt(context, () => crm.saveContact(c.id, {'status': s.name}));
            },
          ),
          const SectionTitle('الخطوة الجاية'),
          for (final f in followUps)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FollowUpCard(followUp: f, contact: c, showContact: false),
            ),
          OutlinedButton.icon(
            onPressed: () =>
                showSheet<void>(context, FollowUpSheet(contact: c)),
            icon: const Icon(Icons.add_alert_outlined),
            label: const Text('حدد معاد'),
          ),
          ..._details(c),
          const SectionTitle('السجل'),
          TextField(
            controller: _comment,
            minLines: 1,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: 'اكتب كومنت',
              suffixIcon: IconButton(
                tooltip: 'ضيف الكومنت',
                icon: const Icon(Icons.send),
                onPressed: _addComment,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_failed)
            TextButton(
              onPressed: _load,
              child: const Text('مقدرتش أجيب السجل. جرب تاني'),
            )
          else if (_activities == null)
            const Center(child: CircularProgressIndicator())
          else
            for (final a in _activities!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(a.type.icon),
                title: Text(a.title),
                subtitle: Text([?a.body, formatWhen(a.createdAt)].join('\n')),
              ),
        ],
      ),
    );
  }

  List<Widget> _details(Contact c) {
    final rows = {
      'الرقم': c.phone == null ? null : '+${c.phone}',
      'الإيميل': c.text('email'),
      'الموقع': c.text('website'),
      'المدينة': c.text('city'),
      'العنوان': c.text('address'),
      'جه منين': c.text('source'),
      'قيمة الصفقة': c.text('deal_value'),
      'عنه': c.text('about'),
    }..removeWhere((_, v) => v == null);
    return [
      if (rows.isNotEmpty) const SectionTitle('بياناته'),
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
                  textDirection: r.key == 'الرقم' ? TextDirection.ltr : null,
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
