import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import 'assistant_page.dart';
import 'common.dart';
import 'meta_page.dart';

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الأكونتات والربط')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'كل حاجة بتبيعها ليها أكونت، زي الكورسات أو الخدمات. '
            'حدد كل واحد بيتكلم من أنهي واتساب.',
          ),
          const SizedBox(height: 12),
          for (final a in crm.accounts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: a.color, radius: 10),
                  title: Text(a.name),
                  subtitle: Text(a.whatsApp.label),
                  onTap: () =>
                      showSheet<void>(context, _AccountSheet(account: a)),
                ),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => showSheet<void>(context, const _AccountSheet()),
            icon: const Icon(Icons.add),
            label: const Text('ضيف أكونت'),
          ),
          const SectionTitle('ماسنجر وانستجرام'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.forum),
              title: Text(
                !crm.metaPages.any((p) => p.active)
                    ? 'اربط صفحتك'
                    : crm.metaPages
                          .where((p) => p.active)
                          .map((p) => p.name)
                          .join('، '),
              ),
              subtitle: const Text('الرسايل تدخل في العملاء وترد من هنا'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const MetaPagesPage()),
              ),
            ),
          ),
          const SectionTitle('المساعد الذكي (AI)'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: const Text('علّمه عن شغلك'),
              subtitle: const Text('يسمع الفويسات ويقترح عليك الرد'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const AssistantPage()),
              ),
            ),
          ),
          const SizedBox(height: 32),
          TextButton(
            onPressed: () async {
              final signOut = Scope.signOutOf(context);
              if (!await confirm(context, 'تخرج من الحساب؟', 'خروج')) return;
              if (!context.mounted) return;
              Navigator.pop(context);
              await signOut();
            },
            child: const Text('تسجيل خروج'),
          ),
        ],
      ),
    );
  }
}

class _AccountSheet extends StatefulWidget {
  const _AccountSheet({this.account});
  final Account? account;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  static const _colors = [
    Color(0xFF2563EB),
    Color(0xFFDB2777),
    Color(0xFFB45309),
    Color(0xFF15803D),
    Color(0xFF7C3AED),
    Color(0xFF475569),
  ];

  late final _name = TextEditingController(text: widget.account?.name);
  late Color _color = widget.account?.color ?? _colors.first;
  late WhatsAppApp _app = widget.account?.whatsApp ?? WhatsAppApp.any;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final navigator = Navigator.of(context);
    final ok = await attempt(
      context,
      () => Scope.read(context).saveAccount(widget.account?.id, {
        'name': name,
        'color': _color.toARGB32(),
        'whatsapp_app': _app.name,
      }),
    );
    if (ok) navigator.pop();
  }

  Future<void> _delete() async {
    final a = widget.account!;
    if (!await confirm(
      context,
      'تمسح أكونت ${a.name}؟ العملاء بتوعه هيفضلوا موجودين.',
      'امسح',
    )) {
      return;
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (await attempt(context, () => Scope.read(context).deleteAccount(a.id))) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _name,
        decoration: const InputDecoration(
          labelText: 'اسم الأكونت',
          hintText: 'مثلاً: كورسات',
        ),
      ),
      const SectionTitle('اللون'),
      Wrap(
        spacing: 8,
        children: [
          for (final c in _colors)
            IconButton(
              isSelected: c == _color,
              icon: CircleAvatar(backgroundColor: c, radius: 14),
              selectedIcon: CircleAvatar(
                backgroundColor: c,
                radius: 14,
                child: const Icon(Icons.check, size: 18, color: Colors.white),
              ),
              onPressed: () => setState(() => _color = c),
            ),
        ],
      ),
      const SectionTitle('بيتكلم من'),
      Wrap(
        spacing: 8,
        children: [
          for (final a in WhatsAppApp.values)
            ChoiceChip(
              label: Text(a.label),
              selected: a == _app,
              onSelected: (_) => setState(() => _app = a),
            ),
        ],
      ),
      const SizedBox(height: 16),
      FilledButton(onPressed: _save, child: const Text('حفظ')),
      if (widget.account != null)
        TextButton(onPressed: _delete, child: const Text('امسح الأكونت')),
    ],
  );
}
