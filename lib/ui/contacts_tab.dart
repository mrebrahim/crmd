import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../channels.dart';
import '../models.dart';
import '../store.dart';
import '../text_utils.dart';
import '../chats.dart';
import '../meta_hub.dart';
import '../wa_hub.dart';
import 'assistant_page.dart';
import 'common.dart';
import 'finder_bar.dart';
import '../finder.dart';
import '../words.dart';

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
            SectionTitle(tr('جاي منين', 'From')),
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
              SectionTitle(tr('الأكونت', 'Account')),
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
    final filter = _finder.active;
    if (filter != null && !filter.found.containsKey(c.id)) return false;
    return _finder.where(c, _query) != null;
  }

  late final Finder _finder = Scope.finderOf(context);
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _finder.load();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _type(String v) {
    setState(() => _query = v);
    if (v.trim().length > 2) _finder.index().ignore();
  }

  Future<void> _ask() async {
    final ask = _query.trim();
    if (ask.isEmpty) return openFinder(context);
    // The words were for the assistant, not to be found as they are.
    if (!aiIncluded(context)) return;
    _search.clear();
    setState(() => _query = '');
    await findWithAi(context, ask);
  }

  /// Why this customer is in the list, where the list does not show it.
  String? _why(Contact c) => [
    if (_finder.active?.found[c.id] case final f?)
      f.sure ? f.why : tr('محتمل: ${f.why}', 'Maybe: ${f.why}'),
    if (_query.trim().isNotEmpty) _finder.where(c, _query) ?? '',
  ].where((s) => s.isNotEmpty).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final all = crm.contacts;
    final hub = Scope.hubOf(context);
    final meta = Scope.metaOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([hub, meta, _finder]),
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
    // What the user looks for in plain sight comes before a word in a chat.
    final rank = {
      for (final x in shown)
        x.contact.id: _finder.active != null
            ? (_finder.active!.found[x.contact.id]!.sure ? 0 : 1)
            : _query.trim().isEmpty || _finder.where(x.contact, _query) == ''
            ? 0
            : 1,
    };
    shown.sort((a, b) {
      final by = rank[a.contact.id]!.compareTo(rank[b.contact.id]!);
      return by != 0
          ? by
          : times[b.contact.id]!.compareTo(times[a.contact.id]!);
    });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            controller: _search,
            focusNode: Scope.deskOf(context).search,
            onChanged: _type,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: tr('اسم أو رقم أو أي كلمة', 'Name, number or any word'),
              isDense: true,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('دوّر بالـ AI', 'Search with AI'),
                    icon: const Icon(Icons.auto_awesome),
                    onPressed: _finder.step == null ? _ask : null,
                  ),
                  IconButton(
                    tooltip: tr('القناة والأكونت', 'Channel and account'),
                    icon: Badge(
                      isLabelVisible: _channel != null || _accountId != null,
                      child: const Icon(Icons.tune),
                    ),
                    onPressed: () => _more(crm, all),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_query.trim().length > 2 && _finder.step == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ActionChip(
                avatar: const Icon(Icons.auto_awesome, size: 18),
                label: Text(
                  tr(
                    'دوّر بالـ AI على "${_query.trim()}"',
                    'Search with AI for "${_query.trim()}"',
                  ),
                ),
                onPressed: _ask,
              ),
            ),
          ),
        FinderBar(
          _finder,
          searching: _query.trim().length > 2,
          // All of them, whatever was looked at before.
          onSection: () => setState(() {
            _search.clear();
            _query = '';
            _status = null;
            _accountId = null;
            _channel = null;
            _contacted = null;
            _unread = false;
          }),
        ),
        // The ones used all day: always in sight, never scrolled away.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8,
              children: [
                for (final (yes, label) in [
                  (false, tr('لسه متواصلتش', 'Not contacted yet')),
                  (true, tr('اتواصلت', 'Contacted')),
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
                    tr(
                      'مش مقروء ${matching.where((x) => state(x) && unread(x)).length}',
                      'Unread ${matching.where((x) => state(x) && unread(x)).length}',
                    ),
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
                          ? tr('لسه مفيش عملاء', 'No customers yet')
                          : tr(
                              'مفيش عميل بالمواصفات دي',
                              'No customers match this',
                            ),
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
                    _why(shown[i].contact),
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
  const _ContactCard(this.contact, this.chat, this.why, {super.key});
  final Contact contact;
  final String? why;
  final Chat? chat;

  @override
  Widget build(BuildContext context) {
    final account = Scope.watch(context).account(contact.accountId);
    final channel = Channel.of(contact).firstOrNull;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: Scope.deskOf(context).contact == contact.id
          ? Theme.of(context).colorScheme.primaryContainer
          : null,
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
                contact.shownName,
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
            if (why != null)
              Text(
                why!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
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
                tooltip: callLabel,
                icon: Icon(callIcon),
                onPressed: () => callContact(context, contact),
              ),
      ),
    );
  }
}
