import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../platform/device.dart';
import 'ai_key_page.dart';
import 'assistant_page.dart';
import 'brand.dart';
import 'common.dart';
import 'meta_page.dart';
import 'onboarding.dart';
import 'plan_page.dart';
import 'quote_pages.dart';
import 'watch_card.dart';

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!Scope.deskOf(context).touring)
            BrandPanel(
              onTap: () => openPlans(context),
              child: Row(
                children: [
                  Icon(
                    crm.pro ? Icons.workspace_premium : Icons.rocket_launch,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          crm.pro ? 'Unlimited' : 'النسخة المجانية',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          crm.pro
                              ? 'أرقام وصفحات من غير حد'
                              : 'أرقام أكتر وماسنجر وانستجرام مع Unlimited',
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          if (crm.billing?.admin ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: const Text('تحويلات انستاباي'),
                  subtitle: Text('مستنية مراجعة: ${crm.billing!.waiting}'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const PaymentsPage(),
                    ),
                  ),
                ),
              ),
            ),
          if (crm.billing!.admin)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('مفتاح الـ AI'),
                  subtitle: const Text('بيشغل الـ AI لكل المشتركين'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const AiKeyPage()),
                  ),
                ),
              ),
            ),
          const SectionTitle('أرقام الواتساب'),
          const Text('كل أكونت ليه رقم واتساب، زي فرع أو قسم أو خط منتجات.'),
          const SizedBox(height: 12),
          for (final a in crm.accounts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: a.color, radius: 10),
                  title: Text(a.name),
                  subtitle: Text(
                    crm.isLive(a.id) ? a.whatsApp.label : 'واقف لحد ما تشترك',
                  ),
                  onTap: () =>
                      showSheet<void>(context, _AccountSheet(account: a)),
                ),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => crm.canAddAccount
                ? showSheet<void>(context, const _AccountSheet())
                : openPlans(context),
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
              subtitle: Text(
                crm.pro
                    ? 'الرسايل تدخل في العملاء وترد من هنا'
                    : 'متاح مع Unlimited',
              ),
              onTap: () => crm.pro
                  ? Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const MetaPagesPage(),
                      ),
                    )
                  : openPlans(context),
            ),
          ),
          if (!onDesktop) const SectionTitle('إشعار لما العميل يرد'),
          if (!onDesktop) const WatchSettings(),
          const SectionTitle('عروض الأسعار'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.request_quote_outlined),
              title: const Text('عروض الأسعار وبيانات الشركة'),
              subtitle: const Text('PDF باللوجو بتاعك في ثواني'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const QuotesPage()),
              ),
            ),
          ),
          const SectionTitle('المساعد الذكي (AI)'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: const Text('علّمه عن شغلك'),
              subtitle: Text(
                crm.pro
                    ? 'يفهم الفويسات والصور والـ PDF ويقترح الرد'
                    : 'متاح مع Unlimited',
              ),
              onTap: () {
                if (!aiIncluded(context)) return;
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const AssistantPage(),
                  ),
                );
              },
            ),
          ),
          const SectionTitle('حسابك'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: Text(crm.billing?.business ?? ''),
              subtitle: Text(crm.billing?.sector ?? ''),
              trailing: const Icon(Icons.edit_outlined, size: 20),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const _ProfilePage()),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => attempt(
              context,
              () => Scope.launcherOf(context).open(Brand.privacy),
            ),
            child: const Text('سياسة الخصوصية'),
          ),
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
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () async {
              final signOut = Scope.signOutOf(context);
              if (!await confirm(
                context,
                'تمسح حسابك؟ كل عملاءك ومتابعاتك ورسايلك هتتمسح نهائي ومش '
                    'هترجع، وأي مدة باقية في اشتراكك هتضيع.',
                'امسح كل حاجة',
              )) {
                return;
              }
              if (!context.mounted) return;
              if (!await attempt(context, () => crm.deleteMe())) return;
              if (context.mounted) Navigator.pop(context);
              await signOut();
            },
            child: const Text('امسح حسابي'),
          ),
        ],
      ),
    );
  }
}

class _ProfilePage extends StatelessWidget {
  const _ProfilePage();

  @override
  Widget build(BuildContext context) =>
      OnboardingPage(onSaved: () => Navigator.pop(context));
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
          hintText: 'مثلاً: فرع المعادي',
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
