import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:pdf/widgets.dart' as pw show MemoryImage;
import 'package:printing/printing.dart';

import '../app.dart';
import '../models.dart';
import '../platform/device.dart';
import '../quote_pdf.dart';
import '../quotes.dart';
import '../text_utils.dart';
import '../words.dart';
import 'common.dart';
import 'templates.dart' show Attachment;

Future<T?> _open<T>(BuildContext context, Widget page) =>
    Navigator.push<T>(context, MaterialPageRoute<T>(builder: (_) => page));

/// The business's details go on every quotation, so they come first.
Future<bool> _companyKnown(BuildContext context) async =>
    Scope.read(context).company != null ||
    await _open<bool>(context, const CompanyPage()) == true;

/// Writes a new quotation and shows it. Gives the PDF back when the user
/// chose to send it in the chat they came from.
Future<Attachment?> newQuote(
  BuildContext context, {
  Contact? contact,
  bool inChat = false,
}) async {
  if (!await _companyKnown(context) || !context.mounted) return null;
  final quote = await _open<Quote>(context, _QuoteForm(contact: contact));
  if (quote == null || !context.mounted) return null;
  return openQuote(context, quote, inChat: inChat);
}

Future<Attachment?> openQuote(
  BuildContext context,
  Quote quote, {
  bool inChat = false,
}) async {
  if (!await _companyKnown(context) || !context.mounted) return null;
  return _open<Attachment>(context, _QuotePage(quote, inChat: inChat));
}

/// From inside a chat: an earlier quotation of this customer, or a new one.
Future<Attachment?> pickQuote(BuildContext context, Contact contact) async {
  final before = Scope.read(context).quotesOf(contact.id);
  if (before.isEmpty) return newQuote(context, contact: contact, inChat: true);
  final picked = await showSheet<(Quote?,)>(
    context,
    Builder(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, (null,)),
            icon: const Icon(Icons.add),
            label: Text(tr('عرض سعر جديد', 'New quote')),
          ),
          SectionTitle(
            tr('عروض اتعملت له قبل كده', 'Earlier quotes for this customer'),
          ),
          for (final q in before)
            QuoteTile(q, onTap: () => Navigator.pop(context, (q,))),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return null;
  return switch (picked.$1) {
    final q? => openQuote(context, q, inChat: true),
    _ => newQuote(context, contact: contact, inChat: true),
  };
}

class QuoteTile extends StatelessWidget {
  const QuoteTile(this.quote, {super.key, required this.onTap});
  final Quote quote;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(Icons.request_quote_outlined),
        title: Text(quote.customer),
        subtitle: Text(
          tr(
            'رقم ${quote.number}  ·  ${formatWhen(quote.createdAt)}',
            'No. ${quote.number}  ·  ${formatWhen(quote.createdAt)}',
          ),
        ),
        trailing: Text(
          '${amount(quote.sums.total)} '
          '${Scope.read(context).company?.currency ?? ''}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        onTap: onTap,
      ),
    ),
  );
}

