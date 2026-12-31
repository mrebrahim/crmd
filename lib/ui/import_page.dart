import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

import '../app.dart';
import '../chats.dart';
import '../leads.dart';
import '../models.dart';
import '../platform/device.dart';
import '../text_utils.dart';
import '../words.dart';
import 'assistant_page.dart';
import 'common.dart';

void openImport(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const ImportPage()),
);

typedef Picked = ({String name, Uint8List bytes});

/// Where pictures and files come from; tests have their own.
class Picker {
  const Picker();

  // Small enough to send, large enough to read handwriting.
  static const double _side = 2400;
  static const _quality = 90;

  Future<List<Picked>> _read(Iterable<XFile> files) async => [
    for (final f in files) (name: f.name, bytes: await f.readAsBytes()),
  ];

  Future<List<Picked>> camera() async => _read([
    ?await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: _side,
      maxHeight: _side,
      imageQuality: _quality,
    ),
  ]);

  Future<List<Picked>> gallery() async => _read(
    await ImagePicker().pickMultiImage(
      maxWidth: _side,
      maxHeight: _side,
      imageQuality: _quality,
      limit: 10,
    ),
  );

  Future<List<Picked>> file() async {
    final f = await FilePicker.pickFile();
    if (f == null) return const [];
    return [(name: f.name, bytes: await f.readAsBytes())];
  }

  /// A picture taken just before Android closed the app to free memory.
  Future<List<Picked>> lost() async => !onAndroid
      ? const []
      : _read((await ImagePicker().retrieveLostData()).files ?? []);
}

