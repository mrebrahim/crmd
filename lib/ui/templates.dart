import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

import '../app.dart';
import '../models.dart';
import '../words.dart';
import 'common.dart';

/// WhatsApp and the storage both take this much.
const maxFileBytes = 30 * 1024 * 1024;

/// A file on its way to a customer or into a ready-made message.
typedef Attachment = ({String name, String mime, Uint8List bytes});

/// Lets the user pick files; the ones that are too big are left out, and said.
Future<List<Attachment>> pickAttachments(BuildContext context) async {
  final files = [
    for (final f in await FilePicker.pickFiles())
      (name: f.name, size: f.length, read: f.readAsBytes),
  ];
  return context.mounted ? readAttachments(context, files) : const [];
}

/// Reads files from wherever they come, and says which are too big.
Future<List<Attachment>> readAttachments(
  BuildContext context,
  List<
    ({
      String name,
      Future<int?> Function() size,
      Future<Uint8List> Function() read,
    })
  >
  files,
) async {
  final picked = <Attachment>[];
  var tooBig = false;
  for (final f in files) {
    if ((await f.size() ?? 0) > maxFileBytes) {
      tooBig = true;
      continue;
    }
    final bytes = await f.read();
    if (bytes.length > maxFileBytes) {
      tooBig = true;
      continue;
    }
    picked.add((
      name: f.name,
      mime:
          lookupMimeType(f.name, headerBytes: bytes.take(32).toList()) ??
          'application/octet-stream',
      bytes: bytes,
    ));
  }
  if (tooBig && context.mounted) {
    toast(
      context,
      tr(
        'أقصى حجم للملف 30 ميجا. ابعت الملفات الأكبر كلينك',
        'Files can be up to 30 MB. Send bigger ones as a link',
      ),
    );
  }
  return picked;
}

class _FileLine extends StatelessWidget {
  const _FileLine(this.name, {this.onRemove});
  final String name;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.attach_file, size: 18),
      const SizedBox(width: 4),
      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (onRemove != null)
        IconButton(
          tooltip: tr('شيل الملف', 'Remove file'),
          icon: const Icon(Icons.close, size: 18),
          onPressed: onRemove,
        ),
    ],
  );
}

void _edit(BuildContext context, [Template? template]) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => _TemplateForm(template: template)),
);

class TemplatesPage extends StatelessWidget {
  const TemplatesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final templates = Scope.watch(context).templates;
    return Scaffold(
      appBar: AppBar(title: Text(tr('الرسايل الجاهزة', 'Templates'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add),
        label: Text(tr('رسالة جديدة', 'New template')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (templates.isEmpty)
            EmptyState(
              Icons.bolt,
              tr(
                'اكتب الرسايل اللي بتبعتها كتير: الأسعار، العنوان، لينك أعمالك. '
                    'وتقدر تحط معاها ملفات.',
                'Write the messages you send often: prices, address, a link to '
                    'your work. You can add files too.',
              ),
            ),
          for (final t in templates)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _edit(context, t),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _TemplateText(t),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TemplateText extends StatelessWidget {
  const _TemplateText(this.template);
  final Template template;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(template.title, style: const TextStyle(fontWeight: FontWeight.w700)),
      if (template.body != null)
        Text(template.body!, maxLines: 3, overflow: TextOverflow.ellipsis),
      for (final f in template.files) _FileLine(f.name),
    ],
  );
}

/// What the user chose to do with a ready-made message.
typedef TemplateChoice = ({Template template, bool edit});

/// Picks a ready-made message. With [textOnly], for channels that cannot take
/// more than text, it only fills in the message.
class TemplateSheet extends StatelessWidget {
  const TemplateSheet({super.key, this.textOnly = false});
  final bool textOnly;

  @override
  Widget build(BuildContext context) {
    final templates = Scope.watch(context).templates
        .where((t) => !textOnly || t.body != null)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('الرسايل الجاهزة', 'Templates'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        if (templates.isEmpty)
          Text(tr('لسه مفيش رسايل جاهزة.', 'No templates yet.')),
        for (final t in templates)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TemplateText(t),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (t.body != null)
                          TextButton(
                            onPressed: () => Navigator.pop<TemplateChoice>(
                              context,
                              (template: t, edit: true),
                            ),
                            child: Text(
                              textOnly
                                  ? tr('اختار', 'Choose')
                                  : tr('عدّل الكلام', 'Edit text'),
                            ),
                          ),
                        if (!textOnly)
                          FilledButton.icon(
                            onPressed: () => Navigator.pop<TemplateChoice>(
                              context,
                              (template: t, edit: false),
                            ),
                            icon: const Icon(Icons.send, size: 18),
                            label: Text(tr('ابعت', 'Send')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => _edit(context),
          icon: const Icon(Icons.add),
          label: Text(tr('رسالة جاهزة جديدة', 'New template')),
        ),
      ],
    );
  }
}

class _TemplateForm extends StatefulWidget {
  const _TemplateForm({this.template});
  final Template? template;

  @override
  State<_TemplateForm> createState() => _TemplateFormState();
}

class _TemplateFormState extends State<_TemplateForm> {
  late final _title = TextEditingController(text: widget.template?.title);
  late final _body = TextEditingController(text: widget.template?.body);
  late List<TemplateFile> _kept = widget.template?.files ?? const [];
  List<Attachment> _added = const [];
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final files = await pickAttachments(context);
      if (mounted) setState(() => _added = [..._added, ...files]);
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(context, tr('مقدرتش أفتح الملف', "Couldn't open the file"));
      }
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty) {
      return toast(
        context,
        tr('اكتب اسم للرسالة', 'Enter a name for the message'),
      );
    }
    if (body.isEmpty && _kept.isEmpty && _added.isEmpty) {
      return toast(
        context,
        tr('اكتب الرسالة أو ضيف ملف', 'Write the message or add a file'),
      );
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final ok = await attempt(
      context,
      () => Scope.read(context).saveTemplate(
        widget.template,
        title: title,
        body: body.isEmpty ? null : body,
        keep: _kept,
        add: _added,
      ),
    );
    if (ok) {
      navigator.pop();
    } else if (mounted) {
      setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final t = widget.template!;
    if (!await confirm(
      context,
      tr('تمسح "${t.title}" وملفاتها؟', 'Delete "${t.title}" and its files?'),
      tr('امسح', 'Delete'),
    )) {
      return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => Scope.read(context).deleteTemplate(t))) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.template == null
            ? tr('رسالة جديدة', 'New template')
            : tr('تعديل الرسالة', 'Edit template'),
      ),
      actions: [
        if (widget.template != null)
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
            labelText: tr('اسمها عندك', 'Its name, for you only'),
            hintText: tr('مثلاً: أسعار الباقات', 'For example: Package prices'),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _body,
          minLines: 5,
          maxLines: 12,
          decoration: InputDecoration(
            labelText: tr('الرسالة', 'Message'),
            hintText: tr('اكتب الكلام واللينكات', 'Write the text and links'),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        for (final f in _kept)
          _FileLine(
            f.name,
            onRemove: () => setState(() => _kept = [..._kept]..remove(f)),
          ),
        for (final f in _added)
          _FileLine(
            f.name,
            onRemove: () => setState(() => _added = [..._added]..remove(f)),
          ),
        OutlinedButton.icon(
          onPressed: _saving ? null : _pick,
          icon: const Icon(Icons.attach_file),
          label: Text(
            tr('ارفع ملف أو صورة أو فيديو', 'Add a file, picture or video'),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? tr('بيتحفظ', 'Saving') : tr('حفظ', 'Save')),
        ),
      ],
    ),
  );
}
