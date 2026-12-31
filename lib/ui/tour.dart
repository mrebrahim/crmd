import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../desk.dart';
import '../models.dart';
import '../sample.dart';
import '../words.dart';
import 'brand.dart';

/// Stands out while the tour talks about [spot].
class Pointed extends StatelessWidget {
  const Pointed(this.spot, {super.key, required this.child});
  final Spot spot;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Scope.deskOf(context).pointed,
    builder: (context, at, child) {
      if (at == spot) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            Scrollable.ensureVisible(
              context,
              alignment: .5,
              duration: const Duration(milliseconds: 250),
            ).ignore();
          }
        });
      }
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            width: 3,
            color: at == spot
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
          ),
        ),
        child: child,
      );
    },
    child: child,
  );
}

Future<void> openTour(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => const TourPage(),
  ),
);

/// In a small window the chat and the follow-up are two tabs: goes to the one
/// the tour talks about.
class TourTabs extends StatefulWidget {
  const TourTabs({super.key, required this.child});
  final Widget child;

  @override
  State<TourTabs> createState() => _TourTabsState();
}

class _TourTabsState extends State<TourTabs> {
  late final _pointed = Scope.deskOf(context).pointed;

  @override
  void initState() {
    super.initState();
    _pointed.addListener(_turn);
    _turn();
  }

