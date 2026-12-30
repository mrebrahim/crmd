import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

import '../app.dart';
import '../assistant.dart';
import '../auto_reply.dart';
import '../chats.dart';
import '../models.dart';
import 'ai_key_page.dart';
import 'contact_page.dart';
import 'common.dart';
import 'plan_page.dart';
import 'questions_page.dart';

/// Says what went wrong, and leads to where it can be put right.
void assistantFailed(BuildContext context, Object error) {
  debugPrint('$error');
  toast(
    context,
    error is ChatFailure
        ? error.message
        : 'الـ AI مردش. اتأكد من النت وجرب تاني',
  );
  final code = error is ChatFailure ? error.code : null;
  if (code == 'plan') openPlans(context);
  if ({'nokey', 'key', 'money'}.contains(code)) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const AiKeyPage()),
    );
  }
}

/// Everything with AI in it comes with Unlimited. The server refuses it too;
/// this says so before the user goes to any trouble.
bool aiIncluded(BuildContext context) {
  final crm = Scope.read(context);
  if (crm.pro || crm.billing!.admin) return true;
  toast(context, assistantProblem('plan'));
  openPlans(context);
  return false;
}

/// What the assistant knows about the business.
class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  Map<String, dynamic>? _state;

  @override
  void initState() {
    super.initState();
    Scope.read(context).api
        .assistant({'action': 'status'})
        .then((s) {
          if (mounted) setState(() => _state = s);
        })
        .catchError((Object e) => debugPrint('$e'));
  }

  void _open([Knowledge? k]) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => _KnowledgeForm(knowledge: k)),
  );

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final knowledge = crm.knowledge;
    final questions = crm.questions;
    return Scaffold(
      appBar: AppBar(title: const Text('المساعد الذكي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'دوس ✨ جوه الشات: بيسمع الفويسات ويقرا الرسايل ويكتبلك رد. '
            'إنت اللي بتراجعه وتبعته.',
          ),
          if (Scope.autoOf(context) case final auto?
              when auto.on || _state?['alone'] == true)
            _AutoCard(auto),
          const SizedBox(height: 12),
          if (_state case {
            'used': final int used,
            'limit': final int limit,
          }) ...[
            LinearProgressIndicator(value: (used / limit).clamp(0, 1)),
            const SizedBox(height: 4),
            Text(
              'استخدمت $used من $limit طلب الشهر ده',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
          ],
          const Text(
            'الشات اللي تطلب رد عليه بيتبعت لشركة الـ AI (جوجل أو OpenAI) '
            'عشان تكتب الرد.',
            style: TextStyle(fontSize: 12),
          ),
          const SectionTitle('أسئلة العملاء'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.question_answer_outlined),
              title: Text(switch (questions.where((q) => q.approved).length) {
                0 => 'اجمعها من شاتاتك',
                final n => 'معتمد: $n',
              }),
              subtitle: Text(switch (questions
                  .where((q) => !q.approved)
                  .length) {
                0 => 'الأسئلة اللي بتتكرر وردودك عليها',
                final n => 'مستني مراجعتك: $n',
              }),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const QuestionsPage()),
              ),
            ),
          ),
          const SectionTitle('اللي يعرفه عن شغلك'),
          if (knowledge.isEmpty)
            const Text(
              'اكتب الأسعار والخدمات والمواعيد والأسئلة اللي بتتكرر، أو ارفع '
              'ملف PDF. الرسايل الجاهزة بيعرفها لوحده.',
            ),
          for (final k in knowledge)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  title: Text(k.title),
                  subtitle: Text(
                    k.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _open(k),
                ),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _open,
            icon: const Icon(Icons.add),
            label: const Text('ضيف معلومات'),
          ),
        ],
      ),
    );
  }
}

/// The switch for answering by itself, and whom it left to the user.
class _AutoCard extends StatelessWidget {
  const _AutoCard(this.auto);
  final AutoReply auto;

