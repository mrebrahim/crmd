import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../finder.dart';
import '../words.dart';
import 'assistant_page.dart';
import 'common.dart';
import 'sections_page.dart';

/// Has the assistant look for [ask], for those whose plan has it.
Future<void> findWithAi(BuildContext context, String ask) async {
  if (ask.trim().isEmpty || !aiIncluded(context)) return;
  await attempt(context, () => Scope.finderOf(context).search(ask));
}

/// Asks the user who they are looking for.
Future<void> openFinder(BuildContext context) async {
  final ask = await showSheet<String>(context, const _AskSheet());
  if (ask != null && context.mounted) await findWithAi(context, ask);
}

class _AskSheet extends StatefulWidget {
  const _AskSheet();

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final _ask = TextEditingController();

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  void _go(String ask) {
    if (ask.trim().isNotEmpty) Navigator.pop(context, ask.trim());
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr('عايز مين؟', 'Who are you looking for?'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(
        tr(
          'الـ AI هيدوّر في الأسماء والبروفايلات والشاتات.',
          'AI will search names, profiles and chats.',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _ask,
        autofocus: true,
        maxLength: 300,
        minLines: 1,
        maxLines: 3,
        textInputAction: TextInputAction.search,
        onSubmitted: _go,
        decoration: InputDecoration(
          hintText: tr(
            'مثلاً: الدكاترة وأصحاب العيادات',
            'For example: doctors and clinic owners',
          ),
          counterText: '',
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final s in [
            tr('دكاترة وعيادات', 'Doctors and clinics'),
            tr(
              'سألوا عن السعر ومكملوش',
              'Asked about the price, then went quiet',
            ),
            tr('أصحاب شركات', 'Business owners'),
          ])
            ActionChip(label: Text(s), onPressed: () => _go(s)),
        ],
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => _go(_ask.text),
        child: Text(tr('دوّر', 'Search')),
      ),
    ],
  );
}

/// The filters the assistant made, and what it is doing.
class FinderBar extends StatelessWidget {
  const FinderBar(
    this.finder, {
    super.key,
    required this.searching,
    required this.onSection,
  });
  final Finder finder;

  /// Whether the user looks for a word.
  final bool searching;

  /// A section was chosen.
  final VoidCallback onSection;

  @override
  Widget build(BuildContext context) {
    final active = finder.active;
    final chips = [
      if (active != null && finder.isSection(active)) active,
      ...finder.filters,
    ];
    final unread = searching || active != null
        ? finder.unread.take(Finder.profilesAtOnce).length
        : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: chips.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              if (i == 0) {
                return Center(
                  child: ActionChip(
                    avatar: const Icon(Icons.category_outlined, size: 18),
                    label: Text(tr('أقسام عملائي', 'My customer groups')),
                    onPressed: () async {
                      final section = await Navigator.push(
                        context,
                        MaterialPageRoute<SmartFilter>(
                          builder: (_) => const SectionsPage(),
                        ),
                      );
                      if (section == null) return;
                      finder.show(section);
                      onSection();
                    },
                  ),
                );
              }
              final f = chips[i - 1];
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: InputChip(
                    avatar: const Icon(Icons.auto_awesome, size: 18),
                    label: Text(
                      '${f.ask} ${finder.people(f).length}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: f == active,
                    showCheckmark: false,
                    deleteButtonTooltipMessage: finder.isSection(f)
                        ? tr('اقفل القسم', 'Close group')
                        : tr('امسح الفلتر', 'Clear filter'),
                    onSelected: finder.step != null
                        ? null
                        : (on) => finder.show(on ? f : null),
                    onDeleted: finder.isSection(f)
                        ? () => finder.show(null)
                        : () => finder.remove(f),
                  ),
                ),
              );
            },
          ),
        ),
        if (finder.step case final step?) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: Text(step)),
                TextButton(
                  onPressed: finder.stop,
                  child: Text(tr('وقّف', 'Stop')),
                ),
              ],
            ),
          ),
        ] else if (active != null || unread > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              children: [
                if (active != null && !finder.isSection(active))
                  TextButton.icon(
                    onPressed: () => findWithAi(context, active.ask),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(tr('دوّر في الجديد', 'Search the new ones')),
                  ),
                if (unread > 0)
                  TextButton.icon(
                    onPressed: () => attempt(context, finder.readProfiles),
                    icon: const Icon(Icons.badge_outlined, size: 18),
                    label: Text(
                      tr(
                        'اقرا بروفايلات $unread عميل',
                        'Read ${many(unread, 'profile')}',
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
