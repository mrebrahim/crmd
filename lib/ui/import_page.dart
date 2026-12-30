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
    setState(() => _busy = 'بفتح الملف');
    try {
      final files = await pick();
      for (final (i, f) in files.indexed) {
        if (!mounted) return;
        if (f.bytes.length > 8 * 1024 * 1024) {
          throw const ChatFailure('أقصى حجم للملف 8 ميجا');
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
              ? 'الـ AI بيقرا الأرقام'
              : 'الـ AI بيقرا صورة ${i + 1} من ${files.length}',
        );
        final found = await crm.findLeads(mime, f.bytes);
        if (!mounted) return;
        if (found.isEmpty) {
          toast(context, 'ملقتش أرقام. جرب صورة أوضح وأقرب');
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
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              onChanged: (_) => redraw(() {}),
              decoration: InputDecoration(
                labelText: 'الرقم',
                helperText: 'المكتوب في الأصل: \u2066${lead.written}\u2069',
                errorText: normalizePhone(phone.text) == null
                    ? 'الرقم مش مظبوط'
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: normalizePhone(phone.text) == null
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('تمام'),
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
    setState(() => _busy = 'بحفظ العملاء');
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
    toast(context, 'اتضافوا كـ Lead: $count');
    navigator.pop();
  }

  void _show(Uint8List picture) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (context) => Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(title: const Text('الصورة')),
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
            ? 'مفيش رقم سليم. دوس عدّله'
            : known.containsKey(l.phone)
            ? 'متسجل قبل كده: ${known[l.phone]!.name}'
            : seen.add(l.phone!)
            ? null
            : 'متكرر في القايمة',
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
      appBar: AppBar(title: const Text('عملاء من صورة أو ملف')),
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
                child: Text('ضيف كـ Lead (${ready.length})'),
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
            'صوّر دلوقتي',
            'ورقة مكتوبة بالإيد، كشف مطبوع، أو كارت',
            widget.picker.camera,
            true,
          ),
        (
          Icons.photo_library_outlined,
          'صور من $deviceName',
          'سكرين شوت أو صور متصورة، لحد 10 مرة واحدة',
          widget.picker.gallery,
          true,
        ),
        (
          Icons.table_chart_outlined,
          'ملف Excel أو CSV',
          ai
              ? 'بيتقرا على $deviceName من غير AI. وينفع PDF كمان'
              : 'بيتقرا على $deviceName من غير AI',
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
      const Text(
        'الصور والـ PDF بيقراهم الـ AI. '
        'هتراجع الأسماء والأرقام قبل ما يتضافوا.',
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
                        semanticLabel: 'كبّر الصورة',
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
                  label: const Text('صوّر كمان'),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _take(widget.picker.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('صور تانية'),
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
                  'عمود الاسم',
                  _columns!.name,
                  {null: 'مفيش', ..._columns!.titles.asMap()},
                  (c) => setState(() {
                    _columns!.name = c;
                    _fill();
                  }),
                ),
              ),
              Expanded(
                child: _choice<int?>(
                  'عمود الرقم',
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
                child: _choice<String?>('الأكونت', _accountId, {
                  null: 'من غير',
                  for (final a in accounts) a.id: a.name,
                }, (v) => setState(() => _accountId = v)),
              ),
            Expanded(
              child: _choice<String?>('جم منين', _source, {
                null: 'مش محدد',
                for (final s in sources) s: s,
              }, (v) => setState(() => _source = v)),
            ),
          ],
        ),
        Text(
          check == 0
              ? 'دوس على أي حد عشان تعدّله.'
              : 'فيه $check محتاجين مراجعة. دوس على كل واحد وظبط رقمه.',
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
        ? 'مش واضح. قارنه بالصورة'
        : lead.odd
        ? 'عدد الأرقام مش مظبوط'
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
      title: Text(lead.name.isEmpty ? 'من غير اسم' : lead.name),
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