/// Every quotation, newest first.
class QuotesPage extends StatelessWidget {
  const QuotesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final quotes = Scope.watch(context).quotes;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('عروض الأسعار', 'Quotes')),
        actions: [
          IconButton(
            tooltip: tr('بيانات الشركة', 'Company details'),
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () => _open<bool>(context, const CompanyPage()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => newQuote(context),
        icon: const Icon(Icons.add),
        label: Text(tr('عرض سعر جديد', 'New quote')),
      ),
      body: quotes.isEmpty
          ? Center(
              child: EmptyState(
                Icons.request_quote_outlined,
                tr(
                  'اكتب البنود والأسعار، ويطلع لك عرض سعر PDF باللوجو بتاعك '
                      'جاهز للإرسال.',
                  'Add the items and prices to get a PDF quote with your logo, '
                      'ready to send.',
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: quotes.length,
              itemBuilder: (context, i) => QuoteTile(
                quotes[i],
                onTap: () => openQuote(context, quotes[i]),
              ),
            ),
    );
  }
}

/// What stands at the top of the quotations.
class CompanyPage extends StatefulWidget {
  const CompanyPage({super.key});

  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage> {
  late final _crm = Scope.read(context);
  late final _old = _crm.company;
  late final _name = TextEditingController(
    text: _old?.name ?? _crm.billing?.business,
  );
  late final _address = TextEditingController(text: _old?.address);
  late final _phone = TextEditingController(text: _old?.phone);
  late final _email = TextEditingController(text: _old?.email);
  late final _tax = TextEditingController(text: _old?.taxNumber);
  late final _currency = TextEditingController(text: _old?.currency ?? 'جنيه');
  late final _terms = TextEditingController(text: _old?.terms);

  Uint8List? _logo;
  Attachment? _newLogo;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _crm
        .logo()
        .then((bytes) {
          if (mounted && _newLogo == null) setState(() => _logo = bytes);
        })
        .catchError((Object e) => debugPrint('$e'));
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _address,
      _phone,
      _email,
      _tax,
      _currency,
      _terms,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickLogo() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      // Fails here, and not later, if it cannot go into the PDF.
      pw.MemoryImage(bytes);
      if (!mounted) return;
      setState(() {
        _logo = bytes;
        _newLogo = (
          name: file.name,
          mime: lookupMimeType(file.name, headerBytes: bytes) ?? 'image/png',
          bytes: bytes,
        );
      });
    } catch (e) {
      debugPrint('$e');
      if (mounted) {
        toast(
          context,
          tr(
            'مقدرتش أفتح الصورة. جرب PNG أو JPG',
            "Couldn't open the picture. Try PNG or JPG",
          ),
        );
      }
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _currency.text.trim().isEmpty) {
      return toast(
        context,
        tr('اكتب اسم الشركة والعملة', 'Enter the company name and currency'),
      );
    }
    String? text(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => _crm.saveCompany({
        'name': text(_name),
        'address': text(_address),
        'phone': text(_phone),
        'email': text(_email),
        'tax_number': text(_tax),
        'currency': text(_currency),
        'terms': text(_terms),
      }, _newLogo),
    );
    if (ok) return navigator.pop(true);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('بيانات الشركة', 'Company details'))),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(
          tr(
            'بتتكتب مرة واحدة، وبتطلع لوحدها على كل عرض سعر.',
            'You write this once and it appears on every quote.',
          ),
        ),
        const SizedBox(height: 16),
        Row(
          spacing: 16,
          children: [
            Container(
              width: 84,
              height: 84,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: _logo == null
                  ? const Icon(Icons.image_outlined, color: Colors.grey)
                  : Image.memory(_logo!, fit: BoxFit.contain),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : _pickLogo,
                child: Text(
                  _logo == null
                      ? tr('اختار اللوجو', 'Choose logo')
                      : tr('غيّر اللوجو', 'Change logo'),
                ),
              ),
            ),
          ],
        ),
        for (final (label, field, type, length) in [
          (tr('اسم الشركة', 'Company name'), _name, TextInputType.text, 200),
          (
            tr('العنوان', 'Address'),
            _address,
            TextInputType.streetAddress,
            500,
          ),
          (tr('التليفون', 'Phone'), _phone, TextInputType.phone, 200),
          (tr('الإيميل', 'Email'), _email, TextInputType.emailAddress, 200),
          (
            tr('رقم التسجيل الضريبي (لو فيه)', 'Tax number (if any)'),
            _tax,
            TextInputType.visiblePassword,
            100,
          ),
          (tr('العملة', 'Currency'), _currency, TextInputType.text, 20),
          (
            tr(
              'شروط ثابتة تحت كل عرض (لو فيه)',
              'Terms shown under every quote (if any)',
            ),
            _terms,
            TextInputType.multiline,
            3000,
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextField(
              controller: field,
              keyboardType: type,
              maxLength: length,
              minLines: field == _terms ? 3 : 1,
              maxLines: field == _terms ? 8 : 1,
              decoration: InputDecoration(labelText: label, counterText: ''),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? tr('ثواني', 'One moment') : tr('حفظ', 'Save')),
        ),
      ],
    ),
  );
}

/// The boxes of one item while it is being written.
class _Line {
  _Line([QuoteItem? item])
    : name = TextEditingController(text: item?.name),
      quantity = TextEditingController(text: plain(item?.quantity ?? 1)),
      price = TextEditingController(
        text: item == null ? '' : plain(item.price),
      );

