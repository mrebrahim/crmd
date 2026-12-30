import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../chats.dart';
import '../wa_hub.dart';

/// Getting all chats once, as WhatsApp Web does, so that each opens at once
/// from then on. It can be skipped, knowing what that means.
class LoadingPage extends StatefulWidget {
  const LoadingPage(this.hub, {super.key});
  final WhatsAppHub hub;

  @override
  State<LoadingPage> createState() => _LoadingPageState();
}

class _LoadingPageState extends State<LoadingPage> {
  @override
  void initState() {
    super.initState();
    // The pages stop working when the screen goes off.
    widget.hub.keepAwake(true);
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _check());
  }

  late final Timer _timer;
  String _last = '';
  int _still = 0;

  /// Nobody is kept waiting for a page that does not get any further.
  void _check() {
    final now = [
      for (final s in widget.hub.loadingAll)
        '${s.status} ${s.percent} ${s.total} ${s.done}',
    ].join();
    _still = now == _last ? _still + 1 : 0;
    _last = now;
    if (_still >= 20) widget.hub.skip(true);
  }

  @override
  void dispose() {
    _timer.cancel();
    widget.hub.keepAwake(false);
    super.dispose();
  }

  Future<void> _skip() async {
    final sure = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('تتخطى التحميل؟'),
        content: const Text(
          'الشاتات مش هتكون محمّلة كلها. ممكن تفتح شات وتلاقيه فاضي أو يستنى '
          'شوية. الباقي هيكمّل تحميل وإنت شغال.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تخطي'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('كمّل تحميل'),
          ),
        ],
      ),
    );
    if (sure == true) widget.hub.skip(true);
  }

  @override
  Widget build(BuildContext context) {
    final (:total, :done) = _sum(widget.hub);
    final all = widget.hub.loadingAll;
    final opening = all.every((s) => s.status != LinkStatus.ready);
    final percent = all.map((s) => s.percent).nonNulls.firstOrNull;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              // The mark is made for the brand's own blue.
              Container(
                width: 104,
                height: 104,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF2346D8),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Image.asset('assets/brand/mark.png'),
              ),
              const SizedBox(height: 24),
              Text('بنجهّز شاتاتك', style: text.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                'بنبدأ بعملاءك وأحدث الشاتات، والباقي هينزل وإنت شغال.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: percent != null
                      ? (percent == 0 ? null : percent / 100)
                      : opening || total == 0
                      ? null
                      : done / total,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                percent != null
                    ? 'موبايلك بينقل الرسايل: $percent%'
                    : opening || total == 0
                    ? 'الواتساب بيفتح'
                    : '$done من $total شات',
              ),
              if (percent != null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'أول ربط بس. خلّي النت شغال، ومتقفلش التطبيق.',
                    textAlign: TextAlign.center,
                  ),
                ),
              const Spacer(),
              ListenableBuilder(
                listenable: Scope.repliesOf(context),
                builder: (context, _) {
                  final watch = Scope.repliesOf(context);
                  return watch.on
                      ? const Text(
                          'تقدر تخرج من التطبيق، والتحميل هيكمّل في الخلفية',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12),
                        )
                      : Column(
                          children: [
                            FilledButton.tonal(
                              onPressed: () => watch.turn(true),
                              child: const Text('كمّل في الخلفية'),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'أو سيب التطبيق مفتوح لحد ما يخلص',
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        );
                },
              ),
              TextButton(onPressed: _skip, child: const Text('تخطي')),
            ],
          ),
        ),
      ),
    );
  }
}

({int total, int done}) _sum(WhatsAppHub hub) => (
  total: hub.loadingAll.fold(0, (n, s) => n + s.total),
  done: hub.loadingAll.fold(0, (n, s) => n + s.done),
);

/// The same, small, for who went on without waiting.
class LoadingBar extends StatelessWidget {
  const LoadingBar(this.hub, {super.key});
  final WhatsAppHub hub;

  @override
  Widget build(BuildContext context) {
    final (:total, :done) = _sum(hub);
    final lacking = hub.loadingAll.isEmpty;
    final percent = hub.loadingAll.map((s) => s.percent).nonNulls.firstOrNull;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    lacking
                        ? 'شاتات كتير رسايلها ناقصة'
                        : percent != null
                        ? 'موبايلك بينقل الرسايل: $percent%'
                        : total == 0
                        ? 'الواتساب بيفتح'
                        : 'بيحمّل باقي الشاتات: $done من $total',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => hub.skip(false),
                  child: Text(lacking ? 'الحل' : 'اعرض'),
                ),
              ],
            ),
          ),
          if (!lacking)
            LinearProgressIndicator(
              minHeight: 2,
              value: total == 0 || percent != null ? null : done / total,
            ),
        ],
      ),
    );
  }
}

/// WhatsApp brought the names of the chats without what is in them. Only
/// linking again has the phone hand its messages over anew.
class LackingPage extends StatefulWidget {
  const LackingPage(
    this.hub,
    this.session, {
    super.key,
    required this.onRelink,
  });
  final WhatsAppHub hub;
  final WaSession session;
  final VoidCallback onRelink;

  @override
  State<LackingPage> createState() => _LackingPageState();
}

class _LackingPageState extends State<LackingPage> {
  Future<void> _relink() async {
    widget.onRelink();
    try {
      await widget.hub.relink(widget.session);
    } catch (e) {
      debugPrint('Relink: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Icon(Icons.sync_problem, size: 56),
                const SizedBox(height: 16),
                Text(
                  '${s.missing} شات من غير رسايل',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'الواتساب نقل أسماء الشاتات، بس نقل الرسايل ماكملش. الحل '
                  'غالباً إنك تربط من جديد وتسيب التطبيق مفتوح لحد ما النقل '
                  'يخلص.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'عملاءك وتقييماتهم ومتابعاتهم مش هيتمسحوا.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _relink,
                  child: const Text('اربط من جديد'),
                ),
                TextButton(
                  onPressed: s.accept,
                  child: const Text('ادخل التطبيق كده'),
                ),
                Text(
                  s.report,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
