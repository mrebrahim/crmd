import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../broadcaster.dart';
import '../channels.dart';
import '../models.dart';
import '../words.dart';
import 'by_hand_page.dart';
import 'common.dart';
import 'templates.dart';

/// One message to many customers: choosing them, then following it.
class BroadcastPage extends StatefulWidget {
  const BroadcastPage({super.key});

  @override
  State<BroadcastPage> createState() => _BroadcastPageState();
}

class _BroadcastPageState extends State<BroadcastPage> {
  static const _most = 500;

  late final Broadcaster _broadcaster = Scope.broadcasterOf(context);
  final _body = TextEditingController();
  final _statuses = <Status>{};

  /// Everybody, when null.
  Channel? _channel;
  final _left = <String>{};
  int _every = 60;
  int _daily = 50;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_broadcaster.loaded) _load();
    });
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      await _broadcaster.load();
    } catch (e) {
      debugPrint('$e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _insert(String slot) {
    final at = _body.selection.isValid
        ? _body.selection.start
        : _body.text.length;
    _body.value = TextEditingValue(
      text: _body.text.replaceRange(at, at, slot),
      selection: TextSelection.collapsed(offset: at + slot.length),
    );
  }

  Future<void> _template() async {
    final choice = await showSheet<TemplateChoice>(
      context,
      const TemplateSheet(textOnly: true),
    );
    if (choice != null) _body.text = choice.template.body!;
  }

  /// The places for the name and the code are always kept in their Arabic form,
  /// the only one that older copies on other devices fill in.
  String get _message => _body.text
      .trim()
      .replaceAll('{name}', nameSlot)
      .replaceAll('{code}', codeSlot);

  Future<void> _start(List<Contact> to) async {
    final body = _message;
    if (to.isEmpty) {
      return toast(context, tr('اختار تبعت لمين', 'Choose who to send it to'));
    }
    if (to.length > _most) {
      return toast(
        context,
        tr(
          'أقصى عدد في المرة $_most. اختار أقل',
          'You can send to $_most at a time. Choose fewer',
        ),
      );
    }
    if (body.isEmpty) {
      return toast(context, tr('اكتب الرسالة', 'Write the message'));
    }
    if (!await confirm(
      context,
      tr(
        'هتتبعت لـ ${to.length} عميل، أولهم هتوصله كده:\n\n'
            '${fillIn(body, to.first, '12345')}\n\n'
            '${to.any((c) => _broadcaster.channelOf(c) == Channel.whatsapp) ? 'واتساب بتمنع الإرسال الجماعي من الأرقام العادية، والفاصل '
                      'بيقلل خطر قفل الرقم بس مش بيمنعه.' : 'اللي يفوت على آخر رسالة منه يوم قبل ما ييجي دوره مش هتتبعتله.'}',
        'This will be sent to ${many(to.length, 'customer')}. The '
            'first one will get:\n\n'
            '${fillIn(body, to.first, '12345')}\n\n'
            '${to.any((c) => _broadcaster.channelOf(c) == Channel.whatsapp) ? "WhatsApp doesn't allow bulk sending from regular numbers. The gap between messages lowers the risk of your number being blocked, but doesn't remove it." : "Anyone whose last message is over a day old when their turn comes won't get it."}',
      ),
      tr('ابدأ', 'Start'),
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    await attempt(
      context,
      () => _broadcaster.create(
        to: to,
        body: body,
        everySeconds: _every,
        daily: _daily,
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _end(Broadcast b) async {
    final waiting = b.count(TargetState.waiting);
    if (waiting > 0 &&
        !await confirm(
          context,
          tr(
            'تلغي الباقي؟ $waiting عميل مش هتوصلهم الرسالة.',
            "Cancel the rest? ${many(waiting, 'customer')} won't get the message.",
          ),
          tr('الغي الباقي', 'Cancel the rest'),
        )) {
      return;
    }
    if (mounted) await attempt(context, _broadcaster.end);
  }

  @override
  Widget build(BuildContext context) {
    Scope.watch(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('رسالة جماعية', 'Broadcast'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([_broadcaster, Scope.hubOf(context)]),
        builder: (context, _) => switch (_broadcaster.current) {
          final b? => _progress(b),
          _ when _broadcaster.loaded => _form(),
          _ => Center(
            child: _failed
                ? EmptyState(
                    Icons.cloud_off,
                    tr('مفيش اتصال', 'No connection'),
                    action: FilledButton(
                      onPressed: _load,
                      child: Text(tr('جرب تاني', 'Try again')),
                    ),
                  )
                : const CircularProgressIndicator(),
          ),
        },
      ),
    );
  }

  Widget _form() {
    final everybody = [
      for (final c in Scope.read(context).contacts)
        if (_broadcaster.canReach(c)) (c, _broadcaster.channelOf(c)),
    ];
    final channels = {for (final (_, ch) in everybody) ch};
    final channel = channels.contains(_channel) ? _channel : null;
    final reachable = [
      for (final (c, ch) in everybody)
        if (channel == null || ch == channel) c,
    ];
    final others = [
      for (final c in Scope.read(context).contacts)
        if (byHand(c) != null && !_broadcaster.canReach(c)) c,
    ];
    final listed = reachable
        .where((c) => _statuses.contains(c.status))
        .toList();
    final to = listed.where((c) => !_left.contains(c.id)).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionTitle(tr('تبعت لمين؟', 'Who should get it?')),
        if (channels.length > 1) ...[
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(
                  tr(
                    'الكل ${everybody.length}',
                    'Everyone ${everybody.length}',
                  ),
                ),
                selected: channel == null,
                onSelected: (_) => setState(() => _channel = null),
              ),
              for (final ch in Channel.values)
                if (channels.contains(ch))
                  ChoiceChip(
                    avatar: Icon(ch.type.icon, size: 18, color: ch.color),
                    label: Text(
                      '${ch.type.label} '
                      '${everybody.where((e) => e.$2 == ch).length}',
                    ),
                    selected: channel == ch,
                    onSelected: (_) => setState(() => _channel = ch),
                  ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          children: [
            for (final s in Status.values)
              if (s != Status.ignored)
                FilterChip(
                  label: Text(
                    '${s.label} '
                    '${reachable.where((c) => c.status == s).length}',
                  ),
                  selected: _statuses.contains(s),
                  onSelected: (on) => setState(
                    () => on ? _statuses.add(s) : _statuses.remove(s),
                  ),
                ),
          ],
        ),
        Text(
          tr(
            'العدد هنا للي ليهم شات معاك بس. اللي قال "وقف" مش بيظهر. '
                'وماسنجر وانستجرام للي كلمك في آخر يوم بس، عشان فيسبوك مانعة غير كده.',
            "This only counts people who have a chat with you. Anyone who "
                "asked you to stop isn't shown. On Messenger and Instagram "
                "it's only people who wrote to you in the last day, because "
                "Facebook doesn't allow more.",
          ),
          style: TextStyle(fontSize: 12),
        ),
        if (listed.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              tr('هتتبعت لـ ${to.length}', 'Sending to ${to.length}'),
            ),
            subtitle: Text(
              tr(
                'افتح القايمة وشيل اللي مش عايزه',
                "Open the list and remove anyone you don't want",
              ),
            ),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => setState(
                    () => to.isEmpty
                        ? _left.removeAll(listed.map((c) => c.id))
                        : _left.addAll(listed.map((c) => c.id)),
                  ),
                  child: Text(
                    to.isEmpty
                        ? tr('علّم الكل', 'Select all')
                        : tr('شيل الكل', 'Clear all'),
                  ),
                ),
              ),
              for (final c in listed)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(c.shownName),
                  subtitle: Text(
                    '${c.status.label} · '
                    '${_broadcaster.channelOf(c).type.label}',
                  ),
                  value: !_left.contains(c.id),
                  onChanged: (on) => setState(
                    () => on! ? _left.remove(c.id) : _left.add(c.id),
                  ),
                ),
            ],
          ),
        SectionTitle(tr('الرسالة', 'Message')),
        TextField(
          controller: _body,
          minLines: 5,
          maxLines: 12,
          decoration: InputDecoration(
            hintText: tr(
              'أهلاً {الاسم}، كود الخصم بتاعك {الكود}',
              'Hi {name}, your discount code is {code}',
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              label: Text(tr('+ الاسم', '+ Name')),
              onPressed: () => _insert(tr(nameSlot, '{name}')),
            ),
            ActionChip(
              label: Text(tr('+ الكود', '+ Code')),
              onPressed: () => _insert(tr(codeSlot, '{code}')),
            ),
            ActionChip(
              avatar: const Icon(Icons.bolt, size: 18),
              label: Text(tr('رسالة جاهزة', 'Template')),
              onPressed: _template,
            ),
          ],
        ),
        Text(
          tr(
            'كل عميل بياخد كود مختلف بيتسجل في المتابعة بتاعته. '
                'وبيتضاف في الآخر: "$wayOut"',
            'Each customer gets a different code, saved in their history. '
                'This is added at the end: "$wayOut"',
          ),
          style: TextStyle(fontSize: 12),
        ),
        SectionTitle(tr('التوقيت', 'Timing')),
        DropdownButtonFormField<int>(
          initialValue: _every,
          decoration: InputDecoration(
            labelText: tr('رسالة كل', 'One message every'),
          ),
          items: [
            DropdownMenuItem(
              value: 30,
              child: Text(tr('30 ثانية', '30 seconds')),
            ),
            DropdownMenuItem(value: 60, child: Text(tr('دقيقة', '1 minute'))),
            DropdownMenuItem(
              value: 120,
              child: Text(tr('دقيقتين', '2 minutes')),
            ),
            DropdownMenuItem(
              value: 300,
              child: Text(tr('5 دقايق', '5 minutes')),
            ),
            DropdownMenuItem(
              value: 600,
              child: Text(tr('10 دقايق', '10 minutes')),
            ),
          ],
          onChanged: (v) => _every = v!,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _daily,
          decoration: InputDecoration(
            labelText: tr('أقصى عدد في اليوم', 'Most per day'),
          ),
          items: [
            for (final n in const [20, 50, 100, 200])
              DropdownMenuItem(value: n, child: Text('$n')),
          ],
          onChanged: (v) => _daily = v!,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : () => _start(to),
          icon: const Icon(Icons.send),
          label: Text(
            _busy
                ? tr('ثواني', 'One moment')
                : tr(
                    'راجع وابدأ (${to.length})',
                    'Review and start (${to.length})',
                  ),
          ),
        ),
        if (others.isNotEmpty) ...[
          SectionTitle(
            tr('اللي مش بتوصلهم لوحدها', "People it can't reach automatically"),
          ),
          Text(
            tr(
              '${others.length} عميل على تيك توك، أو على ماسنجر وانستجرام وفات '
                  'على كلامهم يوم. نفتحهملك واحد واحد والرسالة منسوخة، وإنت تبعتها.',
              '${many(others.length, 'customer')} on TikTok, or on Messenger '
                  'and Instagram with no message in the last day. We open them '
                  'one by one with the message copied, and you send it.',
            ),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              final body = _message;
              if (body.isEmpty) {
                return toast(context, tr('اكتب الرسالة', 'Write the message'));
              }
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ByHandPage(
                    to: _statuses.isEmpty
                        ? others
                        : [
                            for (final c in others)
                              if (_statuses.contains(c.status)) c,
                          ],
                    body: body,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.touch_app_outlined),
            label: Text(tr('ابعتلهم بإيدي', 'Send by hand')),
          ),
        ],
      ],
    );
  }

  Widget _progress(Broadcast b) {
    final crm = Scope.read(context);
    final done = b.targets.length - b.count(TargetState.waiting);
    final finished = done == b.targets.length;
    final running = _broadcaster.running;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        LinearProgressIndicator(value: done / b.targets.length),
        const SizedBox(height: 12),
        Text(
          [for (final s in TargetState.values) '${s.label}: ${b.count(s)}']
              .join('  ·  '),
        ),
        const SizedBox(height: 8),
        Text(
          running
              ? tr(
                  'شغالة. سيب البرنامج مفتوح قدامك لحد ما تخلص.',
                  "Sending. Keep the app open in front of you until it's done.",
                )
              : _broadcaster.note ??
                    (finished
                        ? tr('خلصت.', 'Done.')
                        : tr(
                            'واقفة. دوس كمّل عشان تبعت الباقي.',
                            'Paused. Press Continue to send the rest.',
                          )),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (b.count(TargetState.failed) > 0)
          Text(
            tr(
              '"مش مؤكدة" يعني ممكن تكون وصلت. بص على الشات قبل ما تبعت تاني.',
              '"Not sure" means it may have arrived. Check the chat before '
                  'you send it again.',
            ),
            style: TextStyle(fontSize: 12),
          ),
        const SizedBox(height: 12),
        if (!finished)
          FilledButton.icon(
            onPressed: running ? _broadcaster.pause : _broadcaster.start,
            icon: Icon(running ? Icons.pause : Icons.play_arrow),
            label: Text(
              running ? tr('وقّف مؤقتاً', 'Pause') : tr('كمّل', 'Continue'),
            ),
          ),
        TextButton(
          onPressed: () => _end(b),
          child: Text(
            finished
                ? tr('رسالة جديدة', 'New message')
                : tr('الغي الباقي', 'Cancel the rest'),
          ),
        ),
        const Divider(),
        for (final t in b.targets)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              crm.contact(t.contactId)?.shownName ??
                  tr('عميل اتمسح', 'Deleted customer'),
            ),
            subtitle: Text(tr('كود ${t.code}', 'Code ${t.code}')),
            trailing: Text(t.state.label),
          ),
      ],
    );
  }
}
