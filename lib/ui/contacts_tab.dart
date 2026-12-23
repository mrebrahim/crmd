import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../channels.dart';
import '../models.dart';
import '../store.dart';
import '../text_utils.dart';
import '../chats.dart';
import '../meta_hub.dart';
import '../wa_hub.dart';
import 'common.dart';

class ContactsTab extends StatefulWidget {
  const ContactsTab({super.key, this.initialStatus});
  final Status? initialStatus;

  @override
  State<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<ContactsTab> {
  String _query = '';
  late Status? _status = widget.initialStatus;
  String? _accountId;
  Channel? _channel;

  /// Null shows both those already talked to and those who are not.
  bool? _contacted;
  bool _unread = false;

  /// The filters that are needed less often.
  Future<void> _more(Crm crm, List<Contact> all) => showSheet<void>(
    context,
    StatefulBuilder(
      builder: (context, redraw) {
        void set(VoidCallback change) {
          setState(change);
          redraw(() {});
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('جاي منين'),
            Wrap(
              spacing: 8,
              children: [
                for (final ch in Channel.values)
                  if (all.any((c) => Channel.of(c).contains(ch)))
                    FilterChip(
                      label: Text(ch.type.label),
                      avatar: Icon(ch.type.icon, color: ch.color),
                      selected: _channel == ch,
                      showCheckmark: false,
                      onSelected: (on) => set(() => _channel = on ? ch : null),
                    ),
              ],
            ),
            if (crm.accounts.isNotEmpty) ...[
              const SectionTitle('الأكونت'),
              Wrap(
                spacing: 8,
                children: [
                  for (final a in crm.accounts)
                    FilterChip(
                      label: Text(a.name),
                      avatar: CircleAvatar(backgroundColor: a.color, radius: 6),
                      selected: _accountId == a.id,
                      showCheckmark: false,
                      onSelected: (on) =>
                          set(() => _accountId = on ? a.id : null),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    ),
  );

  bool _matches(Contact c) {
    if (_status == null ? c.status == Status.ignored : c.status != _status) {
      return false;
    }
    if (_accountId != null && c.accountId != _accountId) return false;
    if (_channel != null && !Channel.of(c).contains(_channel)) return false;
    final q = latinDigits(_query).trim().toLowerCase();
    if (q.isEmpty) return true;
    final digits = q
        .replaceAll(RegExp(r'\D'), '')
        .replaceFirst(RegExp('^0+'), '');
    return [
          c.name,
          c.job,
          c.company,
          c.text('about'),
        ].any((v) => v != null && v.toLowerCase().contains(q)) ||
        (digits.length >= 3 && (c.phone?.contains(digits) ?? false));
  }

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final all = crm.contacts;
    final hub = Scope.hubOf(context);
    final meta = Scope.metaOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([hub, meta]),
      builder: (context, _) => _list(crm, hub, meta, all),
    );
  }

  Widget _list(Crm crm, WhatsAppHub hub, MetaHub meta, List<Contact> all) {
    final matching = [
      for (final c in all)
        if (_matches(c))
          (contact: c, chat: chatsWith(hub, meta, c).firstOrNull?.chat),
    ];
    bool unread(({Chat? chat, Contact contact}) x) => (x.chat?.unread ?? 0) > 0;
    // Each number is what tapping it would show next to the other choice.
    int contacted(bool yes) => matching
        .where((x) => x.contact.contacted == yes && (!_unread || unread(x)))
        .length;
    bool state(({Chat? chat, Contact contact}) x) =>
        _contacted == null || x.contact.contacted == _contacted;
    final shown = matching
        .where((x) => state(x) && (!_unread || unread(x)))
        .toList();
    // Whoever wrote or was talked to last comes first.
    DateTime at(({Chat? chat, Contact contact}) x) => [
      x.contact.createdAt,
      ?x.contact.lastContactAt,
      ?x.chat?.time,
    ].reduce((a, b) => a.isAfter(b) ? a : b);
    final times = {for (final x in shown) x.contact.id: at(x)};
    shown.sort((a, b) => times[b.contact.id]!.compareTo(times[a.contact.id]!));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'اسم أو رقم أو شغل',
              isDense: true,
              suffixIcon: IconButton(
                tooltip: 'القناة والأكونت',
                icon: Badge(
                  isLabelVisible: _channel != null || _accountId != null,
                  child: const Icon(Icons.tune),
                ),
                onPressed: () => _more(crm, all),
              ),
            ),
          ),
        ),
        // The ones used all day: always in sight, never scrolled away.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8,
              children: [
                for (final (yes, label) in const [
                  (false, 'لسه متواصلتش'),
                  (true, 'اتواصلت'),
                ])
                  FilterChip(
                    label: Text('$label ${contacted(yes)}'),
                    selected: _contacted == yes,
                    showCheckmark: false,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                    onSelected: (on) =>
                        setState(() => _contacted = on ? yes : null),
                  ),
                FilterChip(
                  label: Text(
                    'مش مقروء ${matching.where((x) => state(x) && unread(x)).length}',
                  ),
                  selected: _unread,
                  showCheckmark: false,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                  onSelected: (on) => setState(() => _unread = on),
                ),
              ],
            ),
          ),
        ),
        _chips([
          for (final s in Status.values)
            FilterChip(
              label: Text(
                '${s.label} ${all.where((c) => c.status == s).length}',
              ),
              selected: _status == s,
              showCheckmark: false,
              onSelected: (on) => setState(() => _status = on ? s : null),
            ),
        ]),
        Expanded(
          child: shown.isEmpty
              ? ListView(
                  children: [
                    EmptyState(
                      Icons.people_outline,
                      all.isEmpty
                          ? 'لسه مفيش عملاء'
                          : 'مفيش عميل بالمواصفات دي',
                    ),
                  ],
                )
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => _ContactCard(
                    shown[i].contact,
                    shown[i].chat,
                    key: ValueKey(shown[i].contact.id),
                  ),
                ),
        ),
      ],
    );
  }
}

/// One line of filters that scrolls sideways.
Widget _chips(List<Widget> chips) => SizedBox(
  height: 48,
  child: ListView.separated(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    itemCount: chips.length,
    separatorBuilder: (_, _) => const SizedBox(width: 8),
    itemBuilder: (_, i) => Center(child: chips[i]),
  ),
);

class _ContactCard extends StatelessWidget {
  const _ContactCard(this.contact, this.chat, {super.key});
  final Contact contact;
  final Chat? chat;

  @override
  Widget build(BuildContext context) {
    final account = Scope.watch(context).account(contact.accountId);
    final channel = Channel.of(contact).firstOrNull;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: channel == null
            ? null
            : CircleAvatar(
                backgroundColor: channel.color,
                foregroundColor: Colors.white,
                child: Icon(channel.type.icon, size: 22),
              ),
        onTap: () => openContact(context, contact.id),
        title: Row(
          children: [
            Expanded(
              child: Text(
                contact.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (chat != null && chat!.unread > 0)
              Badge(label: Text('${chat!.unread}')),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (contact.subtitle.isNotEmpty) Text(contact.subtitle),
            if (chat?.preview != null)
              Text(
                chat!.preview!.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (chat != null)
              Text(
                formatWhen(chat!.time),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                StatusBadge(contact.status),
                if (account != null) AccountBadge(account),
                ...ChannelBadge.of(context, contact),
              ],
            ),
          ],
        ),
        trailing: contact.phone == null
            ? null
            : IconButton(
                tooltip: 'اتصل',
                icon: const Icon(Icons.call),
                onPressed: () => callContact(context, contact),
              ),
      ),
    );
  }
}
