import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../platform/device.dart';
import '../words.dart';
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
      appBar: AppBar(title: Text(tr('الإعدادات', 'Settings'))),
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
                          crm.pro
                              ? 'Unlimited'
                              : tr('النسخة المجانية', 'Free plan'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          crm.pro
                              ? tr(
                                  'أرقام وصفحات من غير حد',
                                  'Unlimited numbers and pages',
                                )
                              : tr(
                                  'أرقام أكتر وماسنجر وانستجرام مع Unlimited',
                                  'More numbers, Messenger and Instagram with Unlimited',
                                ),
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
                  title: Text(tr('تحويلات انستاباي', 'InstaPay transfers')),
                  subtitle: Text(
                    tr(
                      'مستنية مراجعة: ${crm.billing!.waiting}',
                      'Waiting for review: ${crm.billing!.waiting}',
                    ),
                  ),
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
                  title: Text(tr('مفتاح الـ AI', 'AI key')),
                  subtitle: Text(
                    tr(
                      'بيشغل الـ AI لكل المشتركين',
                      'Runs AI for all subscribers',
                    ),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const AiKeyPage()),
                  ),
                ),
              ),
            ),
          SectionTitle(tr('أرقام الواتساب', 'WhatsApp numbers')),
          Text(
            tr(
              'كل أكونت ليه رقم واتساب، زي فرع أو قسم أو خط منتجات.',
              'Each account has its own WhatsApp number, like a branch, a '
                  'team or a product line.',
            ),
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
                  subtitle: Text(
                    crm.isLive(a.id)
                        ? a.whatsApp.label
                        : tr('واقف لحد ما تشترك', 'Paused until you subscribe'),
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
            label: Text(tr('ضيف أكونت', 'Add account')),
          ),
          SectionTitle(tr('ماسنجر وانستجرام', 'Messenger and Instagram')),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.forum),
              title: Text(
                !crm.metaPages.any((p) => p.active)
                    ? tr('اربط صفحتك', 'Connect your page')
                    : crm.metaPages
                          .where((p) => p.active)
                          .map((p) => p.name)
                          .join(tr('، ', ', ')),
              ),
              subtitle: Text(
                crm.pro
                    ? tr(
                        'الرسايل تدخل في العملاء وترد من هنا',
                        'Messages arrive in Customers and you reply from here',
                      )
                    : tr('متاح مع Unlimited', 'Comes with Unlimited'),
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
          if (!onDesktop)
            SectionTitle(
              tr('إشعار لما العميل يرد', 'Notify me when a customer replies'),
            ),
          if (!onDesktop) const WatchSettings(),
          SectionTitle(tr('عروض الأسعار', 'Quotes')),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.request_quote_outlined),
              title: Text(
                tr('عروض الأسعار وبيانات الشركة', 'Quotes and company details'),
              ),
              subtitle: Text(
                tr(
                  'PDF باللوجو بتاعك في ثواني',
                  'A PDF with your logo in seconds',
                ),
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const QuotesPage()),
              ),
            ),
          ),
          SectionTitle(tr('المساعد الذكي (AI)', 'AI assistant')),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: Text(tr('علّمه عن شغلك', 'Teach it about your business')),
              subtitle: Text(
                crm.pro
                    ? tr(
                        'يفهم الفويسات والصور والـ PDF ويقترح الرد',
                        'Understands voice notes, pictures and PDFs, and suggests replies',
                      )
                    : tr('متاح مع Unlimited', 'Comes with Unlimited'),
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
          SectionTitle(tr('حسابك', 'Your account')),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: Text(crm.billing?.business ?? ''),
              subtitle: Text(shown(crm.billing?.sector ?? '')),
              trailing: const Icon(Icons.edit_outlined, size: 20),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const _ProfilePage()),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!languageFixed) const LanguageButton(),
          TextButton(
            onPressed: () => attempt(
              context,
              () => Scope.launcherOf(context).open(Brand.privacy),
            ),
            child: Text(tr('سياسة الخصوصية', 'Privacy policy')),
          ),
          TextButton(
            onPressed: () async {
              final signOut = Scope.signOutOf(context);
              if (!await confirm(
                context,
                tr('تخرج من الحساب؟', 'Sign out?'),
                tr('خروج', 'Sign out'),
              )) {
                return;
              }
              if (!context.mounted) return;
              Navigator.pop(context);
              await signOut();
            },
            child: Text(tr('تسجيل خروج', 'Sign out')),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () async {
              final signOut = Scope.signOutOf(context);
              if (!await confirm(
                context,
                tr(
                  'تمسح حسابك؟ كل عملاءك ومتابعاتك ورسايلك هتتمسح نهائي ومش '
                      'هترجع، وأي مدة باقية في اشتراكك هتضيع.',
                  'Delete your account? All your customers, follow-ups and '
                      'messages will be deleted for good, and any time left on your '
                      'subscription will be lost.',
                ),
                tr('امسح كل حاجة', 'Delete everything'),
              )) {
                return;
              }
              if (!context.mounted) return;
              if (!await attempt(context, () => crm.deleteMe())) return;
              if (context.mounted) Navigator.pop(context);
              await signOut();
            },
            child: Text(tr('امسح حسابي', 'Delete my account')),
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
      tr(
        'تمسح أكونت ${a.name}؟ العملاء بتوعه هيفضلوا موجودين.',
        'Delete the account ${a.name}? Its customers will stay.',
      ),
      tr('امسح', 'Delete'),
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
        decoration: InputDecoration(
          labelText: tr('اسم الأكونت', 'Account name'),
          hintText: tr('مثلاً: فرع المعادي', 'For example: Downtown branch'),
        ),
      ),
      SectionTitle(tr('اللون', 'Color')),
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
      SectionTitle(tr('بيتكلم من', 'Uses')),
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
      FilledButton(onPressed: _save, child: Text(tr('حفظ', 'Save'))),
      if (widget.account != null)
        TextButton(
          onPressed: _delete,
          child: Text(tr('امسح الأكونت', 'Delete account')),
        ),
    ],
  );
}
