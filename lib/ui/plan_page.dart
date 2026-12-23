import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../billing.dart';
import '../text_utils.dart';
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
      appBar: AppBar(title: const Text('الاشتراك')),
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
          Text('أنت على Unlimited', style: _title(context)),
          Text(
            billing.source == 'gift'
                ? 'مفتوح ليك من غير دفع'
                : billing.renews
                ? 'بيتجدد لوحده'
                : 'شغال لحد ${DateFormat('d MMMM y', 'ar').format(billing.until!)}',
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
        child: const Text('الفواتير أو إلغاء الاشتراك'),
      ),
    if (billing.source == 'instapay') ...[
      const Text('لو جددت دلوقتي، المدة الجديدة هتتضاف على اللي فاضلك.'),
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
          Text('كل أرقامك وصفحاتك في مكان واحد', style: _title(context)),
          const SizedBox(height: 8),
          const Perk('أرقام واتساب من غير حد'),
          const Perk('ماسنجر وانستجرام لكل صفحاتك'),
          const Perk('مساعد ذكي يفهم الفويسات والصور والـ PDF ويقترح الرد'),
          const Perk('صوّر ورقة أرقام تتحول لعملاء'),
          const Perk('كل اللي في المجاني'),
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
        label: Text('ادفع \$${_plan.usd} بالكارت'),
      ),
    const SizedBox(height: 8),
    ..._instapay(billing),
    const SizedBox(height: 8),
    const Text(
      'الدفع بالكارت بيتجدد لوحده، وتقدر تلغيه في أي وقت.',
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 4),
    const Text(
      'الـ AI ليه حد استخدام شهري بيكفي الشغل العادي، وبيتجدد أول كل شهر.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12),
    ),
    const SectionTitle('أنت دلوقتي على المجاني'),
    const Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            Perk('رقم واتساب واحد'),
            Perk('عملاء ومتابعات وتذكيرات من غير حد'),
            Perk('رسايل جاهزة ورسايل جماعية'),
            Perk('عروض أسعار PDF باللوجو بتاعك'),
            Perk('استيراد عملاء من Excel و CSV'),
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
      const Card(
        child: ListTile(
          leading: Icon(Icons.hourglass_top),
          title: Text('تحويلك وصلنا وبيتراجع'),
          subtitle: Text('أول ما يتأكد، Unlimited هيتفعل لوحده'),
        ),
      )
    else ...[
      if (billing.payment == 'refused')
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'التحويل اللي بعته ملقيناهوش. راجع الرقم المرجعي وابعته تاني.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (billing.instapayLink != null || billing.instapayPhone != null)
        OutlinedButton.icon(
          onPressed: () =>
              showSheet<void>(context, _InstapaySheet(plan: _plan)),
          icon: const Icon(Icons.account_balance_outlined),
          label: const Text('ادفع بانستاباي'),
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
                  year ? 'بدل \$${Plan.yearByMonth}' : '',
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
        ? 'اللي يساوي \$${widget.plan.usd} بالجنيه بسعر البنك النهارده'
        : '${NumberFormat('#,###', 'en').format(egp)} جنيه';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'اشتراك ${widget.plan.label}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SectionTitle('1. حوّل المبلغ'),
        Text(price, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (billing.instapayLink case final link?)
          FilledButton(
            onPressed: () =>
                attempt(context, () => Scope.launcherOf(context).open(link)),
            child: const Text('افتح انستاباي'),
          ),
        if (billing.instapayPhone case final phone?)
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: phone));
              if (context.mounted) toast(context, 'الرقم اتنسخ');
            },
            icon: const Icon(Icons.copy, size: 18),
            label: Text(phone, textDirection: TextDirection.ltr),
          ),
        const SectionTitle('2. ابعت بيانات التحويل'),
        TextField(
          controller: _sender,
          maxLength: 100,
          decoration: const InputDecoration(
            labelText: 'اسمك أو رقمك في انستاباي',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reference,
          maxLength: 100,
          keyboardType: TextInputType.visiblePassword,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(
            labelText: 'الرقم المرجعي للتحويل',
            counterText: '',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: const Text('حوّلت، راجعوا الدفع'),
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
          ? 'اتأكدت إن الفلوس وصلت على انستاباي؟ هفعّل اشتراك ${p.plan.label} '
                'لـ $who.'
          : 'ترفض تحويل $who؟ هيقدر يبعت البيانات تاني.',
      approve ? 'وصلت، فعّل' : 'ارفض',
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
      toast(context, 'اكتب السعرين بالأرقام');
      return;
    }
    final crm = Scope.read(context);
    final ok = await attempt(context, () async {
      await crm.api.saveEgpPrices(month, year);
      await crm.loadBilling();
    });
    if (ok && mounted) toast(context, 'اتحفظ');
  }

  @override
  Widget build(BuildContext context) {
    final payments = _payments;
    return Scaffold(
      appBar: AppBar(title: const Text('تحويلات انستاباي')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (_failed)
              EmptyState(
                Icons.cloud_off,
                'مقدرتش أجيب التحويلات',
                action: FilledButton(
                  onPressed: _load,
                  child: const Text('جرب تاني'),
                ),
              )
            else if (payments == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (payments.isEmpty)
              const EmptyState(Icons.done_all, 'مفيش تحويلات مستنية'),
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
                        Text('اشتراك ${p.plan.label}  ·  \$${p.plan.usd}'),
                        Text('المحوّل: ${p.sender}'),
                        SelectableText('المرجع: ${p.reference}'),
                        Text(formatWhen(p.createdAt)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: () => _decide(p, true),
                              child: const Text('وصلت'),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => _decide(p, false),
                              child: const Text('ملقيتهاش'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SectionTitle('السعر بالجنيه في انستاباي'),
            Row(
              children: [
                for (final (label, field) in [
                  ('شهري', _month),
                  ('سنوي', _year),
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
                FilledButton(onPressed: _savePrices, child: const Text('حفظ')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
