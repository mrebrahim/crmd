import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../chats.dart';
import '../models.dart';
import 'common.dart';
import 'questions_page.dart';

/// Says what went wrong, and leads to the key when that is what is missing.
void assistantFailed(BuildContext context, Object error) {
  debugPrint('$error');
  toast(
    context,
    error is ChatFailure
        ? error.message
        : 'الـ AI مردش. اتأكد من النت وجرب تاني',
  );
  if (error is ChatFailure && {'nokey', 'key'}.contains(error.code)) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const AssistantPage()),
    );
  }
}

/// The assistant's key, and what it knows about the business.
class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final _key = TextEditingController();
  bool? _linked;
  String? _provider;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ask({'action': 'status'});
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _ask(Map<String, dynamic> body) async {
    setState(() => _busy = true);
    try {
      final answer = await Scope.read(context).api.assistant(body);
      _linked = answer['linked'] == true;
      _provider = answer['provider'] as String?;
      _key.clear();
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(
          context,
          e is ChatFailure ? e.message : 'مفيش اتصال. اتأكد من النت',
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null) _key.text = text.trim();
  }

  Future<void> _disconnect() async {
    if (await confirm(context, 'تفصل الـ AI وتمسح المفتاح؟', 'افصل')) {
      await _ask({'action': 'disconnect'});
    }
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
          const SizedBox(height: 12),
          if (_linked ?? false)
            Card(
              child: ListTile(
                leading: const Icon(Icons.check_circle),
                title: Text(
                  _provider == 'openai'
                      ? 'مربوط بـ ChatGPT'
                      : 'مربوط بـ Gemini',
                ),
                trailing: TextButton(
                  onPressed: _busy ? null : _disconnect,
                  child: const Text('افصل'),
                ),
              ),
            )
          else ...[
            const Text('اعمل مفتاح من واحد منهم والصقه هنا:'),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (i, (label, uri)) in [
                  ('ChatGPT', Uri.https('platform.openai.com', '/api-keys')),
                  ('Gemini', Uri.https('aistudio.google.com', '/apikey')),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => attempt(
                        context,
                        () => launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                      icon: const Icon(Icons.open_in_new),
                      label: Text(label),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _key,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'المفتاح (API key)',
                suffixIcon: IconButton(
                  tooltip: 'الصق',
                  icon: const Icon(Icons.content_paste),
                  onPressed: _paste,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _ask({'action': 'connect', 'key': _key.text.trim()}),
              child: Text(_busy ? 'ثواني' : 'اربط'),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'ChatGPT محتاج رصيد مشحون في platform.openai.com، غير اشتراك '
            'ChatGPT Plus. Gemini ليه خطة مجانية، بس جوجل ممكن تستخدم الكلام '
            'فيها لتطوير منتجاتها.\n'
            'الشات اللي تطلب رد عليه بيروح للشركة اللي رابط مفتاحها.',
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
            hintText: 'مثلاً: أسعار تصوير الدكاترة',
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