  final TextEditingController name;
  final TextEditingController quantity;
  final TextEditingController price;
  final focus = FocusNode();

  bool get empty => name.text.trim().isEmpty && price.text.trim().isEmpty;

  /// Null while something is missing in it.
  QuoteItem? get item {
    final q = parseNumber(quantity.text), p = parseNumber(price.text);
    final n = name.text.trim();
    return n.isEmpty || q == null || q == 0 || p == null
        ? null
        : QuoteItem(n, q, p);
  }

  void dispose() {
    name.dispose();
    quantity.dispose();
    price.dispose();
    focus.dispose();
  }
}

class _QuoteForm extends StatefulWidget {
  const _QuoteForm({this.quote, this.contact});
  final Quote? quote;
  final Contact? contact;

  @override
  State<_QuoteForm> createState() => _QuoteFormState();
}

class _QuoteFormState extends State<_QuoteForm> {
  late final _crm = Scope.read(context);
  late final _old = widget.quote;
  late final _customer = TextEditingController(
    text: _old?.customer ?? widget.contact?.name,
  );
  late final _lines = [
    for (final i in _old?.items ?? const <QuoteItem>[]) _Line(i),
    if (_old == null) _Line(),
  ];
  late final _discount = TextEditingController(
    text: _old == null || _old.discount == 0 ? '' : plain(_old.discount),
  );
  late bool _percent = _old?.percent ?? true;
  late final _tax = TextEditingController(
    text: _old == null || _old.taxRate == 0 ? '' : plain(_old.taxRate),
  );
  late final _days = TextEditingController(
    text: _old == null
        ? '14'
        : _old.validUntil == null
        ? ''
        : '${_old.validUntil!.difference(_day(_old.createdAt)).inDays}',
  );
  late final _notes = TextEditingController(
    text: _old == null ? _crm.company?.terms : _old.notes,
  );
  bool _busy = false;

  /// In UTC, where every day has 24 hours.
  static DateTime _day(DateTime t) => DateTime.utc(t.year, t.month, t.day);