/// Turns a picture, an Excel file or a CSV file into customers, after the user
/// has seen what was found.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, this.picker = const Picker()});
  final Picker picker;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final _leads = <Lead>[];
  final _pictures = <Uint8List>[];
  Sheet? _table;
  Columns? _columns;
  String? _accountId;
  String? _source;

  /// What is going on, while the user has to wait.
  String? _busy;

  @override
  void initState() {
    super.initState();
    final accounts = Scope.read(context).accounts;
    if (accounts.length == 1) _accountId = accounts.single.id;
    widget.picker.lost().then((files) async {
      if (mounted && files.isNotEmpty) await _take(() async => files);
    }).ignore();
  }

  Future<void> _take(Future<List<Picked>> Function() pick) async {
    final crm = Scope.read(context);
    setState(() => _busy = tr('بفتح الملف', 'Opening the file'));
    try {
      final files = await pick();
      for (final (i, f) in files.indexed) {
        if (!mounted) return;
        if (f.bytes.length > 8 * 1024 * 1024) {
          throw ChatFailure(
            tr('أقصى حجم للملف 8 ميجا', 'Files can be up to 8 MB'),
          );
        }
        final mime =
            lookupMimeType(f.name, headerBytes: f.bytes.take(32).toList()) ??
            '';
        final picture = mime.startsWith('image/');
        if (!picture && mime != 'application/pdf') {
          final table = readTable(f.bytes);
          final columns = Columns.guess(table);
          setState(() {
            _pictures.clear();
            _table = table;
            _columns = columns;
            _fill();
          });
          continue;
        }
        if (!aiIncluded(context)) return;
        setState(
          () => _busy = files.length == 1
              ? tr('الـ AI بيقرا الأرقام', 'AI is reading the numbers')
              : tr(
                  'الـ AI بيقرا صورة ${i + 1} من ${files.length}',
                  'AI is reading picture ${i + 1} of ${files.length}',
                ),
        );
        final found = await crm.findLeads(mime, f.bytes);
        if (!mounted) return;
        if (found.isEmpty) {
          toast(
            context,
            tr(
              'ملقتش أرقام. جرب صورة أوضح وأقرب',
              'No numbers found. Try a clearer, closer picture',
            ),
          );
          continue;
        }
        _mark(found);
        setState(() {
          // Pages of the same list add up; a table before them does not.
          if (_table != null) _leads.clear();
          _table = _columns = null;
          if (picture) _pictures.add(f.bytes);
          _leads.addAll(found);
        });
      }
    } catch (e) {
      if (mounted) assistantFailed(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _fill() {
    final found = _columns!.read(_table!);
    _mark(found);
    _leads
      ..clear()
      ..addAll(found);
  }

  /// Doubtful numbers wait for the user to look at them.
  void _mark(List<Lead> found) {
    for (final l in found) {
      l.picked = !l.odd && !l.unclear;
    }
  }

  Future<void> _edit(Lead lead) async {
    final name = TextEditingController(text: lead.name);
    final phone = TextEditingController(
      text: lead.phone == null ? lead.written : localPhone(lead.phone!),
    );
    final saved = await showSheet<bool>(
      context,
      StatefulBuilder(
        builder: (context, redraw) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: name,
              decoration: InputDecoration(labelText: tr('الاسم', 'Name')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              onChanged: (_) => redraw(() {}),
              decoration: InputDecoration(
                labelText: tr('الرقم', 'Number'),
                helperText: tr(
                  'المكتوب في الأصل: \u2066${lead.written}\u2069',
                  'Written as: \u2066${lead.written}\u2069',
                ),
                errorText: normalizePhone(phone.text) == null
                    ? tr('الرقم مش مظبوط', "This number isn't right")
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: normalizePhone(phone.text) == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(tr('تمام', 'Done')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        lead
          ..name = name.text.trim()
          ..phone = normalizePhone(phone.text)
          ..unclear = false
          ..picked = true;
      });
    }
  }

  Future<void> _save(List<Lead> leads) async {
    final crm = Scope.read(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = tr('بحفظ العملاء', 'Saving customers'));
    var count = 0;
    final ok = await attempt(
      context,
      () async => count = await crm.addLeads(
        leads,
        accountId: _accountId,
        source: _source,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = null);
    if (!ok) return;
    toast(context, tr('اتضافوا كـ Lead: $count', 'Added as Leads: $count'));
    navigator.pop();
  }

  void _show(Uint8List picture) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (context) => Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(title: Text(tr('الصورة', 'Picture'))),
        body: InteractiveViewer(
          maxScale: 8,
          child: Center(child: Image.memory(picture)),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final known = {for (final c in crm.contacts) ?c.phone: c};
    final seen = <String>{};
    // Why a row cannot be added, by its place in the list.
    final blocked = [
      for (final l in _leads)
        l.phone == null
            ? tr('مفيش رقم سليم. دوس عدّله', 'No valid number. Tap to fix it')
            : known.containsKey(l.phone)
            ? tr(
                'متسجل قبل كده: ${known[l.phone]!.shownName}',
                'Already saved: ${known[l.phone]!.shownName}',
              )
            : seen.add(l.phone!)
            ? null
            : tr('متكرر في القايمة', 'Repeated in this list'),
    ];
    final ready = [
      for (final (i, l) in _leads.indexed)
        if (blocked[i] == null && l.picked) l,
    ];
    final check = [
      for (final (i, l) in _leads.indexed)
        if (l.phone == null || blocked[i] == null && (l.odd || l.unclear)) l,
    ].length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tr('عملاء من صورة أو ملف', 'Customers from a picture or file'),
        ),
      ),
      body: _busy != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 16,
                children: [const CircularProgressIndicator(), Text(_busy!)],
              ),
            )
          : _leads.isEmpty
          ? _start(crm.pro || crm.billing!.admin)
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: _leads.length + 1,
              itemBuilder: (context, i) => i == 0
                  ? _options(crm.accounts, check)
                  : _row(_leads[i - 1], blocked[i - 1]),
            ),
      bottomNavigationBar: _busy != null || _leads.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: ready.isEmpty ? null : () => _save(ready),
                child: Text(
                  tr(
                    'ضيف كـ Lead (${ready.length})',
                    'Add as Leads (${ready.length})',
                  ),
                ),
              ),
            ),
    );
  }

  Widget _start(bool ai) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      for (final (icon, title, text, pick, needsAi) in [
        if (!onDesktop)
          (
            Icons.photo_camera_outlined,
            tr('صوّر دلوقتي', 'Take a picture'),
            tr(
              'ورقة مكتوبة بالإيد، كشف مطبوع، أو كارت',
              'A handwritten page, a printed list or a card',
            ),
            widget.picker.camera,
            true,
          ),
        (
          Icons.photo_library_outlined,
          tr('صور من $deviceName', 'Pictures from this $deviceName'),
          tr(
            'سكرين شوت أو صور متصورة، لحد 10 مرة واحدة',
            'Screenshots or photos, up to 10 at a time',
          ),
          widget.picker.gallery,
          true,
        ),
        (
          Icons.table_chart_outlined,
          tr('ملف Excel أو CSV', 'Excel or CSV file'),
          ai
              ? tr(
                  'بيتقرا على $deviceName من غير AI. وينفع PDF كمان',
                  'Read on this $deviceName without AI. PDF works too',
                )
              : tr(
                  'بيتقرا على $deviceName من غير AI',
                  'Read on this $deviceName without AI',
                ),
          widget.picker.file,
          false,
        ),
      ])
        Card(
          child: ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(text),
            trailing: needsAi && !ai
                ? const Chip(label: Text('Unlimited'))
                : null,
            onTap: () {
              if (!needsAi || aiIncluded(context)) _take(pick);
            },
          ),
        ),
      const SizedBox(height: 12),
      Text(
        tr(
          'الصور والـ PDF بيقراهم الـ AI. '
              'هتراجع الأسماء والأرقام قبل ما يتضافوا.',
          "AI reads pictures and PDFs. You'll check the names and "
              "numbers before they're added.",
        ),
        textAlign: TextAlign.center,
      ),
    ],
  );

  Widget _options(List<Account> accounts, int check) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (_pictures.isNotEmpty)
          SizedBox(
            height: 88,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in _pictures)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: InkWell(
                      onTap: () => _show(p),
                      child: Image.memory(
                        p,
                        width: 88,
                        fit: BoxFit.cover,
                        cacheWidth: 264,
                        semanticLabel: tr('كبّر الصورة', 'Enlarge picture'),
                        errorBuilder: (_, _, _) => const Icon(Icons.image),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (_table == null)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _take(widget.picker.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(tr('صوّر كمان', 'Take another')),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _take(widget.picker.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(tr('صور تانية', 'Other pictures')),
                ),
              ),
            ],
          )
        else
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _choice<int?>(
                  tr('عمود الاسم', 'Name column'),
                  _columns!.name,
                  {null: tr('مفيش', 'None'), ..._columns!.titles.asMap()},
                  (c) => setState(() {
                    _columns!.name = c;
                    _fill();
                  }),
                ),
              ),
              Expanded(
                child: _choice<int?>(
                  tr('عمود الرقم', 'Number column'),
                  _columns!.phone,
                  _columns!.titles.asMap(),
                  (c) => setState(() {
                    _columns!.phone = c!;
                    _fill();
                  }),
                ),
              ),
            ],
          ),
        Row(
          spacing: 8,
          children: [
            if (accounts.isNotEmpty)
              Expanded(
                child: _choice<String?>(tr('الأكونت', 'Account'), _accountId, {
                  null: tr('من غير', 'None'),
                  for (final a in accounts) a.id: a.name,
                }, (v) => setState(() => _accountId = v)),
              ),
            Expanded(
              child: _choice<String?>(
                tr('جم منين', 'Where they came from'),
                _source,
                {
                  null: tr('مش محدد', 'Not set'),
                  for (final s in sources) s: shown(s),
                },
                (v) => setState(() => _source = v),
              ),
            ),
          ],
        ),
        Text(
          check == 0
              ? tr('دوس على أي حد عشان تعدّله.', 'Tap anyone to edit them.')
              : tr(
                  'فيه $check محتاجين مراجعة. دوس على كل واحد وظبط رقمه.',
                  '$check to check. Tap each one and fix the number.',
                ),
        ),
      ],
    ),
  );

  Widget _choice<T>(
    String label,
    T value,
    Map<T, String> choices,
    void Function(T?) onChanged,
  ) => DropdownButtonFormField<T>(
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label, isDense: true),
    items: [
      for (final MapEntry(:key, :value) in choices.entries)
        DropdownMenuItem(
          value: key,
          child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );

  Widget _row(Lead lead, String? blocked) {
    final colors = Theme.of(context).colorScheme;
    final doubt = lead.unclear
        ? tr('مش واضح. قارنه بالصورة', 'Not clear. Compare it with the picture')
        : lead.odd
        ? tr('عدد الأرقام مش مظبوط', 'Wrong number of digits')
        : null;
    final phone = lead.phone == null ? lead.written : localPhone(lead.phone!);
    return ListTile(
      enabled: blocked == null || lead.phone == null,
      leading: Checkbox(
        value: blocked == null && lead.picked,
        onChanged: blocked != null
            ? null
            : (on) => setState(() => lead.picked = on!),
      ),
      title: Text(lead.name.isEmpty ? tr('من غير اسم', 'No name') : lead.name),
      subtitle: Text.rich(
        TextSpan(
          text: '\u2066$phone\u2069',
          children: [
            if (blocked ?? doubt case final problem?)
              TextSpan(
                text: '\n$problem',
                style: lead.phone == null || blocked == null
                    ? TextStyle(color: colors.error)
                    : null,
              ),
          ],
        ),
      ),
      trailing: const Icon(Icons.edit_outlined, size: 20),
      onTap: () => _edit(lead),
    );
  }
}
