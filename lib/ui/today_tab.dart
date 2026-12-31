import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../store.dart';
import '../text_utils.dart';
import '../words.dart';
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
                (tr('عليك النهارده', 'Due today'), late.length + today.length),
                (tr('اتصلت', 'I called'), crm.callsToday),
                (tr('عملاء جداد', 'New customers'), crm.inboxCount),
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
                title: Text(
                  tr(
                    'عملاء جداد: ${crm.inboxCount}',
                    'New customers: ${crm.inboxCount}',
                  ),
                ),
                subtitle: Text(
                  tr('اتصل بيهم وصنفهم', 'Call them and set their status'),
                ),
                onTap: onInbox,
              ),
            ),
          ),
        if (crm.contacts.isEmpty)
          EmptyState(
            Icons.person_add_alt,
            tr(
              'سجل أول عميل، وحدد هتكلمه إمتى، وأنا أفكرك بيه.',
              "Add your first customer and choose when to talk to them. "
                  "We'll remind you.",
            ),
          )
        else if (late.isEmpty && today.isEmpty)
          EmptyState(
            Icons.check_circle_outline,
            tr('مفيش حاجة عليك دلوقتي', 'Nothing due right now'),
          ),
        ..._section(
          crm,
          tr('فات معادها', 'Overdue'),
          late,
          Theme.of(context).colorScheme.error,
        ),
        ..._section(crm, tr('النهارده', 'Today'), today),
        ..._section(crm, tr('الأسبوع ده', 'This week'), next),
        if (forgotten.isNotEmpty) ...[
          SectionTitle(
            tr(
              'من غير خطوة جاية (${forgotten.length})',
              'No next step (${forgotten.length})',
            ),
          ),
          for (final c in forgotten.take(20))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  title: Text(c.shownName),
                  subtitle: Text(
                    c.lastContactAt == null
                        ? tr('لسه متكلمتوش', 'No contact yet')
                        : tr(
                            'آخر تواصل ${formatWhen(c.lastContactAt!)}',
                            'Last contact ${formatWhen(c.lastContactAt!)}',
                          ),
                  ),
                  trailing: TextButton(
                    onPressed: () =>
                        showSheet<void>(context, FollowUpSheet(contact: c)),
                    child: Text(tr('حدد معاد', 'Set a time')),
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
                          ? '${followUp.kind.verb} ${contact.shownName}'
                          : followUp.kind.label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('امسح المتابعة', 'Delete follow-up'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(
                            context,
                            tr(
                              'تمسح المتابعة دي مع ${contact.shownName}؟\n'
                                  '${followUp.kind.label} '
                                  '${formatWhen(followUp.dueAt)}'
                                  '${send == null ? '' : '\nالرسالة مش هتتبعت لوحدها.'}',
                              'Delete this follow-up with ${contact.shownName}?\n'
                                  '${followUp.kind.label} '
                                  '${formatWhen(followUp.dueAt)}${send == null ? '' : "\nThe message won't be sent automatically."}',
                            ),
                            tr('امسح', 'Delete'),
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
                    SendState.waiting when overdue => tr(
                      'لسه متبعتتش',
                      'Not sent yet',
                    ),
                    SendState.waiting => tr(
                      'هتتبعت لوحدها',
                      'Sends automatically',
                    ),
                    SendState.failed when followUp.sendNote != null => shown(
                      followUp.sendNote!,
                    ),
                    SendState.failed => tr('متبعتتش', 'Not sent'),
                    _ => tr(
                      'مش متأكد إنها اتبعتت. بص على الشات الأول',
                      'Not sure it was sent. Check the chat first',
                    ),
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
                          tr('رسالة اتمسحت', 'Deleted message'),
                  ].join(tr('، ', ', ')),
                ),
                if (overdue)
                  TextButton.icon(
                    onPressed: () => attempt(
                      context,
                      () => crm.reschedule(followUp, DateTime.now()),
                    ),
                    icon: const Icon(Icons.send),
                    label: Text(tr('ابعتها دلوقتي', 'Send now')),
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
                          label: Text(tr('رسالة', 'Message')),
                        ),
                      ],
                    ),
                  ),

                  IconButton(
                    tooltip: tr('أجل المعاد', 'Change time'),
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
                      tooltip: tr('خلصت', 'Done'),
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
