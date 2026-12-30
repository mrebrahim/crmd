import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../broadcaster.dart';
import '../channels.dart';
import '../models.dart';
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

  Future<void> _start(List<Contact> to) async {
    final body = _body.text.trim();
    if (to.isEmpty) return toast(context, 'اختار تبعت لمين');
    if (to.length > _most) {
      return toast(context, 'أقصى عدد في المرة $_most. اختار أقل');
    }
    if (body.isEmpty) return toast(context, 'اكتب الرسالة');
    if (!await confirm(
      context,
      'هتتبعت لـ ${to.length} عميل، أولهم هتوصله كده:\n\n'
          '${fillIn(body, to.first, '12345')}\n\n'
          '${to.any((c) => _broadcaster.channelOf(c) == Channel.whatsapp) ? 'واتساب بتمنع الإرسال الجماعي من الأرقام العادية، والفاصل '
                    'بيقلل خطر قفل الرقم بس مش بيمنعه.' : 'اللي يفوت على آخر رسالة منه يوم قبل ما ييجي دوره مش هتتبعتله.'}',
      'ابدأ',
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
          'تلغي الباقي؟ $waiting عميل مش هتوصلهم الرسالة.',
          'الغي الباقي',
        )) {
      return;
    }
    if (mounted) await attempt(context, _broadcaster.end);
  }

  @override
  Widget build(BuildContext context) {
    Scope.watch(context);
    return Scaffold(
      appBar: AppBar(title: const Text('رسالة جماعية')),
      body: ListenableBuilder(
        listenable: Listenable.merge([_broadcaster, Scope.hubOf(context)]),
        builder: (context, _) => switch (_broadcaster.current) {
          final b? => _progress(b),
          _ when _broadcaster.loaded => _form(),
          _ => Center(
            child: _failed
                ? EmptyState(
                    Icons.cloud_off,
                    'مفيش اتصال',
                    action: FilledButton(
                      onPressed: _load,
                      child: const Text('جرب تاني'),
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
        const SectionTitle('تبعت لمين؟'),
        if (channels.length > 1) ...[
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text('الكل ${everybody.length}'),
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
        const Text(
          'العدد هنا للي ليهم شات معاك بس. اللي قال "وقف" مش بيظهر. '
          'وماسنجر وانستجرام للي كلمك في آخر يوم بس، عشان فيسبوك مانعة غير كده.',
          style: TextStyle(fontSize: 12),
        ),
        if (listed.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('هتتبعت لـ ${to.length}'),
            subtitle: const Text('افتح القايمة وشيل اللي مش عايزه'),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => setState(
                    () => to.isEmpty
                        ? _left.removeAll(listed.map((c) => c.id))
                        : _left.addAll(listed.map((c) => c.id)),
                  ),
                  child: Text(to.isEmpty ? 'علّم الكل' : 'شيل الكل'),
                ),
              ),
              for (final c in listed)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(c.name),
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
        const SectionTitle('الرسالة'),
        TextField(
          controller: _body,
          minLines: 5,
          maxLines: 12,
          decoration: const InputDecoration(
            hintText: 'أهلاً {الاسم}، كود الخصم بتاعك {الكود}',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              label: const Text('+ الاسم'),
              onPressed: () => _insert(nameSlot),
            ),
            ActionChip(
              label: const Text('+ الكود'),
              onPressed: () => _insert(codeSlot),
            ),
            ActionChip(
              avatar: const Icon(Icons.bolt, size: 18),
              label: const Text('رسالة جاهزة'),
              onPressed: _template,
            ),
          ],
        ),
        const Text(
          'كل عميل بياخد كود مختلف بيتسجل في المتابعة بتاعته. '
          'وبيتضاف في الآخر: "$wayOut"',
          style: TextStyle(fontSize: 12),
        ),
        const SectionTitle('التوقيت'),
        DropdownButtonFormField<int>(
          initialValue: _every,
          decoration: const InputDecoration(labelText: 'رسالة كل'),
          items: const [
            DropdownMenuItem(value: 30, child: Text('30 ثانية')),
            DropdownMenuItem(value: 60, child: Text('دقيقة')),
            DropdownMenuItem(value: 120, child: Text('دقيقتين')),
            DropdownMenuItem(value: 300, child: Text('5 دقايق')),
            DropdownMenuItem(value: 600, child: Text('10 دقايق')),
          ],
          onChanged: (v) => _every = v!,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _daily,
          decoration: const InputDecoration(labelText: 'أقصى عدد في اليوم'),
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
          label: Text(_busy ? 'ثواني' : 'راجع وابدأ (${to.length})'),
        ),
        if (others.isNotEmpty) ...[
          const SectionTitle('اللي مش بتوصلهم لوحدها'),
          Text(
            '${others.length} عميل على تيك توك، أو على ماسنجر وانستجرام وفات '
            'على كلامهم يوم. نفتحهملك واحد واحد والرسالة منسوخة، وإنت تبعتها.',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              final body = _body.text.trim();
              if (body.isEmpty) return toast(context, 'اكتب الرسالة');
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
            label: const Text('ابعتلهم بإيدي'),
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
              ? 'شغالة. سيب البرنامج مفتوح قدامك لحد ما تخلص.'
              : _broadcaster.note ??
                    (finished ? 'خلصت.' : 'واقفة. دوس كمّل عشان تبعت الباقي.'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (b.count(TargetState.failed) > 0)
          const Text(
            '"مش مؤكدة" يعني ممكن تكون وصلت. بص على الشات قبل ما تبعت تاني.',
            style: TextStyle(fontSize: 12),
          ),
        const SizedBox(height: 12),
        if (!finished)
          FilledButton.icon(
            onPressed: running ? _broadcaster.pause : _broadcaster.start,
            icon: Icon(running ? Icons.pause : Icons.play_arrow),
            label: Text(running ? 'وقّف مؤقتاً' : 'كمّل'),
          ),
        TextButton(
          onPressed: () => _end(b),
          child: Text(finished ? 'رسالة جديدة' : 'الغي الباقي'),
        ),
        const Divider(),
        for (final t in b.targets)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(crm.contact(t.contactId)?.name ?? 'عميل اتمسح'),
            subtitle: Text('كود ${t.code}'),
            trailing: Text(t.state.label),
          ),
      ],
    );
  }
}
