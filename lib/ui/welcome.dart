import 'package:material_ui/material_ui.dart';

import '../app.dart';
import 'brand.dart';
import 'common.dart';
import 'tour.dart';
import 'video_page.dart';

/// The first thing after signing in: what this is, before it asks for anything.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _Middle([
      BrandPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            const BrandMark(),
            Text(
              'زبونك بيرتب عملاء الواتساب بتوعك',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
            ),
            const Text(
              'بدل ما العميل يضيع وسط الشاتات، تعرف مين مهتم، ومين لازم '
              'تكلمه، وإمتى.',
            ),
          ],
        ),
      ),
      const FilmCard(),
      const _Point(
        Icons.people_outline,
        'كل اللي بيكلمك بيتسجل عميل لوحده',
        'باسمه ورقمه والشات بتاعه.',
      ),
      const _Point(
        Icons.flag_outlined,
        'تصنفه بضغطة',
        'مهتم، بيتفاوض، اشترى، أو مش عميل.',
      ),
      const _Point(
        Icons.event_available_outlined,
        'تحدد هتكلمه إمتى',
        'وكل يوم تلاقي قايمة باللي عليك.',
      ),
      FilledButton(
        onPressed: () async {
          await openTour(context);
          onDone();
        },
        child: const Text('وريني البرنامج'),
      ),
      Center(
        child: TextButton(
          onPressed: onDone,
          child: const Text('عارفه، ادخل على طول'),
        ),
      ),
    ]),
  );
}

/// Plays the film that explains the program.
class FilmCard extends StatelessWidget {
  const FilmCard({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'اتفرج على الفيديو، دقيقة واحدة',
    excludeSemantics: true,
    child: Material(
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(14),
      child: Ink.image(
        image: const AssetImage('assets/brand/film.jpg'),
        fit: BoxFit.cover,
        height: 220,
        child: InkWell(
          onTap: () => openFilm(context),
          child: const ColoredBox(
            color: Color(0x660B1B4D),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Icon(Icons.play_circle, size: 64, color: Colors.white),
                Text(
                  'اتفرج على الفيديو (دقيقة)',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Says what linking does to the chats, before there is a code to scan.
class BeforeLink extends StatelessWidget {
  const BeforeLink({super.key, required this.onLink});
  final VoidCallback onLink;

  @override
  Widget build(BuildContext context) => _Middle([
    Text(
      'قبل ما تربط الواتساب',
      style: Theme.of(context).textTheme.headlineMedium,
    ),
    const Text(
      'زبونك محتاج يفتح الواتساب بتاعك هنا عشان يجيب عملاءك، زي واتساب ويب '
      'بالظبط.',
    ),
    const _Point(
      Icons.lock_outline,
      'شاتاتك على جهازك إنت بس',
      'مش بنرفعها عندنا، ومحدش مننا بيشوفها.',
    ),
    const _Point(
      Icons.cloud_outlined,
      'اللي بيتحفظ في حسابك',
      'اسم العميل ورقمه، وتصنيفك وملاحظاتك ومواعيدك. عشان تلاقيهم على '
          'الموبايل كمان.',
    ),
    const _Point(
      Icons.auto_awesome_outlined,
      'المساعد الذكي',
      'بيقرا الشات لما تطلب منه بس: يقترح رد، أو يراجع، أو يدورلك على '
          'عملاء.',
    ),
    const _Point(
      Icons.send_outlined,
      'مفيش رسالة بتتبعت من غيرك',
      'إنت اللي بتبعت، أو بتحدد رسالة تتبعت في معادها.',
    ),
    const _Point(
      Icons.link_off,
      'تفكه في أي وقت',
      'من موبايلك: الواتساب، وبعدها "الأجهزة المرتبطة".',
    ),
    FilledButton(onPressed: onLink, child: const Text('تمام، اربط الواتساب')),
    Wrap(
      alignment: WrapAlignment.center,
      children: [
        TextButton(
          onPressed: () => openTour(context),
          child: const Text('شوف البرنامج بيعمل إيه الأول'),
        ),
        TextButton(
          onPressed: () => attempt(
            context,
            () => Scope.launcherOf(context).open(Brand.privacy),
          ),
          child: const Text('سياسة الخصوصية'),
        ),
      ],
    ),
  ]);
}

class _Middle extends StatelessWidget {
  const _Middle(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: children,
        ),
      ),
    ),
  );
}

class _Point extends StatelessWidget {
  const _Point(this.icon, this.title, this.text);
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 14,
    children: [
      Icon(icon, color: Theme.of(context).colorScheme.primary),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(text),
          ],
        ),
      ),
    ],
  );
}
