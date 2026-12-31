import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../finder.dart';
import '../words.dart';
import 'assistant_page.dart';
import 'common.dart';

/// Which kinds of customers there are, as the assistant sees it. Closes with
/// the one that was tapped.
class SectionsPage extends StatefulWidget {
  const SectionsPage({super.key});

  @override
  State<SectionsPage> createState() => _SectionsPageState();
}

class _SectionsPageState extends State<SectionsPage> {
  late final Finder _finder = Scope.finderOf(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _finder.load();
    });
  }

  Future<void> _sort({bool anew = false}) async {
    if (!aiIncluded(context)) return;
    if (anew &&
        !await confirm(
          context,
          tr(
            'تقسّم كل العملاء من الأول؟ ده بياخد من حد الـ AI بتاع الشهر زي أول '
                'مرة.',
            "Group all customers again? This uses this month's AI limit, "
                "like the first time.",
          ),
          tr('قسّم من الأول', 'Start over'),
        )) {
      return;
    }
    if (mounted) await attempt(context, () => _finder.sort(anew: anew));
  }

  Future<void> _profiles() async {
    if (!aiIncluded(context)) return;
    await attempt(context, () => _finder.readProfiles(sorting: true));
  }

  @override
  Widget build(BuildContext context) {
    Scope.watch(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('أقسام عملائي', 'My customer groups')),
        actions: [
          ListenableBuilder(
            listenable: _finder,
            builder: (context, _) => _finder.isSorted && _finder.step == null
                ? IconButton(
                    tooltip: tr('قسّم من الأول', 'Start over'),
                    icon: const Icon(Icons.restart_alt),
                    onPressed: () => _sort(anew: true),
                  )
                : const SizedBox(),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([_finder, Scope.hubOf(context)]),
        builder: (context, _) => _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final step = _finder.step;
    final sections = _finder.sections;
    final fresh = _finder.unsorted;
    final unclear = _finder.unclear;
    final unread = _finder.isSorted
        ? _finder.unreadUnclear.take(Finder.profilesAtOnce).length
        : 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (step != null) ...[
          const LinearProgressIndicator(),
          Row(
            children: [
              Expanded(child: Text(step)),
              TextButton(
                onPressed: _finder.stop,
                child: Text(tr('وقّف', 'Stop')),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ] else if (!_finder.isSorted)
          EmptyState(
            Icons.category_outlined,
            tr(
              'الـ AI هيقرا عملاءك وشاتاتهم ويقولك عندك كام دكتور وكام مدرس وكام '
                  'واحد في العقارات، وتدوس على القسم تلاقي ناسه.',
              "AI will read your customers and their chats and tell you how "
                  "many doctors, teachers or real estate people you have. Tap a "
                  "group to see who's in it.",
            ),
            action: FilledButton(
              onPressed: _sort,
              child: Text(tr('قسّم عملائي', 'Group my customers')),
            ),
          ),
        for (final s in sections)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                title: Text(
                  s.ask,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: switch (_finder
                    .people(s)
                    .where((c) => !c.contacted)
                    .length) {
                  0 => Text(tr('اتواصلت معاهم كلهم', 'All contacted')),
                  final n => Text(
                    tr('لسه متواصلتش مع $n', '$n not contacted yet'),
                  ),
                },
                trailing: Text(
                  '${_finder.people(s).length}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                onTap: () => Navigator.pop(context, s),
              ),
            ),
          ),
        if (_finder.isSorted && step == null) ...[
          if (unclear > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                tr(
                  'مش واضح شغلهم إيه: $unclear',
                  'Not clear what they do: $unclear',
                ),
              ),
            ),
          if (fresh > 0)
            FilledButton(
              onPressed: _sort,
              child: Text(
                tr('قسّم الجداد ($fresh)', 'Group the new ones ($fresh)'),
              ),
            ),
          if (unread > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: _profiles,
                child: Text(
                  tr(
                    'اقرا بروفايلات $unread عميل مش واضحين',
                    "Read ${many(unread, 'profile')} that weren't clear",
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}
