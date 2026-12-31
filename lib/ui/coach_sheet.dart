import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../assistant.dart';
import '../chats.dart';
import '../models.dart';
import '../words.dart';
import 'assistant_page.dart';
import 'common.dart';

/// What was said with the coach about one chat, kept while the chat is open.
class CoachTalk {
  final said = <Advice>[];

  /// The newest message there was at the last review.
  String? upTo;
}

/// Looks over a chat like a sales coach and takes questions about it. Closes
/// with the message the user picked, which goes into the box and is not sent.
class CoachSheet extends StatefulWidget {
  const CoachSheet({
    super.key,
    required this.contact,
    required this.session,
    required this.chatId,
    required this.talk,
  });
  final Contact contact;
  final ChatSession session;
  final String chatId;
  final CoachTalk talk;

  @override
  State<CoachSheet> createState() => _CoachSheetState();
}

class _CoachSheetState extends State<CoachSheet> {
  static List<String> get _asks => [
    tr('قاللي غالي', "They said it's too expensive"),
    tr('شاف الرسالة ومردش', "They saw my message but didn't reply"),
    tr('أقفل البيعة إزاي؟', 'How do I close this sale?'),
    tr('اكتبلي متابعة', 'Write me a follow-up'),
  ];

  final _ask = TextEditingController();
  bool _busy = false;

  List<Message> get _messages =>
      widget.session.messages(widget.chatId) ?? const [];

  @override
  void initState() {
    super.initState();
    if (widget.talk.said.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _go(''));
    }
  }

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  Future<void> _go(String ask) async {
    if (_busy || !mounted) return;
    final talk = widget.talk;
    final messages = _messages;
    final crm = Scope.read(context);
    setState(() => _busy = true);
    try {
      final comments = [
        for (final a in await crm.activities(widget.contact.id))
          if (a.type == ActivityType.note) ?a.body,
      ];
      final advice = await crm.assistant.coach(
        widget.session,
        messages,
        customer: widget.contact.name,
        status: (crm.contact(widget.contact.id) ?? widget.contact).status.ar,
        comments: comments.take(10).toList(),
        ask: ask,
        // A new review starts afresh.
        before: ask.isEmpty ? const [] : talk.said,
      );
      if (ask.isEmpty) talk.said.clear();
      talk.said.add(advice);
      talk.upTo = messages.lastOrNull?.id;
      _ask.clear();
    } catch (e) {
      if (mounted) assistantFailed(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final said = widget.talk.said;
    final newer =
        said.isNotEmpty && _messages.lastOrNull?.id != widget.talk.upTo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'مدرب المبيعات: ${widget.contact.shownName}',
            'Sales coach: ${widget.contact.shownName}',
          ),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (crm.knowledge.isEmpty && crm.questions.isEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const AssistantPage()),
              ),
              icon: const Icon(Icons.school_outlined),
              label: Text(
                tr(
                  'علّمه أسعارك وأسلوبك عشان يفيدك أكتر',
                  'Teach it your prices and style for better advice',
                ),
              ),
            ),
          ),
        for (final a in said) _AdviceCard(a),
        if (_busy)
          Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text(
                  tr(
                    'بقرا الشات وبسمع الفويسات',
                    'Reading the chat and listening to voice notes',
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (newer || said.isEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _go(''),
                icon: const Icon(Icons.refresh),
                label: Text(
                  newer
                      ? tr(
                          'فيه رسايل جديدة. راجع تاني',
                          'There are new messages. Review again',
                        )
                      : tr('راجع الشات', 'Review the chat'),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final a in _asks)
                ActionChip(label: Text(a), onPressed: () => _go(a)),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ask,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: tr(
                'اسأله: أقول له إيه لو...',
                'Ask: what do I say if...',
              ),
              suffixIcon: IconButton(
                tooltip: tr('اسأل', 'Ask'),
                icon: const Icon(Icons.send),
                onPressed: () {
                  final ask = _ask.text.trim();
                  if (ask.isNotEmpty) _go(ask);
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AdviceCard extends StatelessWidget {
  const _AdviceCard(this.advice);
  final Advice advice;

  @override
  Widget build(BuildContext context) {
    final a = advice;
    final colors = Theme.of(context).colorScheme;
    const bold = TextStyle(fontWeight: FontWeight.w700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        if (a.ask.isNotEmpty)
          Text(a.ask, style: bold.copyWith(color: colors.primary)),
        if (a.answer.isNotEmpty) SelectableText(a.answer),
        for (final (title, text) in [
          (tr('وصلنا لفين', 'Where things stand'), a.stage),
          (tr('إيه اللي موقفه', "What's holding them back"), a.block),
          (
            tr('تتحسن إزاي', 'What to improve'),
            a.better.map((b) => '• $b').join('\n'),
          ),
          (tr('اعمل إيه دلوقتي', 'What to do now'), a.next),
        ])
          if (text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(title, style: bold),
            SelectableText(text),
          ],
        for (final m in a.messages)
          Card(
            margin: const EdgeInsets.only(top: 10),
            color: colors.primaryContainer.withValues(alpha: .45),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.label.isNotEmpty) Text(m.label, style: bold),
                  SelectableText(m.text),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => Navigator.pop(context, m.text),
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(tr('استخدمها', 'Use it')),
                      ),
                      IconButton(
                        tooltip: tr('انسخها', 'Copy it'),
                        icon: const Icon(Icons.copy, size: 20),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: m.text));
                          if (context.mounted) {
                            toast(context, tr('اتنسخت', 'Copied'));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (a.check.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('اتأكد الأول: ${a.check}', 'Check first: ${a.check}'),
              style: TextStyle(color: colors.error),
            ),
          ),
        const Divider(height: 24),
      ],
    );
  }
}
