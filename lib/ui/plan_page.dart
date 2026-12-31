import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../billing.dart';
import '../text_utils.dart';
import '../words.dart';
import 'brand.dart';
import 'common.dart';

void openPlans(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const PlanPage()),
);

class PlanPage extends StatefulWidget {
  const PlanPage({super.key});

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  Plan _plan = Plan.year;

  /// Paying happens in the browser, so look again when the user is back.
  late final _lifecycle = AppLifecycleListener(onResume: _refresh);

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await Scope.read(context).loadBilling();
    } catch (e) {
      debugPrint('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final billing = Scope.watch(context).billing!;
    return Scaffold(
      appBar: AppBar(title: Text(tr('الاشتراك', 'Subscription'))),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: billing.pro ? _paid(billing) : _offer(billing),
        ),
      ),
    );
  }

  List<Widget> _paid(Billing billing) => [
    BrandPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.workspace_premium, size: 32),
          const SizedBox(height: 8),
          Text(
            tr('أنت على Unlimited', "You're on Unlimited"),
            style: _title(context),
          ),
          Text(
            billing.source == 'gift'
                ? tr('مفتوح ليك من غير دفع', 'Open for you at no cost')
                : billing.renews
                ? tr('بيتجدد لوحده', 'Renews automatically')
                : tr(
                    'شغال لحد ${DateFormat('d MMMM y', language.value.name).format(billing.until!)}',
                    'Active until '
                        '${DateFormat('d MMMM y', language.value.name).format(billing.until!)}',
                  ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    if (billing.source == 'stripe' && billing.portalLink != null)
      OutlinedButton(
        onPressed: () => attempt(
          context,
          () => Scope.launcherOf(context).open(billing.portalLink!),
        ),
        child: Text(
          tr('الفواتير أو إلغاء الاشتراك', 'Invoices or cancel subscription'),
        ),
      ),
    if (billing.source == 'instapay') ...[
      Text(
        tr(
          'لو جددت دلوقتي، المدة الجديدة هتتضاف على اللي فاضلك.',
          'If you renew now, the new period is added to what you have left.',
        ),
      ),
      const SizedBox(height: 12),
      _picker(),
      const SizedBox(height: 12),
      ..._instapay(billing),
    ],
  ];

  TextStyle? _title(BuildContext context) =>
      Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w700, color: Colors.white);

  List<Widget> _offer(Billing billing) => [
    BrandPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'كل أرقامك وصفحاتك في مكان واحد',
              'All your numbers and pages in one place',
            ),
            style: _title(context),
          ),
          const SizedBox(height: 8),
          Perk(tr('أرقام واتساب من غير حد', 'Unlimited WhatsApp numbers')),
          Perk(
            tr(
              'ماسنجر وانستجرام لكل صفحاتك',
              'Messenger and Instagram for all your pages',
            ),
          ),
          Perk(
            tr(
              'مساعد ذكي يفهم الفويسات والصور والـ PDF ويقترح الرد',
              'An AI assistant that understands voice notes, pictures and '
                  'PDFs, and suggests replies',
            ),
          ),
          Perk(
            tr(
              'صوّر ورقة أرقام تتحول لعملاء',
              'Take a picture of a list of numbers and turn it into customers',
            ),
          ),
          Perk(tr('كل اللي في المجاني', 'Everything in Free')),
        ],
      ),
    ),
    const SizedBox(height: 16),
    _picker(),
    const SizedBox(height: 16),
    if (billing.checkout(_plan) case final link?)
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Brand.coral,
          foregroundColor: const Color(0xFF3A1200),
        ),
        onPressed: () =>
            attempt(context, () => Scope.launcherOf(context).open(link)),
        icon: const Icon(Icons.credit_card),
        label: Text(
          tr('ادفع \$${_plan.usd} بالكارت', 'Pay \$${_plan.usd} by card'),
        ),
      ),
    const SizedBox(height: 8),
    ..._instapay(billing),
    const SizedBox(height: 8),
    Text(
      tr(
        'الدفع بالكارت بيتجدد لوحده، وتقدر تلغيه في أي وقت.',
        'Card payments renew automatically, and you can cancel any time.',
      ),
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 4),
    Text(
      tr(
        'الـ AI ليه حد استخدام شهري بيكفي الشغل العادي، وبيتجدد أول كل شهر.',
        'AI has a monthly limit that covers normal work. It resets on the 1st.',
      ),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12),
    ),
    SectionTitle(tr('أنت دلوقتي على المجاني', "You're on the free plan")),
    Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            Perk(tr('رقم واتساب واحد', 'One WhatsApp number')),
            Perk(
              tr(
                'عملاء ومتابعات وتذكيرات من غير حد',
                'Unlimited customers, follow-ups and reminders',
              ),
            ),
            Perk(tr('رسايل جاهزة ورسايل جماعية', 'Templates and broadcasts')),
            Perk(
              tr('عروض أسعار PDF باللوجو بتاعك', 'PDF quotes with your logo'),
            ),
            Perk(
              tr(
                'استيراد عملاء من Excel و CSV',
                'Import customers from Excel and CSV',
              ),
            ),
          ],
        ),
      ),
    ),
  ];

  Widget _picker() => Row(
    children: [
      for (final p in [Plan.year, Plan.month]) ...[
        if (p == Plan.month) const SizedBox(width: 12),
        Expanded(
          child: _PlanCard(
            plan: p,
            selected: p == _plan,
            onTap: () => setState(() => _plan = p),
          ),
        ),
      ],
    ],
  );

  List<Widget> _instapay(Billing billing) => [
    if (billing.payment == 'waiting')
      Card(
        child: ListTile(
          leading: Icon(Icons.hourglass_top),
          title: Text(
            tr(
              'تحويلك وصلنا وبيتراجع',
              'We got your transfer and are reviewing it',
            ),
          ),
          subtitle: Text(
            tr(
              'أول ما يتأكد، Unlimited هيتفعل لوحده',
              "Unlimited turns on automatically once it's confirmed",
            ),
          ),
        ),
      )
    else ...[
      if (billing.payment == 'refused')
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            tr(
              'التحويل اللي بعته ملقيناهوش. راجع الرقم المرجعي وابعته تاني.',
              "We couldn't find your transfer. Check the reference number "
                  "and send it again.",
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (billing.instapayLink != null || billing.instapayPhone != null)
        OutlinedButton.icon(
          onPressed: () =>
              showSheet<void>(context, _InstapaySheet(plan: _plan)),
          icon: const Icon(Icons.account_balance_outlined),
          label: Text(tr('ادفع بانستاباي', 'Pay with InstaPay')),
        ),
    ],
  ];
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.selected,
    required this.onTap,
  });
  final Plan plan;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final year = plan == Plan.year;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.primaryContainer : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(plan.label, style: text.titleSmall),
                Text(
                  '\$${plan.usd}',
                  style: text.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(plan.per),
                Text(
                  year
                      ? tr(
                          'بدل \$${Plan.yearByMonth}',
                          'Instead of \$${Plan.yearByMonth}',
                        )
                      : '',
                  style: TextStyle(
                    decoration: TextDecoration.lineThrough,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InstapaySheet extends StatefulWidget {
  const _InstapaySheet({required this.plan});
  final Plan plan;

  @override
  State<_InstapaySheet> createState() => _InstapaySheetState();
}

class _InstapaySheetState extends State<_InstapaySheet> {
  final _sender = TextEditingController();
  final _reference = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _sender.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final sender = _sender.text.trim(), reference = _reference.text.trim();
    if (sender.isEmpty || reference.isEmpty) return;
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => Scope.read(context).reportPayment(widget.plan, sender, reference),
    );
    if (ok) return navigator.pop();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final billing = Scope.watch(context).billing!;
    final egp = billing.egp(widget.plan);
    final price = egp == null
        ? tr(
            'اللي يساوي \$${widget.plan.usd} بالجنيه بسعر البنك النهارده',
            "\$${widget.plan.usd} in Egyptian pounds at today's bank rate",
          )
        : tr(
            '${NumberFormat('#,###', 'en').format(egp)} جنيه',
            'EGP ${NumberFormat('#,###', 'en').format(egp)}',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'اشتراك ${widget.plan.label}',
            '${widget.plan.label} subscription',
          ),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        SectionTitle(tr('1. حوّل المبلغ', '1. Transfer the amount')),
        Text(price, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (billing.instapayLink case final link?)
          FilledButton(
            onPressed: () =>
                attempt(context, () => Scope.launcherOf(context).open(link)),
            child: Text(tr('افتح انستاباي', 'Open InstaPay')),
          ),
        if (billing.instapayPhone case final phone?)
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: phone));
              if (context.mounted) {
                toast(context, tr('الرقم اتنسخ', 'Number copied'));
              }
            },
            icon: const Icon(Icons.copy, size: 18),
            label: Text(phone, textDirection: TextDirection.ltr),
          ),
        SectionTitle(
          tr('2. ابعت بيانات التحويل', '2. Send the transfer details'),
        ),
        TextField(
          controller: _sender,
          maxLength: 100,
          decoration: InputDecoration(
            labelText: tr(
              'اسمك أو رقمك في انستاباي',
              'Your name or number on InstaPay',
            ),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reference,
          maxLength: 100,
          keyboardType: TextInputType.visiblePassword,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: tr('الرقم المرجعي للتحويل', 'Transfer reference number'),
            counterText: '',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: Text(tr('حوّلت، راجعوا الدفع', "I've paid, please review")),
        ),
      ],
    );
  }
}

