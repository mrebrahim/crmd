import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../text_utils.dart';
import 'common.dart';
import 'import_page.dart';

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, this.contact, this.initial = const {}});
  final Contact? contact;

  /// What is already known about a new customer, by column name.
  final Map<String, String?> initial;

  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  static const _textFields = [
    'name',
    'phone',
    'job',
    'company',
    'email',
    'website',
    'city',
    'address',
    'deal_value',
    'about',
    'messenger',
    'instagram',
    'tiktok',
  ];

  final _form = GlobalKey<FormState>();
  late final _fields = {
    for (final f in _textFields)
      f: TextEditingController(
        text: f == 'phone' && widget.contact?.phone != null
            ? '+${widget.contact!.phone}'
            : widget.contact?.text(f) ?? widget.initial[f],
      ),
  };
  late String? _accountId =
      widget.contact?.accountId ?? widget.initial['account_id'];
  late String? _source =
      widget.contact?.text('source') ?? widget.initial['source'];
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _value(String field) {
    final v = _fields[field]!.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _pastePhone() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    if (normalizePhone(text) case final phone?) {
      _fields['phone']!.text = '+$phone';
    } else {
      toast(context, 'مفيش رقم منسوخ');
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final crm = Scope.read(context);
    final phone = _value('phone') == null
        ? null
        : normalizePhone(_value('phone')!);

    if (phone != null) {
      final existing = crm.byPhone(phone);
      if (existing != null && existing.id != widget.contact?.id) {
        final open = await confirm(
          context,
          'الرقم ده متسجل باسم ${existing.name}. تفتحه؟',
          'افتحه',
        );
        if (open && mounted) {
          Navigator.pop(context);
          openContact(context, existing.id);
        }
        return;
      }
    }

    setState(() => _saving = true);
    final isNew = widget.contact == null;
    late Contact saved;
    final ok = await attempt(context, () async {
      saved = await crm.saveContact(widget.contact?.id, {
        for (final f in _textFields) f: _value(f),
        'phone': phone,
        'deal_value': _value('deal_value') == null
            ? null
            : num.parse(latinDigits(_value('deal_value')!)),
        for (final f in ['messenger', 'instagram', 'tiktok'])
          f: profileHandle(_fields[f]!.text),
        'account_id': _accountId,
        'source': _source,
        'wa_name': ?widget.initial['wa_name'],
      });
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    Navigator.pop(context);
    if (isNew && widget.initial.isEmpty) openContact(context, saved.id);
  }

  Widget _field(
    String field,
    String label, {
    TextInputType? keyboard,
    bool ltr = false,
    int maxLines = 1,
    Widget? suffix,
    String? helper,
    String? Function(String v)? check,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      controller: _fields[field],
      keyboardType: keyboard,
      textDirection: ltr ? TextDirection.ltr : null,
      minLines: 1,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        suffixIcon: suffix,
      ),
      validator: (v) {
        final text = (v ?? '').trim();
        if (field == 'name') return text.isEmpty ? 'اكتب الاسم' : null;
        return text.isEmpty ? null : check?.call(text);
      },
    ),
  );

  String? _checkHandle(String v) =>
      profileHandle(v) == null ? 'اكتب اليوزر أو لينك البروفايل' : null;

  @override
  Widget build(BuildContext context) {
    final accounts = Scope.watch(context).accounts;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.contact == null ? 'عميل جديد' : 'تعديل'),
        actions: [
          if (widget.contact == null && widget.initial.isEmpty)
            TextButton.icon(
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('صورة أو ملف'),
              onPressed: () {
                Navigator.pop(context);
                openImport(context);
              },
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field('name', 'الاسم'),
              _field(
                'phone',
                'رقم الموبايل / الواتساب',
                keyboard: TextInputType.phone,
                ltr: true,
                helper: 'لو مش مصري اكتبه بكود الدولة، زي \u2066+966\u2069',
                suffix: IconButton(
                  tooltip: 'الصق الرقم',
                  icon: const Icon(Icons.content_paste),
                  onPressed: _pastePhone,
                ),
                check: (v) =>
                    normalizePhone(v) == null ? 'الرقم مش مظبوط' : null,
              ),
              _field('job', 'شغال في إيه'),
              if (accounts.isNotEmpty) ...[
                const SectionTitle('الأكونت'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final a in accounts)
                      ChoiceChip(
                        label: Text(a.name),
                        selected: _accountId == a.id,
                        onSelected: (on) =>
                            setState(() => _accountId = on ? a.id : null),
                      ),
                  ],
                ),
              ],
              const SectionTitle('جه منين'),
              Wrap(
                spacing: 8,
                children: [
                  for (final s in sources)
                    ChoiceChip(
                      label: Text(s),
                      selected: _source == s,
                      onSelected: (on) =>
                          setState(() => _source = on ? s : null),
                    ),
                ],
              ),
              const SectionTitle('حساباته (اليوزر أو لينك البروفايل)'),
              _field('messenger', 'ماسنجر', ltr: true, check: _checkHandle),
              _field('instagram', 'انستجرام', ltr: true, check: _checkHandle),
              _field('tiktok', 'تيك توك', ltr: true, check: _checkHandle),
              const SectionTitle('بيانات زيادة (اختياري)'),
              _field('company', 'الشركة'),
              _field(
                'email',
                'الإيميل',
                keyboard: TextInputType.emailAddress,
                ltr: true,
              ),
              _field(
                'website',
                'الموقع',
                keyboard: TextInputType.url,
                ltr: true,
              ),
              _field('city', 'المدينة'),
              _field('address', 'العنوان'),
              _field(
                'deal_value',
                'قيمة الصفقة',
                keyboard: TextInputType.number,
                check: (v) =>
                    num.tryParse(latinDigits(v)) == null ? 'اكتب رقم' : null,
              ),
              _field('about', 'أي حاجة تانية عنه', maxLines: 5),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