  Future<void> _turn(BuildContext context, bool on) async {
    if (!on) {
      await attempt(context, () => auto.turn(false));
      return;
    }
    if (!aiIncluded(context)) return;
    if (!auto.taught) {
      return toast(
        context,
        'علّمه الأول: ضيف معلومات عن شغلك، أو اعتمد أسئلة العملاء',
      );
    }
    if (!await confirm(
      context,
      'الـ AI هيرد على عملاءك لوحده، من غير ما تراجع الرد. الكلام ده على '
          'الواتساب وماسنجر وانستجرام المربوطين هنا، وعلى الرسايل اللي هتيجي من '
          'دلوقتي بس.\n\n'
          'بيرد من المعلومات والأسئلة اللي اعتمدتها، ولو مش متأكد بيسيبهالك. '
          'ولو إنت رديت على عميل، بيسيبه ربع ساعة.\n\n'
          'شات كل عميل بيرد عليه بيتبعت لشركة الـ AI (جوجل أو OpenAI). وشغّله على '
          'جهاز واحد بس، عشان العميل مايجيلوش ردين.',
      'شغّل الرد',
    )) {
      return;
    }
    if (context.mounted) await attempt(context, () => auto.turn(true));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: auto,
    builder: (context, _) {
      final crm = Scope.read(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('الرد لوحده'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              title: const Text('يرد على العملاء لوحده'),
              subtitle: Text(
                !auto.on
                    ? 'مقفول'
                    : auto.problem ??
                          'شغال طول ما البرنامج مفتوح. رد ${auto.today} مرة '
                              'النهارده',
              ),
              value: auto.on,
              onChanged: (on) => _turn(context, on),
            ),
          ),
          if (auto.left.isNotEmpty) const SectionTitle('سابهم لك ترد عليهم'),
          for (final l in auto.left)
            if (crm.contact(l.contactId) case final c?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.name),
                subtitle: Text(l.why),
                trailing: IconButton(
                  tooltip: 'خلصته',
                  icon: const Icon(Icons.check),
                  onPressed: () => auto.seen(c.id).ignore(),
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ContactPage(id: c.id),
                  ),
                ),
              ),
          const SizedBox(height: 12),
        ],
      );
    },
  );
}

class _KnowledgeForm extends StatefulWidget {
  const _KnowledgeForm({this.knowledge});
  final Knowledge? knowledge;

  @override
  State<_KnowledgeForm> createState() => _KnowledgeFormState();
}

class _KnowledgeFormState extends State<_KnowledgeForm> {
  late final _title = TextEditingController(text: widget.knowledge?.title);
  late final _body = TextEditingController(text: widget.knowledge?.body);
  bool _reading = false;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final crm = Scope.read(context);
    setState(() => _reading = true);
    try {
      final file = await FilePicker.pickFile();
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 15 * 1024 * 1024) {
        throw const ChatFailure('أقصى حجم للملف 15 ميجا');
      }
      final mime = lookupMimeType(
        file.name,
        headerBytes: bytes.take(32).toList(),
      );
      final text = await crm.readFile(file.name, mime ?? '', bytes);
      if (!mounted) return;
      _body.text = [_body.text.trim(), text].join('\n\n').trim();
      if (_title.text.trim().isEmpty) {
        _title.text = file.name.replaceFirst(RegExp(r'\.\w+$'), '');
      }
      toast(context, 'راجع الأسعار والأرقام قبل ما تحفظ');
    } catch (e) {
      if (mounted) assistantFailed(context, e);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      return toast(context, 'اكتب العنوان والمعلومات');
    }
    if (body.runes.length > 100000) {
      return toast(context, 'الكلام كتير. قسّمه على أكتر من ملف');
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    if (await attempt(
      context,
      () => Scope.read(context).saveKnowledge(widget.knowledge, title, body),
    )) {
      navigator.pop();
    } else if (mounted) {
      setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final k = widget.knowledge!;
    if (!await confirm(context, 'تمسح "${k.title}"؟', 'امسح')) return;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => Scope.read(context).deleteKnowledge(k))) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('معلومات للـ AI'),
      actions: [
        if (widget.knowledge != null)
          IconButton(
            tooltip: 'امسح',
            icon: const Icon(Icons.delete_outline),
            onPressed: _saving ? null : _delete,
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _title,
          decoration: const InputDecoration(
            labelText: 'العنوان',
            hintText: 'مثلاً: الأسعار والعروض',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _body,
          minLines: 8,
          maxLines: 18,
          decoration: const InputDecoration(
            labelText: 'المعلومات',
            hintText: 'اكتبها زي ما بتشرحها لموظف جديد',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _reading || _saving ? null : _read,
          icon: const Icon(Icons.upload_file),
          label: Text(_reading ? 'بقرا الملف' : 'املاها من PDF أو صورة'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _reading || _saving ? null : _save,
          child: Text(_saving ? 'بيتحفظ' : 'حفظ'),
        ),
      ],
    ),
  );
}
