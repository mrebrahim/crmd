import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

import '../app.dart';
import '../assistant.dart';
import '../auto_reply.dart';
import '../chats.dart';
import '../models.dart';
import '../words.dart';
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
        : tr(
            'الـ AI مردش. اتأكد من النت وجرب تاني',
            "AI didn't respond. Check your internet and try again",
          ),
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
      appBar: AppBar(title: Text(tr('المساعد الذكي', 'AI assistant'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'دوس ✨ جوه الشات: بيسمع الفويسات ويقرا الرسايل ويكتبلك رد. '
                  'إنت اللي بتراجعه وتبعته.',
              'Tap ✨ inside a chat: it listens to voice notes, reads the '
                  'messages and writes a reply for you. You review it and send '
                  'it.',
            ),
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
              tr(
                'استخدمت $used من $limit طلب الشهر ده',
                "You've used $used of $limit requests this month",
              ),
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            tr(
              'الشات اللي تطلب رد عليه بيتبعت لشركة الـ AI (جوجل أو OpenAI) '
                  'عشان تكتب الرد.',
              'When you ask for a reply, that chat is sent to the AI company '
                  '(Google or OpenAI) to write it.',
            ),
            style: TextStyle(fontSize: 12),
          ),
          SectionTitle(tr('أسئلة العملاء', 'Customer questions')),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.question_answer_outlined),
              title: Text(switch (questions.where((q) => q.approved).length) {
                0 => tr('اجمعها من شاتاتك', 'Collect them from your chats'),
                final n => tr('معتمد: $n', 'Approved: $n'),
              }),
              subtitle: Text(switch (questions
                  .where((q) => !q.approved)
                  .length) {
                0 => tr(
                  'الأسئلة اللي بتتكرر وردودك عليها',
                  'Common questions and your answers',
                ),
                final n => tr(
                  'مستني مراجعتك: $n',
                  'Waiting for your review: $n',
                ),
              }),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const QuestionsPage()),
              ),
            ),
          ),
          SectionTitle(
            tr('اللي يعرفه عن شغلك', 'What it knows about your business'),
          ),
          if (knowledge.isEmpty)
            Text(
              tr(
                'اكتب الأسعار والخدمات والمواعيد والأسئلة اللي بتتكرر، أو ارفع '
                    'ملف PDF. الرسايل الجاهزة بيعرفها لوحده.',
                'Write your prices, services, hours and common questions, or '
                    'upload a PDF. It already knows your templates.',
              ),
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
            label: Text(tr('ضيف معلومات', 'Add information')),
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
        tr(
          'علّمه الأول: ضيف معلومات عن شغلك، أو اعتمد أسئلة العملاء',
          'Teach it first: add information about your business or '
              'approve customer questions',
        ),
      );
    }
    if (!await confirm(
      context,
      tr(
        'الـ AI هيرد على عملاءك لوحده، من غير ما تراجع الرد. الكلام ده على '
            'الواتساب وماسنجر وانستجرام المربوطين هنا، وعلى الرسايل اللي هتيجي من '
            'دلوقتي بس.\n\n'
            'بيرد من المعلومات والأسئلة اللي اعتمدتها، ولو مش متأكد بيسيبهالك. '
            'ولو إنت رديت على عميل، بيسيبه ربع ساعة.\n\n'
            'شات كل عميل بيرد عليه بيتبعت لشركة الـ AI (جوجل أو OpenAI). وشغّله على '
            'جهاز واحد بس، عشان العميل مايجيلوش ردين.',
        "AI will reply to your customers on its own, without you "
            "reviewing the replies. This covers the WhatsApp, Messenger "
            "and Instagram connected here, and only messages that arrive "
            "from now on.\n\n"
            "It answers from the information and questions you approved, "
            "and leaves the chat to you when it isn't sure. If you reply "
            "to a customer yourself, it stays out of that chat for 15 "
            "minutes.\n\n"
            "Every chat it replies to is sent to the AI company (Google or "
            "OpenAI). Turn it on on one device only, so customers don't "
            "get two replies.",
      ),
      tr('شغّل الرد', 'Turn on replies'),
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
          SectionTitle(tr('الرد لوحده', 'Automatic replies')),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              title: Text(
                tr('يرد على العملاء لوحده', 'Reply to customers automatically'),
              ),
              subtitle: Text(
                !auto.on
                    ? tr('مقفول', 'Off')
                    : auto.problem ??
                          tr(
                            'شغال طول ما البرنامج مفتوح. رد ${auto.today} مرة '
                                'النهارده',
                            'Works while the app is open. ${auto.today} sent today',
                          ),
              ),
              value: auto.on,
              onChanged: (on) => _turn(context, on),
            ),
          ),
          if (auto.left.isNotEmpty)
            SectionTitle(tr('سابهم لك ترد عليهم', 'Left for you to answer')),
          for (final l in auto.left)
            if (crm.contact(l.contactId) case final c?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.shownName),
                subtitle: Text(shown(l.why)),
                trailing: IconButton(
                  tooltip: tr('خلصته', 'Dismiss'),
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
        throw ChatFailure(
          tr('أقصى حجم للملف 15 ميجا', 'Files can be up to 15 MB'),
        );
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
      toast(
        context,
        tr(
          'راجع الأسعار والأرقام قبل ما تحفظ',
          'Check the prices and numbers before you save',
        ),
      );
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
      return toast(
        context,
        tr('اكتب العنوان والمعلومات', 'Write a title and the information'),
      );
    }
    if (body.runes.length > 100000) {
      return toast(
        context,
        tr(
          'الكلام كتير. قسّمه على أكتر من ملف',
          "That's too much text. Split it into more than one file",
        ),
      );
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
    if (!await confirm(
      context,
      tr('تمسح "${k.title}"؟', 'Delete "${k.title}"?'),
      tr('امسح', 'Delete'),
    )) {
      return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => Scope.read(context).deleteKnowledge(k))) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('معلومات للـ AI', 'Information for AI')),
      actions: [
        if (widget.knowledge != null)
          IconButton(
            tooltip: tr('امسح', 'Delete'),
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
          decoration: InputDecoration(
            labelText: tr('العنوان', 'Title'),
            hintText: tr(
              'مثلاً: الأسعار والعروض',
              'For example: Prices and offers',
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _body,
          minLines: 8,
          maxLines: 18,
          decoration: InputDecoration(
            labelText: tr('المعلومات', 'Information'),
            hintText: tr(
              'اكتبها زي ما بتشرحها لموظف جديد',
              "Write it as if you're explaining it to a new employee",
            ),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _reading || _saving ? null : _read,
          icon: const Icon(Icons.upload_file),
          label: Text(
            _reading
                ? tr('بقرا الملف', 'Reading the file')
                : tr('املاها من PDF أو صورة', 'Fill from a PDF or picture'),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _reading || _saving ? null : _save,
          child: Text(_saving ? tr('بيتحفظ', 'Saving') : tr('حفظ', 'Save')),
        ),
      ],
    ),
  );
}
