import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../text_utils.dart';
import 'common.dart';

class ContactsTab extends StatefulWidget {
  const ContactsTab({super.key});

  @override
  State<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<ContactsTab> {
  String _query = '';
  Status? _status;
  String? _accountId;

  bool _matches(Contact c) {
    if (_status != null && c.status != _status) return false;
    if (_accountId != null && c.accountId != _accountId) return false;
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
    final shown = all.where(_matches).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'اسم أو رقم أو شغل',
              isDense: true,
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final a in crm.accounts)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: FilterChip(
                    label: Text(a.name),
                    avatar: CircleAvatar(backgroundColor: a.color, radius: 6),
                    selected: _accountId == a.id,
                    showCheckmark: false,
                    onSelected: (on) =>
                        setState(() => _accountId = on ? a.id : null),
                  ),
                ),
              for (final s in Status.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: FilterChip(
                    label: Text(
                      '${s.label} ${all.where((c) => c.status == s).length}',
                    ),
                    selected: _status == s,
                    showCheckmark: false,
                    onSelected: (on) => setState(() => _status = on ? s : null),
                  ),
                ),
            ],
          ),
        ),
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
                  itemBuilder: (context, i) => _ContactCard(shown[i]),
                ),
        ),
      ],
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard(this.contact);
  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final account = Scope.watch(context).account(contact.accountId);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => openContact(context, contact.id),
        title: Text(
          contact.name,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (contact.subtitle.isNotEmpty) Text(contact.subtitle),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              children: [
                StatusBadge(contact.status),
                if (account != null) AccountBadge(account),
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