  /// Items of earlier quotations, to pick instead of typing again.
  late final _known = {
    for (final q in _crm.quotes.reversed)
      for (final i in q.items) i.name: i,
  }.values.toList();

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    for (final c in [_customer, _discount, _tax, _days, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  double _number(TextEditingController c) =>
      c.text.trim().isEmpty ? 0 : parseNumber(c.text) ?? double.nan;

  QuoteSums get _sums {
    final discount = _number(_discount), tax = _number(_tax);
    return QuoteSums(
      [for (final l in _lines) ?l.item],
      discount: discount.isNaN ? 0 : discount,
      percent: _percent,
      tax: tax.isNaN ? 0 : tax,
    );
  }

  String? get _problem {
    final lines = _lines.where((l) => !l.empty);
    final discount = _number(_discount), tax = _number(_tax);
    if (_customer.text.trim().isEmpty) {
      return tr('اكتب اسم العميل', "Enter the customer's name");
    }
    if (lines.isEmpty) {
      return tr('اكتب بند واحد على الأقل', 'Add at least one item');
    }
    if (lines.any((l) => l.item == null)) {
      return tr(
        'كل بند محتاج اسم وكمية وسعر بالأرقام',
        'Every item needs a name, a quantity and a price in numbers',
      );
    }
    if (discount.isNaN || (_percent && discount > 100)) {
      return tr('راجع الخصم', 'Check the discount');
    }
    if (_sums.off > _sums.subtotal) {
      return tr('الخصم أكبر من المجموع', 'The discount is more than the total');
    }
    if (tax.isNaN || tax > 100) {
      return tr('راجع نسبة الضريبة', 'Check the tax rate');
    }
    final days = _number(_days);
    if (days.isNaN || days > 3650 || days != days.roundToDouble()) {
      return tr('راجع عدد الأيام', 'Check the number of days');
    }
    return null;
  }

  Future<void> _save() async {
    if (_problem case final problem?) return toast(context, problem);
    final navigator = Navigator.of(context);
    final days = _days.text.trim().isEmpty ? null : _number(_days).toInt();
    final from = _day(_old?.createdAt ?? DateTime.now());
    setState(() => _busy = true);
    Quote? saved;
    await attempt(context, () async {
      saved = await _crm.saveQuote(_old, {
        if (_old == null) 'contact_id': widget.contact?.id,
        'customer': _customer.text.trim(),
        'items': [
          for (final l in _lines)
            if (l.item case final i?) i.toMap(),
        ],
        'discount': _number(_discount),
        'discount_percent': _percent,
        'tax_rate': _number(_tax),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        'valid_until': days == null
            ? null
            : from.add(Duration(days: days)).toIso8601String().substring(0, 10),
      });
    });
    if (saved != null) return navigator.pop(saved);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    if (await confirm(
      context,
      tr('تخرج من غير ما تحفظ عرض السعر؟', 'Leave without saving the quote?'),
      tr('اخرج', 'Leave'),
    )) {
      navigator.pop();
    }
  }

  Widget _box(
    String label,
    TextEditingController c, {
    bool number = true,
    String? hint,
  }) => TextField(
    controller: c,
    onChanged: (_) => setState(() {}),
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    maxLength: number ? 16 : 200,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
    ),
  );

  Widget _line(_Line l, String currency) => Padding(
    key: ObjectKey(l),
    padding: const EdgeInsets.only(bottom: 12),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(
                      'بند ${_lines.indexOf(l) + 1}',
                      'Item ${_lines.indexOf(l) + 1}',
                    ),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (_lines.length > 1)
                  IconButton(
                    tooltip: tr('شيل البند', 'Remove item'),
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () {
                      setState(() => _lines.remove(l));
                      // Its boxes are still on screen until the next frame.
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => l.dispose(),
                      );
                    },
                  ),
              ],
            ),
            RawAutocomplete<QuoteItem>(
              textEditingController: l.name,
              focusNode: l.focus,
              displayStringForOption: (i) => i.name,
              optionsBuilder: (value) {
                final text = value.text.trim();
                if (text.isEmpty) return const [];
                return _known
                    .where((i) => i.name.contains(text) && i.name != text)
                    .take(4);
              },
              onSelected: (i) => setState(() => l.price.text = plain(i.price)),
              optionsViewBuilder: (context, pick, options) => Align(
                alignment: AlignmentDirectional.topStart,
                child: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(14),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width - 56,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final i in options)
                          ListTile(
                            title: Text(i.name),
                            trailing: Text(amount(i.price)),
                            onTap: () => pick(i),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              fieldViewBuilder: (context, controller, focus, _) => TextField(
                controller: controller,
                focusNode: focus,
                onChanged: (_) => setState(() {}),
                minLines: 1,
                maxLines: 4,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: tr('البند', 'Item'),
                  hintText: tr(
                    'اسم أو كود المنتج أو الخدمة',
                    'Product or service name or code',
                  ),
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              spacing: 8,
              children: [
                Expanded(child: _box(tr('الكمية', 'Quantity'), l.quantity)),
                Expanded(
                  flex: 2,
                  child: _box(tr('سعر الوحدة', 'Unit price'), l.price),
                ),
              ],
            ),
            if (l.item case final i? when i.quantity != 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${amount(i.total)} $currency'),
              ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final currency = _crm.company?.currency ?? '';
    final sums = _sums;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done && !_busy) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _old == null
                ? tr('عرض سعر جديد', 'New quote')
                : tr(
                    'تعديل عرض رقم ${_old.number}',
                    'Edit quote no. ${_old.number}',
                  ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('الإجمالي', 'Total')),
                      Text(
                        '${amount(sums.total)} $currency',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(
                    _busy
                        ? tr('ثواني', 'One moment')
                        : tr('طلّع عرض السعر', 'Create quote'),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Not a lazy list: the boxes keep their focus while scrolling.
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _box(tr('العميل', 'Customer'), _customer, number: false),
              SectionTitle(tr('البنود', 'Items')),
              for (final l in _lines) _line(l, currency),
              OutlinedButton.icon(
                onPressed: _lines.length >= 200
                    ? null
                    : () => setState(() => _lines.add(_Line())),
                icon: const Icon(Icons.add),
                label: Text(tr('ضيف بند', 'Add item')),
              ),
              SectionTitle(
                tr('خصم وضريبة (لو فيه)', 'Discount and tax (if any)'),
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(child: _box(tr('الخصم', 'Discount'), _discount)),
                  SegmentedButton<bool>(
                    segments: [
                      const ButtonSegment(value: true, label: Text('%')),
                      ButtonSegment(value: false, label: Text(currency)),
                    ],
                    selected: {_percent},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) =>
                        setState(() => _percent = s.single),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                spacing: 8,
                children: [
                  Expanded(child: _box(tr('الضريبة %', 'Tax %'), _tax)),
                  Expanded(
                    child: _box(tr('ساري كام يوم', 'Valid for (days)'), _days),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 8,
                maxLength: 3000,
                decoration: InputDecoration(
                  labelText: tr('ملاحظات وشروط', 'Notes and terms'),
                  counterText: '',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuotePage extends StatefulWidget {
  const _QuotePage(this.quote, {required this.inChat});
  final Quote quote;

  /// Whether there is a chat waiting for it.
  final bool inChat;

  @override
  State<_QuotePage> createState() => _QuotePageState();
}

class _QuotePageState extends State<_QuotePage> {
  late Quote _quote = widget.quote;
  late Future<Uint8List> _pdf = _draw();

  Future<Uint8List> _draw() async {
    final crm = Scope.read(context);
    final logo = await crm.logo();
    if (logo == null && crm.company!.logo != null && mounted) {
      toast(
        context,
        tr(
          'اللوجو مش على $deviceName ده. ارفعه من بيانات الشركة',
          "The logo isn't on this $deviceName. Upload it from Company details",
        ),
      );
    }
    return quotePdf(_quote, crm.company!, logo);
  }

  Future<void> _edit() async {
    final saved = await _open<Quote>(context, _QuoteForm(quote: _quote));
    if (saved == null || !mounted) return;
    setState(() {
      _quote = saved;
      _pdf = _draw();
    });
  }

  Future<void> _delete() async {
    if (!await confirm(
          context,
          tr(
            'تمسح عرض السعر رقم ${_quote.number}؟',
            'Delete quote no. ${_quote.number}?',
          ),
          tr('امسح', 'Delete'),
        ) ||
        !mounted) {
      return;
    }
    final navigator = Navigator.of(context);
    if (await attempt(context, () => Scope.read(context).deleteQuote(_quote))) {
      navigator.pop();
    }
  }

  Future<void> _send() async {
    final navigator = Navigator.of(context);
    await attempt(context, () async {
      final Attachment file = (
        name: _quote.fileName,
        mime: 'application/pdf',
        bytes: await _pdf,
      );
      navigator.pop(file);
    });
  }

  Future<void> _share() => attempt(
    context,
    () async => Printing.sharePdf(bytes: await _pdf, filename: _quote.fileName),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        tr('عرض سعر رقم ${_quote.number}', 'Quote no. ${_quote.number}'),
      ),
      actions: [
        IconButton(
          tooltip: tr('تعديل', 'Edit'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: _edit,
        ),
        IconButton(
          tooltip: tr('امسح', 'Delete'),
          icon: const Icon(Icons.delete_outline),
          onPressed: _delete,
        ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          spacing: 8,
          children: [
            if (widget.inChat)
              Expanded(
                child: FilledButton.icon(
                  onPressed: _send,
                  icon: const Icon(Icons.send),
                  label: Text(tr('ابعته في الشات', 'Send in chat')),
                ),
              ),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _share,
                icon: const Icon(Icons.share_outlined),
                label: Text(tr('شارك الملف', 'Share file')),
              ),
            ),
          ],
        ),
      ),
    ),
    body: PdfPreview(
      key: ValueKey(_pdf),
      build: (_) => _pdf,
      useActions: false,
      pdfFileName: _quote.fileName,
      onError: (context, error) => EmptyState(
        Icons.picture_as_pdf_outlined,
        tr(
          'المعاينة مش شغالة هنا، بس تقدر تبعت الملف أو تشاركه.',
          "The preview doesn't work here, but you can still send or "
              "share the file.",
        ),
      ),
    ),
  );
}