  void _turn() {
    final spot = _pointed.value;
    if (spot == null || spot == Spot.list) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        DefaultTabController.of(context).animateTo(spot == Spot.chat ? 0 : 1);
      }
    });
  }

  @override
  void dispose() {
    _pointed.removeListener(_turn);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

typedef _Step = ({
  int place,
  bool open,
  Spot? spot,
  String title,
  String text,

  /// What to try, and whether it was done.
  String? task,
  bool Function(Sample s)? done,
});

/// The program itself, with customers that do not exist, and somebody next to
/// it who says what each part is for.
class TourPage extends StatefulWidget {
  const TourPage({super.key});

  @override
  State<TourPage> createState() => _TourPageState();
}

class _TourPageState extends State<TourPage> {
  static List<_Step> get _steps => [
    (
      place: 0,
      open: false,
      spot: null,
      title: tr('النهارده', 'Today'),
      text: tr(
        'أول شاشة تفتحها الصبح: مين لازم تكلمه النهارده، ومين معاده فات.',
        'Your first screen in the morning: who to talk to today, and '
            'who is overdue.',
      ),
      task: null,
      done: null,
    ),
    (
      place: 1,
      open: false,
      spot: Spot.list,
      title: tr('العملاء', 'Customers'),
      text: tr(
        'كل اللي بيكلمك على الواتساب بيتسجل هنا لوحده باسمه ورقمه.',
        'Everyone who messages you on WhatsApp is saved here '
            'automatically, with their name and number.',
      ),
      task: tr('دوس على "منى"', 'Tap "Mona"'),
      done: null,
    ),
    (
      place: 1,
      open: true,
      spot: Spot.chat,
      title: tr('الشات', 'Chat'),
      text: tr(
        'كلامك مع العميل، وترد عليه من نفس المكان. نص وفويس وصور وملفات.',
        'Your chat with the customer. Reply right here with text, '
            'voice notes, pictures and files.',
      ),
      task: null,
      done: null,
    ),
    (
      place: 1,
      open: true,
      spot: Spot.status,
      title: tr('صنّف العميل', "Set the customer's status"),
      text: tr(
        'مهتم؟ بيتفاوض؟ اشترى؟ بضغطة واحدة تعرف كل عميل واقف فين.',
        'Interested? Negotiating? Bought? One tap shows you where each '
            'customer stands.',
      ),
      task: tr('دوس على Lead', 'Tap Lead'),
      done: (s) => s.crm.contact(s.mona)?.status != Status.inbox,
    ),
    (
      place: 1,
      open: true,
      spot: Spot.next,
      title: tr('الخطوة الجاية', 'Next step'),
      text: tr(
        'حدد هتكلمه إمتى، وهيظهرلك في "النهارده" في معاده. مش هتنسى حد.',
        'Choose when to talk to them, and they\'ll show up in "Today" '
            'on time. You won\'t forget anyone.',
      ),
      task: tr(
        'دوس على "حدد معاد" واختار بكرة',
        'Tap "Set a time" and choose tomorrow',
      ),
      done: (s) => s.crm.followUpsOf(s.mona).isNotEmpty,
    ),
    (
      place: 3,
      open: false,
      spot: null,
      title: tr('رسايل جاهزة', 'Templates'),
      text: tr(
        'اللي بتكتبه كل يوم، زي الأسعار والعنوان. اكتبه مرة وابعته بضغطة.',
        'What you write every day, like prices and your address. Write '
            'it once and send it with one tap.',
      ),
      task: null,
      done: null,
    ),
    (
      place: 4,
      open: false,
      spot: null,
      title: tr('رسالة جماعية', 'Broadcast'),
      text: tr(
        'رسالة واحدة لناس كتير، واحد ورا التاني وعلى مهل، عشان رقمك يفضل '
            'في أمان.',
        'One message to many people, one after another with a gap '
            'between them, to help keep your number safe.',
      ),
      task: null,
      done: null,
    ),
    (
      place: 5,
      open: false,
      spot: null,
      title: tr('الإعدادات', 'Settings'),
      text: tr(
        'هنا تضيف رقم أو صفحة ماسنجر، وتظبط عروض الأسعار. وقسم "واتساب" '
            'هو اللي بتربط منه رقمك.',
        'Add a number or a Messenger page here, and set up your '
            'quotes. You link your number from the "WhatsApp" section.',
      ),
      task: null,
      done: null,
    ),
  ];

  final _desk = Desk(touring: true);
  final _launcher = SampleLauncher();
  Sample? _sample;
  int _at = 0;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  Future<void> _begin() async {
    final sample = await Sample.make();
    if (!mounted) return sample.dispose();
    sample.crm.addListener(_changed);
    _desk.addListener(_opened);
    setState(() => _sample = sample);
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _changed() => setState(() {});

  /// Opening the customer is what the second step asks for.
  void _opened() {
    if (_steps[_at].place == 1 && !_steps[_at].open && _desk.contact != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_steps[_at].open) _go(1);
      });
    }
  }

  void _show() {
    if (!mounted) return;
    final step = _steps[_at];
    _desk.pointed.value = step.spot;
    final who = step.open ? _sample!.mona : null;
    if (_desk.contact != who) _desk.open(who);
    _desk.go(step.place);
  }

  void _go(int by) {
    setState(() => _at += by);
    _show();
  }

  @override
  void dispose() {
    _desk.removeListener(_opened);
    // After the window that listens to them is gone.
    final sample = _sample?..crm.removeListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      sample?.dispose();
      _desk.dispose();
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sample = _sample;
    return Scaffold(
      body: sample == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ClipRect(
                    child: App(
                      crm: sample.crm,
                      hub: sample.hub,
                      meta: sample.meta,
                      replies: sample.replies,
                      launcher: _launcher,
                      desk: _desk,
                      onSignOut: () async => Navigator.pop(context),
                      gate: (home) => home,
                    ),
                  ),
                ),
                _guide(sample),
              ],
            ),
    );
  }

  Widget _guide(Sample sample) {
    final step = _steps[_at];
    final last = _at == _steps.length - 1;
    final done = step.done?.call(sample) ?? false;
    const quiet = TextStyle(color: Colors.white70);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(
            '${_at + 1} من ${_steps.length} · تمرين بعملاء وهميين، '
                'ومفيش حاجة بتتبعت لحد',
            '${_at + 1} of ${_steps.length} · Practice with made-up '
                'customers. Nothing is sent to anyone',
          ),
          style: quiet.copyWith(fontSize: 12),
        ),
        Text(
          step.title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        Text(step.text),
        if (step.task case final task?)
          Text(
            done
                ? tr('برافو عليك، كده تمام', "Well done, that's it")
                : tr('جرّب: $task', 'Try it: $task'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
      ],
    );
    final light = TextButton.styleFrom(foregroundColor: Colors.white);
    final buttons = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!last)
          TextButton(
            style: light,
            onPressed: () => Navigator.pop(context),
            child: Text(tr('اقفل الشرح', 'Close the tour')),
          ),
        if (_at > 0)
          TextButton(
            style: light,
            onPressed: () => _go(-1),
            child: Text(tr('ارجع', 'Back')),
          ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Brand.cobalt,
          ),
          onPressed: last ? () => Navigator.pop(context) : () => _go(1),
          child: Text(
            last
                ? tr('فهمت، يلا نبدأ', "Got it, let's start")
                : tr('التالي', 'Next'),
          ),
        ),
      ],
    );
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(gradient: Brand.gradient),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white, height: 1.5),
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth < 760
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [words, buttons],
                  )
                : Row(
                    spacing: 24,
                    children: [
                      Expanded(child: words),
                      buttons,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
