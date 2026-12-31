import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../channels.dart';
import '../chat_export.dart';
import '../models.dart';
import '../platform/device.dart';
import '../text_utils.dart';
import '../wa_hub.dart';
import '../words.dart';
import 'common.dart';
import 'contact_page.dart';

/// Whose old chat the user went to get, for when it comes back.
String? _wanted;

/// How to have WhatsApp itself hand over a whole chat.
Future<void> showOldChatSteps(
  BuildContext context,
  Contact c,
) => showSheet<void>(
  context,
  Builder(
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('هات الشات القديم', 'Bring the old chat'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        if (onDesktop) Text(tr('من موبايلك:', 'On your phone:')),
        for (final (i, step) in [
          tr(
            'افتح شات العميل في الواتساب',
            "Open the customer's chat in WhatsApp",
          ),
          tr(
            'دوس على التلات نقط ⋮ فوق، وبعدها "المزيد"، وبعدها '
                '"تصدير الدردشة" (Export chat)',
            'Tap the three dots ⋮ at the top, then "More", then "Export chat"',
          ),
          tr('اختار "بدون وسائط" (Without media)', 'Choose "Without media"'),
          if (!onDesktop)
            tr(
              'من القايمة اللي هتظهر اختار "زبونك"',
              'Choose "زبونك" (Zabonak) from the list',
            )
          else
            tr(
              'ابعت الملف للكمبيوتر ده، بالإيميل مثلاً، واختاره من هنا',
              'Send the file to this computer, by email for example, and '
                  'choose it here',
            ),
        ].indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('${i + 1}. $step'),
          ),
        const SizedBox(height: 12),
        if (onDesktop)
          FilledButton(
            onPressed: () => _fromFile(context, c),
            child: Text(tr('اختار الملف', 'Choose the file')),
          )
        else
          FilledButton(
            onPressed: () async {
              _wanted = c.id;
              final app = Scope.read(context).account(c.accountId)?.whatsApp;
              final launcher = Scope.launcherOf(context);
              final ok = !Channel.whatsapp.availableFor(c)
                  ? await attempt(
                      context,
                      () => launcher.open(Uri.parse('https://wa.me/')),
                    )
                  : await attempt(
                      context,
                      () => launcher.message(
                        c,
                        Channel.whatsapp,
                        '',
                        app ?? WhatsAppApp.any,
                      ),
                    );
              if (ok && context.mounted) Navigator.pop(context);
            },
            child: Text(tr('افتح الواتساب', 'Open WhatsApp')),
          ),
      ],
    ),
  ),
);

Future<void> _fromFile(BuildContext context, Contact c) async {
  final SharedChat? chat;
  try {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['txt', 'zip'],
    );
    if (f == null) return;
    chat = sharedFile(f.name, await f.readAsBytes());
  } catch (e) {
    debugPrint('Old chat: $e');
    if (context.mounted) {
      toast(context, tr('مقدرتش أفتح الملف', "Couldn't open the file"));
    }
    return;
  }
  if (!context.mounted) return;
  if (chat == null) {
    return toast(
      context,
      tr('مفيش شات في الملف ده', "There's no chat in this file"),
    );
  }
  _wanted = c.id;
  final navigator = Navigator.of(context)..pop();
  navigator
      .push(MaterialPageRoute<void>(builder: (_) => OldChatPage(chat!)))
      .ignore();
}

/// A chat that was shared from WhatsApp: whose it is, and into their chat.
class OldChatPage extends StatefulWidget {
  const OldChatPage(this.file, {super.key});
  final SharedChat file;

  @override
  State<OldChatPage> createState() => _OldChatPageState();
}

