import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../store.dart';
import '../text_utils.dart';
import 'brand.dart';
import 'common.dart';
import 'result_sheet.dart';
import 'watch_card.dart';

class TodayTab extends StatelessWidget {
  const TodayTab({super.key, required this.onInbox});
  final VoidCallback onInbox;

  @override
  Widget build(BuildContext context) {
    final crm = Scope.watch(context);
    final now = DateTime.now();
    final late = <FollowUp>[], today = <FollowUp>[], next = <FollowUp>[];
    for (final f in crm.followUps) {
      if (f.dueAt.isBefore(now)) {
        late.add(f);
      } else if (daysFromToday(f.dueAt) == 0) {
        today.add(f);
      } else if (daysFromToday(f.dueAt) <= 7) {
        next.add(f);
      }
    }
    final forgotten = crm.withoutNextStep;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        BrandPanel(
          child: Row(
            children: [
              for (final (label, count) in [
                ('عليك النهارده', late.length + today.length),
                ('اتصلت', crm.callsToday),
                ('عملاء جداد', crm.inboxCount),
              ])
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '$count',
                        style: const TextStyle(
                          fontSize: 28,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(label),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const WatchOffer(),
        if (crm.inboxCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Card(
              clipBehavior: Clip.antiAlias,
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                leading: const Icon(Icons.mark_chat_unread_outlined),
                title: Text('عملاء جداد: ${crm.inboxCount}'),
                subtitle: const Text('اتصل بيهم وصنفهم'),
                onTap: onInbox,
              ),
            ),
          ),
        if (crm.contacts.isEmpty)
          const EmptyState(
            Icons.person_add_alt,
            'سجل أول عميل، وحدد هتكلمه إمتى، وأنا أفكرك بيه.',
          )
        else if (late.isEmpty && today.isEmpty)
          const EmptyState(Icons.check_circle_outline, 'مفيش حاجة عليك دلوقتي'),
        ..._section(
          crm,
          'فات معادها',
          late,
          Theme.of(context).colorScheme.error,
        ),
        ..._section(crm, 'النهارده', today),
        ..._section(crm, 'الأسبوع ده', next),
        if (forgotten.isNotEmpty) ...[
          SectionTitle('من غير خطوة جاية (${forgotten.length})'),
          for (final c in forgotten.take(20))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  title: Text(c.name),
                  subtitle: Text(
                    c.lastContactAt == null
                        ? 'لسه متكلمتوش'
                        : 'آخر تواصل ${formatWhen(c.lastContactAt!)}',
                  ),
                  trailing: TextButton(
                    onPressed: () =>
                        showSheet<void>(context, FollowUpSheet(contact: c)),
                    child: const Text('حدد معاد'),
                  ),
                  onTap: () => openContact(context, c.id),
                ),
              ),
            ),
        ],
      ],
    );
  }

  List<Widget> _section(
    Crm crm,
    String title,
    List<FollowUp> items, [
    Color? color,
  ]) => [
    if (items.isNotEmpty)
      SectionTitle('$title (${items.length})', color: color),
    for (final f in items)
      if (crm.contact(f.contactId) case final contact?)
        Padding(
          key: ValueKey(f.id),
          padding: const EdgeInsets.only(bottom: 8),
          child: FollowUpCard(followUp: f, contact: contact),
        ),
  ];
}

class FollowUpCard extends StatelessWidget {
  const FollowUpCard({
    super.key,
    required this.followUp,
    required this.contact,
    this.showContact = true,
  });
  final FollowUp followUp;
  final Contact contact;
  final bool showContact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final overdue = followUp.dueAt.isBefore(DateTime.now());
    final crm = Scope.watch(context);
    final account = crm.account(contact.accountId);
    final send = followUp.send;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: showContact ? () => openContact(context, contact.id) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(followUp.kind.icon, size: 20, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      showContact
                          ? '${followUp.kind.verb} ${contact.name}'
                          : followUp.kind.label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'امسح المتابعة',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(
                            context,
                            'تمسح المتابعة دي مع ${contact.name}؟\n'
                                '${followUp.kind.label} '
                                '${formatWhen(followUp.dueAt)}'
                                '${send == null ? '' : '\nالرسالة مش هتتبعت لوحدها.'}',
                            'امسح',
                          ) &&
                          context.mounted) {
                        await attempt(
                          context,
                          () => crm.deleteFollowUp(followUp),
                        );
                      }
                    },
                  ),
                ],
              ),
              Text(
                formatWhen(followUp.dueAt),
                style: TextStyle(color: overdue ? colors.error : null),
              ),
              if (send != null) ...[
                Text(
                  switch (send) {
                    SendState.waiting when overdue => 'لسه متبعتتش',
                    SendState.waiting => 'هتتبعت لوحدها',
                    SendState.failed => followUp.sendNote ?? 'متبعتتش',
                    _ => 'مش متأكد إنها اتبعتت. بص على الشات الأول',
                  },
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: overdue ? colors.error : colors.primary,
                  ),
                ),
                Text(
                  [
                    for (final id in followUp.templateIds)
                      crm.templates
                              .where((t) => t.id == id)
                              .firstOrNull
                              ?.title ??
                          'رسالة اتمسحت',
                  ].join('، '),
                ),
                if (overdue)
                  TextButton.icon(
                    onPressed: () => attempt(
                      context,
                      () => crm.reschedule(followUp, DateTime.now()),
                    ),
                    icon: const Icon(Icons.send),
                    label: const Text('ابعتها دلوقتي'),
                  ),
              ],
              if (followUp.note != null)
                Text(
                  followUp.note!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              if (showContact)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 6,
                    children: [
                      StatusBadge(contact.status),
                      if (account != null) AccountBadge(account),
                    ],
                  ),
                ),
              Row(
                children: [
                  // Beside a chat there is little room.
                  Expanded(
                    child: Wrap(
                      children: [
                        if (contact.phone != null)
                          TextButton.icon(
                            onPressed: () => callContact(context, contact),
                            icon: Icon(callIcon),
                            label: Text(callLabel),
                          ),
                        TextButton.icon(
                          onPressed: () => messageContact(context, contact),
                          icon: const Icon(Icons.chat_outlined),
                          label: const Text('رسالة'),
                        ),
                      ],
                    ),
                  ),

                  IconButton(
                    tooltip: 'أجل المعاد',
                    icon: const Icon(Icons.schedule),
                    onPressed: () async {
                      final at = await pickDateTime(context, followUp.dueAt);
                      if (at == null || !context.mounted) return;
                      await attempt(
                        context,
                        () => Scope.read(context).reschedule(followUp, at),
                      );
                    },
                  ),
                  if (send == null)
                    IconButton(
                      tooltip: 'خلصت',
                      icon: const Icon(Icons.check_circle_outline),
                      onPressed: () => showSheet<void>(
                        context,
                        ResultSheet(
                          contact: contact,
                          kind: followUp.kind,
                          followUp: followUp,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
