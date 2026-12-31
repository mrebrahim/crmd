import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../words.dart';
import 'common.dart';

/// Asked once: the AI words its replies for this business and its trade.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, this.onDone, this.onSaved});

  /// After the first time, and after a later change.
  final VoidCallback? onDone;
  final VoidCallback? onSaved;

  /// Saved as they are here; [shown] on the screen.
  static const sectors = [
    ('عقارات', Icons.apartment),
    ('عيادات وصحة', Icons.local_hospital_outlined),
    ('تعليم وكورسات', Icons.school_outlined),
    ('مطاعم وكافيهات', Icons.restaurant),
    ('ملابس وموضة', Icons.checkroom),
    ('تجميل وعناية', Icons.spa_outlined),
    ('متجر أونلاين', Icons.shopping_bag_outlined),
    ('سيارات', Icons.directions_car_outlined),
    ('سياحة وسفر', Icons.flight_takeoff),
    ('تشطيب ومقاولات', Icons.construction),
    ('تسويق وخدمات', Icons.campaign_outlined),
  ];
  static const other = 'مجال تاني';

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  late final _billing = Scope.read(context).billing!;
  late final _business = TextEditingController(text: _billing.business);
  late final bool _listed = OnboardingPage.sectors.any(
    (s) => s.$1 == _billing.sector,
  );
  late String? _sector = _billing.sector == null || _listed
      ? _billing.sector
      : OnboardingPage.other;
  late final _otherSector = TextEditingController(
    text: _listed ? null : _billing.sector,
  );
  bool _busy = false;

  @override
  void dispose() {
    _business.dispose();
    _otherSector.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final business = _business.text.trim();
    final sector = _sector == OnboardingPage.other
        ? _otherSector.text.trim()
        : _sector ?? '';
    if (business.isEmpty || sector.isEmpty) {
      toast(
        context,
        tr(
          'اكتب اسم شغلك واختار المجال',
          'Enter your business name and choose what you do',
        ),
      );
      return;
    }
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => Scope.read(context).saveProfile(business, sector),
    );
    if (ok) return (widget.onDone ?? widget.onSaved)?.call();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('عرفني على شغلك', 'Tell us about your business')),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr(
            'عشان نظبط التطبيق والردود على مجالك.',
            'So we can fit the app and the replies to what you do.',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _business,
          maxLength: 60,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: tr('اسم الشركة أو النشاط', 'Company or business name'),
            counterText: '',
          ),
        ),
        SectionTitle(tr('مجالك', 'What you do')),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (name, icon) in [
              ...OnboardingPage.sectors,
              (OnboardingPage.other, Icons.more_horiz),
            ])
              ChoiceChip(
                avatar: Icon(icon, size: 18),
                label: Text(shown(name)),
                showCheckmark: false,
                selected: _sector == name,
                onSelected: (_) => setState(() => _sector = name),
              ),
          ],
        ),
        if (_sector == OnboardingPage.other) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _otherSector,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: tr('اكتب مجالك', 'Write what you do'),
              counterText: '',
            ),
          ),
        ],
      ],
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.all(16),
      child: FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(
          widget.onDone == null
              ? tr('حفظ', 'Save')
              : tr('يلا نبدأ', "Let's start"),
        ),
      ),
    ),
  );
}