class _OldChatPageState extends State<OldChatPage> {
  late final _chat = ChatExport.read(widget.file);
  late String? _customer = _chat?.customer;
  final _search = TextEditingController();
  Contact? _contact;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final chat = _chat;
    if (chat == null) return;
    final crm = Scope.read(context);
    final names = {?chat.title, ...chat.senders}.map(_plain).toSet();
    final phones = {
      for (final n in {?chat.title, ...chat.senders})
        if (RegExp(r'^\D{0,2}[0-9٠-٩]').hasMatch(n)) ?normalizePhone(n),
    };
    final found = [
      for (final c in crm.contacts)
        if (names.contains(_plain(c.name)) || phones.contains(c.phone)) c,
    ];
    // Two of the same name: the user says which.
    if (found.length == 1) _contact = found.single;
    // The chat the user was sent for, unless this is clearly another one.
    if (_wanted case final id? when _contact == null) {
      _contact = crm.contact(id);
    }
    _wanted = null;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _plain(String s) =>
      latinDigits(s).replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  Future<void> _add() async {
    final contact = _contact!;
    final navigator = Navigator.of(context);
    final link = Scope.hubOf(context).chatWith(contact);
    if (link == null || link.session is! WaSession) {
      return toast(
        context,
        tr(
          'اربط الواتساب الأول وبعدها شارك الشات تاني',
          'Link WhatsApp first, then share the chat again',
        ),
      );
    }
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () => (link.session as WaSession).addOld(
        link.chatId,
        _chat!.messages(_customer),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    if (onDesktop) return openContact(context, contact.id);
    navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => ContactPage(id: contact.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    return Scaffold(
      appBar: AppBar(title: Text(tr('شات من الواتساب', 'Chat from WhatsApp'))),
      body: chat == null
          ? Center(
              child: EmptyState(
                Icons.chat_outlined,
                tr(
                  'مقدرتش أقرا شات من اللي اتشارك. من الواتساب افتح الشات واختار '
                      '"تصدير الدردشة" وبعدها "بدون وسائط".',
                  'Couldn\'t read a chat from what was shared. In WhatsApp, open '
                      'the chat and choose "Export chat", then "Without media".',
                ),
              ),
            )
          : chat.isGroup
          ? Center(
              child: EmptyState(
                Icons.groups_outlined,
                tr(
                  'ده جروب. التطبيق بياخد شات العميل الواحد بس.',
                  'This is a group. Only a chat with one customer can be added.',
                ),
              ),
            )
          : _form(context, chat),
    );
  }

  Widget _form(BuildContext context, ChatExport chat) {
    final crm = Scope.watch(context);
    final day = intl.DateFormat('d MMM y', language.value.name);
    final asked = _plain(_search.text);
    final digits = asked.replaceAll(RegExp(r'\D'), '');
    final matches = asked.isEmpty
        ? const <Contact>[]
        : crm.contacts
              .where(
                (c) =>
                    _plain(c.name).contains(asked) ||
                    digits.length > 3 &&
                        c.phone != null &&
                        localPhone(c.phone!).contains(digits),
              )
              .take(8)
              .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          chat.title ?? _customer ?? '',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(
          latinDigits(
            tr(
              '${chat.lines.length} رسالة، من ${day.format(chat.lines.first.time)}'
                  ' لحد ${day.format(chat.lines.last.time)}',
              '${many(chat.lines.length, 'message')}, from '
                  '${day.format(chat.lines.first.time)} to '
                  '${day.format(chat.lines.last.time)}',
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(tr('ضيفه لشات مين؟', 'Whose chat is this?')),
        const SizedBox(height: 8),
        if (_contact case final c?)
          Card(
            child: ListTile(
              title: Text(c.shownName),
              subtitle: c.phone == null ? null : Text(localPhone(c.phone!)),
              trailing: TextButton(
                onPressed: () => setState(() => _contact = null),
                child: Text(tr('غيّر', 'Change')),
              ),
            ),
          )
        else ...[
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: tr('اسم العميل أو رقمه', "Customer's name or number"),
              prefixIcon: Icon(Icons.search),
            ),
          ),
          for (final c in matches)
            ListTile(
              title: Text(c.shownName),
              subtitle: c.phone == null ? null : Text(localPhone(c.phone!)),
              onTap: () => setState(() => _contact = c),
            ),
        ],
        const SizedBox(height: 20),
        Text(tr('مين فيهم العميل؟', 'Which one is the customer?')),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final s in chat.senders)
              ChoiceChip(
                label: Text(s),
                selected: _customer == s,
                onSelected: (_) => setState(() => _customer = s),
              ),
            if (chat.senders.length == 1)
              ChoiceChip(
                label: Text(
                  tr('العميل مكتبش حاجة', 'The customer wrote nothing'),
                ),
                selected: _customer == null,
                onSelected: (_) => setState(() => _customer = null),
              ),
          ],
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _contact == null || _busy ? null : _add,
          child: Text(tr('ضيفه للشات', 'Add to the chat')),
        ),
        const SizedBox(height: 8),
        Text(
          onDesktop
              ? tr(
                  'بيتحفظ على الكمبيوتر ده بس.',
                  'Saved on this computer only.',
                )
              : tr('بيتحفظ على موبايلك بس.', 'Saved on your phone only.'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
