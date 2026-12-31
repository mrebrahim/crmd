import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../meta_hub.dart';
import '../models.dart';
import '../words.dart';
import 'assistant_page.dart';
import 'common.dart';

/// What customers ask and how to answer it: gathered from the chats, then
/// approved one by one before the assistant uses it.
class QuestionsPage extends StatelessWidget {
  const QuestionsPage({super.key});

  static const _most = 60;

  Future<void> _gather(BuildContext context) async {
    if (!aiIncluded(context)) return;
    final crm = Scope.read(context);
    final hub = Scope.hubOf(context);
    final meta = Scope.metaOf(context);
    final links = [
      for (final c in crm.contacts)
        if (c.contacted && c.status != Status.ignored)
          for (final l in chatsWith(hub, meta, c))
            if (l.chat != null) l,
    ]..sort((a, b) => b.chat!.time.compareTo(a.chat!.time));
    final chats = links.take(_most).toList();
    if (!await confirm(
      context,
      chats.isEmpty
          ? tr(
              'مفيش شاتات رديت عليها ظاهرة دلوقتي، فالـ AI هيقترح أسئلة من '
                  'المعلومات اللي كتبتها بس. تكمل؟',
              'None of the chats you replied to are loaded right now, so AI '
                  'will only suggest questions from the information you wrote. '
                  'Continue?',
            )
          : tr(
              'هيقرا آخر ${chats.length} شات رديت عليه ويطلع الأسئلة وردودك '
                  'عليها، وبعدها يقترح أسئلة ناقصة. الكلام ده بيتبعت لشركة '
                  'الـ AI (جوجل أو OpenAI).\n\n'
                  'سيب البرنامج مفتوح، ممكن تاخد كام دقيقة.',
              'It will read the last ${many(chats.length, 'chat')} you '
                  'replied to, pick out the questions and your answers, then '
                  'suggest missing ones. This text is sent to the AI company '
                  '(Google or OpenAI).\n\n'
                  'Keep the app open. It may take a few minutes.',
            ),
      tr('ابدأ', 'Start'),
    )) {
      return;
    }
    try {
      final count = await crm.assistant.gather(chats, crm.addQuestions);
      if (context.mounted) {
        toast(
          context,
          count == 0
              ? tr('مفيش أسئلة جديدة', 'No new questions')
              : tr(
                  'اتجمع $count سؤال. راجعهم',
                  'Collected ${many(count, 'question')}. Review them',
                ),
        );
      }
    } catch (e) {
      if (context.mounted) assistantFailed(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final all = crm.questions;
    final ready = all.where((q) => !q.approved && q.answer.isNotEmpty).toList();
    final missing = all.where((q) => q.answer.isEmpty).toList();
    final approved = all.where((q) => q.approved).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('أسئلة العملاء', 'Customer questions'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showSheet<void>(context, const _QuestionForm()),
        icon: const Icon(Icons.add),
        label: Text(tr('سؤال جديد', 'New question')),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.list(
              children: [
                Text(
                  tr(
                    'الـ AI بيرد بالأسئلة المعتمدة بس، وبنفس أسلوبك في الرد. '
                        'راجع الأسعار قبل ما تعتمد: ممكن يكون الرد القديم سعره '
                        'اتغير.',
                    'AI only answers with approved questions, and in your own '
                        'style. Check the prices before you approve: an old reply may '
                        'have an old price.',
                  ),
                ),
                const SizedBox(height: 12),
                ListenableBuilder(
                  listenable: crm.assistant,
                  builder: (context, _) => switch (crm.assistant.gathering) {
                    final step? => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const LinearProgressIndicator(),
                        const SizedBox(height: 8),
                        Text(step),
                      ],
                    ),
                    _ => SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _gather(context),
                        icon: const Icon(Icons.auto_awesome),
                        label: Text(
                          tr(
                            'اجمع الأسئلة من الشاتات',
                            'Collect questions from chats',
                          ),
                        ),
                      ),
                    ),
                  },
                ),
              ],
            ),
          ),
          ..._section(
            tr('راجعها واعتمدها', 'Review and approve'),
            ready,
            action: TextButton(
              onPressed: () async {
                if (await confirm(
                      context,
                      tr(
                        'تعتمد ${ready.length} سؤال زي ما هما؟ الـ AI هيستخدم '
                            'الردود دي مع العملاء.',
                        'Approve ${many(ready.length, 'question')} as they are? AI '
                            'will use these answers with customers.',
                      ),
                      tr('اعتمد', 'Approve'),
                    ) &&
                    context.mounted) {
                  await attempt(context, () => crm.approveQuestions(ready));
                }
              },
              child: Text(tr('اعتمد الكل', 'Approve all')),
            ),
          ),
          ..._section(tr('محتاجة ردك', 'Needs your answer'), missing),
          ..._section(tr('معتمدة', 'Approved'), approved),
          const SliverPadding(padding: EdgeInsets.only(bottom: 96)),
        ],
      ),
    );
  }

  /// Built as they scroll by, as there can be hundreds.
  List<Widget> _section(String title, List<Question> list, {Widget? action}) =>
      [
        if (list.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(child: SectionTitle('$title (${list.length})')),
                  ?action,
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    title: Text(list[i].question),
                    subtitle: list[i].answer.isEmpty
                        ? null
                        : Text(
                            list[i].answer,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                    onTap: () =>
                        showSheet<void>(context, _QuestionForm(list[i])),
                  ),
                ),
              ),
            ),
          ),
        ],
      ];
}

class _QuestionForm extends StatefulWidget {
  const _QuestionForm([this.question]);
  final Question? question;

  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  late final _question = TextEditingController(text: widget.question?.question);
  late final _answer = TextEditingController(text: widget.question?.answer);
  bool _busy = false;

  @override
  void dispose() {
    _question.dispose();
    _answer.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    if (await attempt(context, action)) {
      navigator.pop();
    } else if (mounted) {
      setState(() => _busy = false);
    }
  }

  void _save() {
    final question = _question.text.trim();
    final answer = _answer.text.trim();
    if (question.isEmpty || answer.isEmpty) {
      return toast(
        context,
        tr('اكتب السؤال والرد', 'Write the question and the answer'),
      );
    }
    _run(
      () => Scope.read(context).saveQuestion(widget.question, question, answer),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      TextField(
        controller: _question,
        maxLength: 1000,
        minLines: 1,
        maxLines: 4,
        decoration: InputDecoration(
          labelText: tr('العميل بيسأل', 'The customer asks'),
          counterText: '',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _answer,
        maxLength: 5000,
        minLines: 3,
        maxLines: 8,
        decoration: InputDecoration(
          labelText: tr('ردك', 'Your answer'),
          hintText: tr(
            'اكتبه زي ما بتكتبه للعميل بالظبط',
            "Write it exactly as you'd send it to the customer",
          ),
          alignLabelWithHint: true,
          counterText: '',
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(_busy ? tr('ثواني', 'One moment') : tr('اعتمد', 'Approve')),
      ),
      if (widget.question case final q?)
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(() => Scope.read(context).deleteQuestion(q)),
          child: Text(tr('امسح السؤال', 'Delete question')),
        ),
    ],
  );
}
