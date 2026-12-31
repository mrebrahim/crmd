import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../words.dart';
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
              tr(
                'زبونك بيرتب عملاء الواتساب بتوعك',
                'Zabonak organizes your WhatsApp customers',
              ),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
            ),
            Text(
              tr(
                'بدل ما العميل يضيع وسط الشاتات، تعرف مين مهتم، ومين لازم '
                    'تكلمه، وإمتى.',
                "Instead of losing customers in your chats, know who's "
                    "interested, who to talk to, and when.",
              ),
            ),
          ],
        ),
      ),
      const FilmCard(),
      _Point(
        Icons.people_outline,
        tr(
          'كل اللي بيكلمك بيتسجل عميل لوحده',
          'Everyone who messages you becomes a customer',
        ),
        tr('باسمه ورقمه والشات بتاعه.', 'With their name, number and chat.'),
      ),
      _Point(
        Icons.flag_outlined,
        tr('تصنفه بضغطة', 'Set their status in one tap'),
        tr(
          'مهتم، بيتفاوض، اشترى، أو مش عميل.',
          'Interested, negotiating, bought, or not a customer.',
        ),
      ),
      _Point(
        Icons.event_available_outlined,
        tr('تحدد هتكلمه إمتى', 'Choose when to talk to them'),
        tr(
          'وكل يوم تلاقي قايمة باللي عليك.',
          'And find your list ready every day.',
        ),
      ),
      FilledButton(
        onPressed: () async {
          await openTour(context);
          onDone();
        },
        child: Text(tr('وريني البرنامج', 'Show me around')),
      ),
      Center(
        child: TextButton(
          onPressed: onDone,
          child: Text(tr('عارفه، ادخل على طول', 'I know it, take me in')),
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
    label: tr('اتفرج على الفيديو، دقيقة واحدة', 'Watch the video, one minute'),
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
          child: ColoredBox(
            color: Color(0x660B1B4D),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                Icon(Icons.play_circle, size: 64, color: Colors.white),
                Text(
                  tr('اتفرج على الفيديو (دقيقة)', 'Watch the video (1 minute)'),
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
      tr('قبل ما تربط الواتساب', 'Before you link WhatsApp'),
      style: Theme.of(context).textTheme.headlineMedium,
    ),
    Text(
      tr(
        'زبونك محتاج يفتح الواتساب بتاعك هنا عشان يجيب عملاءك، زي واتساب ويب '
            'بالظبط.',
        'Zabonak needs to open your WhatsApp here to bring in your '
            'customers, just like WhatsApp Web.',
      ),
    ),
    _Point(
      Icons.lock_outline,
      tr('شاتاتك على جهازك إنت بس', 'Your chats stay on your device'),
      tr(
        'مش بنرفعها عندنا، ومحدش مننا بيشوفها.',
        "We don't upload them, and none of us can see them.",
      ),
    ),
    _Point(
      Icons.cloud_outlined,
      tr('اللي بيتحفظ في حسابك', "What's saved in your account"),
      tr(
        'اسم العميل ورقمه، وتصنيفك وملاحظاتك ومواعيدك. عشان تلاقيهم على '
            'الموبايل كمان.',
        "The customer's name and number, and your statuses, notes and "
            "follow-ups, so you find them on your phone too.",
      ),
    ),
    _Point(
      Icons.auto_awesome_outlined,
      tr('المساعد الذكي', 'AI assistant'),
      tr(
        'بيقرا الشات لما تطلب منه بس: يقترح رد، أو يراجع، أو يدورلك على '
            'عملاء.',
        'It reads a chat only when you ask: to suggest a reply, review '
            'it, or find customers for you.',
      ),
    ),
    _Point(
      Icons.send_outlined,
      tr('مفيش رسالة بتتبعت من غيرك', 'No message goes out without you'),
      tr(
        'إنت اللي بتبعت، أو بتحدد رسالة تتبعت في معادها.',
        'You send it, or you choose a message to go out at a set time.',
      ),
    ),
    _Point(
      Icons.link_off,
      tr('تفكه في أي وقت', 'Unlink any time'),
      tr(
        'من موبايلك: الواتساب، وبعدها "الأجهزة المرتبطة".',
        'On your phone: WhatsApp, then "Linked devices".',
      ),
    ),
    FilledButton(
      onPressed: onLink,
      child: Text(tr('تمام، اربط الواتساب', 'OK, link WhatsApp')),
    ),
    Wrap(
      alignment: WrapAlignment.center,
      children: [
        TextButton(
          onPressed: () => openTour(context),
          child: Text(
            tr('شوف البرنامج بيعمل إيه الأول', 'See what the app does first'),
          ),
        ),
        TextButton(
          onPressed: () => attempt(
            context,
            () => Scope.launcherOf(context).open(Brand.privacy),
          ),
          child: Text(tr('سياسة الخصوصية', 'Privacy policy')),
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
