import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../assistant.dart';
import '../chats.dart';
import '../text_utils.dart';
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
          e is ChatFailure ? e.message : 'مفيش اتصال. اتأكد من النت',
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
      'تمسح المفتاح؟ الـ AI هيقف عند كل المشتركين.',
      'امسح',
    )) {
      await _ask({'action': 'disconnect'});
    }
  }

  Future<void> _saveLimit() async {
    final limit = int.tryParse(latinDigits(_limit.text.trim()));
    if (limit == null || limit < 1) return toast(context, 'اكتب رقم');
    if (await _ask({'action': 'limit', 'limit': limit}) && mounted) {
      toast(context, 'اتحفظ');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final users = (state?['users'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: const Text('مفتاح الـ AI')),
      body: state == null
          ? Center(
              child: _busy
                  ? const CircularProgressIndicator()
                  : FilledButton(
                      onPressed: () => _ask({'action': 'status'}),
                      child: const Text('جرب تاني'),
                    ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'المفتاح ده بيشغل الـ AI لكل المشتركين، والاستهلاك على '
                  'حسابك إنت. بيتحفظ على السيرفر ومحدش من المشتركين بيشوفه.',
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
                            ? 'شغال على ChatGPT'
                            : 'شغال على Gemini',
                      ),
                      subtitle: state['problem'] == null
                          ? null
                          : Text(assistantProblem(state['problem'] as String)),
                      trailing: TextButton(
                        onPressed: _busy ? null : _disconnect,
                        child: const Text('امسحه'),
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
                        ? 'مفتاح جديد بدل الحالي'
                        : 'المفتاح (API key)',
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
                      : () => _ask({
                          'action': 'connect',
                          'key': _key.text.trim(),
                        }),
                  child: Text(_busy ? 'ثواني' : 'احفظ المفتاح'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'استخدم مفتاح مدفوع ومشحون. مفتاح Gemini المجاني حدوده '
                  'قليلة، وجوجل ممكن تستخدم كلام العملاء فيه لتطوير منتجاتها.',
                  style: TextStyle(fontSize: 12),
                ),
                const SectionTitle('حد كل مشترك في الشهر'),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _limit,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'عدد الطلبات',
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : _saveLimit,
                      child: const Text('حفظ'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'الرد أو الفويس أو الصورة بطلب واحد، والحاجات الكبيرة بتتحسب '
                  'بأكتر. حسابك إنت مالوش حد.',
                  style: TextStyle(fontSize: 12),
                ),
                const SectionTitle('استهلاك الشهر ده'),
                if (users.isEmpty) const Text('لسه محدش استخدمه'),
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
