import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../assistant.dart';
import '../chats.dart';
import '../text_utils.dart';
import '../words.dart';
import 'common.dart';

/// For the owner of the app: the one key every subscriber's AI runs on, how
/// much each may use, and how much they did.
class AiKeyPage extends StatefulWidget {
  const AiKeyPage({super.key});

  @override
  State<AiKeyPage> createState() => _AiKeyPageState();
}

class _AiKeyPageState extends State<AiKeyPage> {
  final _key = TextEditingController();
  final _limit = TextEditingController();
  Map<String, dynamic>? _state;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ask({'action': 'status'});
  }

  @override
  void dispose() {
    _key.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<bool> _ask(Map<String, dynamic> body) async {
    setState(() => _busy = true);
    var ok = false;
    try {
      final state = await Scope.read(context).api.assistant(body);
      ok = true;
      if (!mounted) return ok;
      _state = state;
      _limit.text = '${state['limit']}';
      _key.clear();
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(
          context,
          e is ChatFailure
              ? e.message
              : tr(
                  'مفيش اتصال. اتأكد من النت',
                  'No connection. Check your internet',
                ),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
    return ok;
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null) _key.text = text.trim();
  }

  Future<void> _disconnect() async {
    if (await confirm(
      context,
      tr(
        'تمسح المفتاح؟ الـ AI هيقف عند كل المشتركين.',
        'Delete the key? AI will stop for all subscribers.',
      ),
      tr('امسح', 'Delete'),
    )) {
      await _ask({'action': 'disconnect'});
    }
  }

  Future<void> _saveLimit() async {
    final limit = int.tryParse(latinDigits(_limit.text.trim()));
    if (limit == null || limit < 1) {
      return toast(context, tr('اكتب رقم', 'Enter a number'));
    }
    if (await _ask({'action': 'limit', 'limit': limit}) && mounted) {
      toast(context, tr('اتحفظ', 'Saved'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final users = (state?['users'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: Text(tr('مفتاح الـ AI', 'AI key'))),
      body: state == null
          ? Center(
              child: _busy
                  ? const CircularProgressIndicator()
                  : FilledButton(
                      onPressed: () => _ask({'action': 'status'}),
                      child: Text(tr('جرب تاني', 'Try again')),
                    ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    'المفتاح ده بيشغل الـ AI لكل المشتركين، والاستهلاك على '
                        'حسابك إنت. بيتحفظ على السيرفر ومحدش من المشتركين بيشوفه.',
                    "This key runs AI for all subscribers, and you pay for the "
                        "usage. It's kept on the server and no subscriber can see it.",
                  ),
                ),
                const SizedBox(height: 12),
                if (state['ready'] == true)
                  Card(
                    child: ListTile(
                      leading: state['problem'] == null
                          ? const Icon(Icons.check_circle)
                          : Icon(
                              Icons.error,
                              color: Theme.of(context).colorScheme.error,
                            ),
                      title: Text(
                        state['provider'] == 'openai'
                            ? tr('شغال على ChatGPT', 'Running on ChatGPT')
                            : tr('شغال على Gemini', 'Running on Gemini'),
                      ),
                      subtitle: state['problem'] == null
                          ? null
                          : Text(assistantProblem(state['problem'] as String)),
                      trailing: TextButton(
                        onPressed: _busy ? null : _disconnect,
                        child: Text(tr('امسحه', 'Delete it')),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  spacing: 8,
                  children: [
                    for (final (label, uri) in [
                      ('Gemini', Uri.https('aistudio.google.com', '/apikey')),
                      (
                        'ChatGPT',
                        Uri.https('platform.openai.com', '/api-keys'),
                      ),
                    ])
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => attempt(
                            context,
                            () => Scope.launcherOf(context).open(uri),
                          ),
                          icon: const Icon(Icons.open_in_new),
                          label: Text(label),
                        ),
                      ),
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
                    labelText: state['ready'] == true
                        ? tr(
                            'مفتاح جديد بدل الحالي',
                            'New key to replace the current one',
                          )
                        : tr('المفتاح (API key)', 'API key'),
                    suffixIcon: IconButton(
                      tooltip: tr('الصق', 'Paste'),
                      icon: const Icon(Icons.content_paste),
                      onPressed: _paste,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _ask({
                          'action': 'connect',
                          'key': _key.text.trim(),
                        }),
                  child: Text(
                    _busy
                        ? tr('ثواني', 'One moment')
                        : tr('احفظ المفتاح', 'Save key'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'استخدم مفتاح مدفوع ومشحون. مفتاح Gemini المجاني حدوده '
                        'قليلة، وجوجل ممكن تستخدم كلام العملاء فيه لتطوير منتجاتها.',
                    'Use a paid key with credit. Free Gemini keys have low limits, '
                        'and Google may use customer chats sent through them to '
                        'improve its products.',
                  ),
                  style: TextStyle(fontSize: 12),
                ),
                SectionTitle(
                  tr('حد كل مشترك في الشهر', 'Monthly limit per subscriber'),
                ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _limit,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr('عدد الطلبات', 'Number of requests'),
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : _saveLimit,
                      child: Text(tr('حفظ', 'Save')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'الرد أو الفويس أو الصورة بطلب واحد، والحاجات الكبيرة بتتحسب '
                        'بأكتر. حسابك إنت مالوش حد.',
                    'A reply, a voice note or a picture counts as one request, and '
                        'bigger things count as more. Your own account has no limit.',
                  ),
                  style: TextStyle(fontSize: 12),
                ),
                SectionTitle(tr('استهلاك الشهر ده', "This month's usage")),
                if (users.isEmpty)
                  Text(tr('لسه محدش استخدمه', 'Nobody has used it yet')),
                for (final u in users)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${u['name']}'),
                    trailing: Text('${u['used']}'),
                  ),
              ],
            ),
    );
  }
}