/// The payments an admin looks up in their own InstaPay before approving.
class PaymentsPage extends StatefulWidget {
  const PaymentsPage({super.key});

  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  late final _settings = Scope.read(context).billing!;
  late final _month = TextEditingController(
    text: _settings.egp(Plan.month)?.toString(),
  );
  late final _year = TextEditingController(
    text: _settings.egp(Plan.year)?.toString(),
  );
  List<Payment>? _payments;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _month.dispose();
    _year.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await Scope.read(context).api.waitingPayments();
      if (!mounted) return;
      setState(() {
        _failed = false;
        _payments = rows.map(Payment.fromMap).toList();
      });
      await Scope.read(context).loadBilling();
    } catch (e) {
      debugPrint('$e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _decide(Payment p, bool approve) async {
    final who = p.business ?? p.email ?? p.sender;
    if (!await confirm(
      context,
      approve
          ? tr(
              'اتأكدت إن الفلوس وصلت على انستاباي؟ هفعّل اشتراك ${p.plan.label} '
                  'لـ $who.',
              'Did you check that the money arrived on InstaPay? This turns '
                  'on the ${p.plan.label} subscription for $who.',
            )
          : tr(
              'ترفض تحويل $who؟ هيقدر يبعت البيانات تاني.',
              'Reject the transfer from $who? They can send the details again.',
            ),
      approve ? tr('وصلت، فعّل', 'It arrived, turn on') : tr('ارفض', 'Reject'),
    )) {
      return;
    }
    if (!mounted) return;
    await attempt(
      context,
      () => Scope.read(context).api.decidePayment(p.id, approve),
    );
    await _load();
  }

  Future<void> _savePrices() async {
    final month = int.tryParse(latinDigits(_month.text.trim()));
    final year = int.tryParse(latinDigits(_year.text.trim()));
    if (month == null || year == null || month <= 0 || year <= 0) {
      toast(
        context,
        tr('اكتب السعرين بالأرقام', 'Enter both prices in numbers'),
      );
      return;
    }
    final crm = Scope.read(context);
    final ok = await attempt(context, () async {
      await crm.api.saveEgpPrices(month, year);
      await crm.loadBilling();
    });
    if (ok && mounted) toast(context, tr('اتحفظ', 'Saved'));
  }

  @override
  Widget build(BuildContext context) {
    final payments = _payments;
    return Scaffold(
      appBar: AppBar(title: Text(tr('تحويلات انستاباي', 'InstaPay transfers'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (_failed)
              EmptyState(
                Icons.cloud_off,
                tr('مقدرتش أجيب التحويلات', "Couldn't load the transfers"),
                action: FilledButton(
                  onPressed: _load,
                  child: Text(tr('جرب تاني', 'Try again')),
                ),
              )
            else if (payments == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (payments.isEmpty)
              EmptyState(
                Icons.done_all,
                tr('مفيش تحويلات مستنية', 'No transfers waiting'),
              ),
            for (final p in payments ?? const <Payment>[])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.business ?? p.email ?? p.sender,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          tr(
                            'اشتراك ${p.plan.label}  ·  \$${p.plan.usd}',
                            '${p.plan.label} subscription  ·  \$${p.plan.usd}',
                          ),
                        ),
                        Text(tr('المحوّل: ${p.sender}', 'From: ${p.sender}')),
                        SelectableText(
                          tr(
                            'المرجع: ${p.reference}',
                            'Reference: ${p.reference}',
                          ),
                        ),
                        Text(formatWhen(p.createdAt)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: () => _decide(p, true),
                              child: Text(tr('وصلت', 'It arrived')),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => _decide(p, false),
                              child: Text(tr('ملقيتهاش', 'Not found')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SectionTitle(
              tr('السعر بالجنيه في انستاباي', 'InstaPay price in EGP'),
            ),
            Row(
              children: [
                for (final (label, field) in [
                  (tr('شهري', 'Monthly'), _month),
                  (tr('سنوي', 'Yearly'), _year),
                ]) ...[
                  Expanded(
                    child: TextField(
                      controller: field,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: label),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton(
                  onPressed: _savePrices,
                  child: Text(tr('حفظ', 'Save')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
