import 'package:material_ui/material_ui.dart';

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
  }

  @override
  void dispose() {
    widget.hub.keepAwake(false);
    super.dispose();
  }

  Future<void> _skip() async {
    final sure = await showDialog<bool>(
      context: context,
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
    final atPhone = all.any((s) => s.atPhone);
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
                'بنحمّلها كلها مرة واحدة، وبعد كده كل شات هيفتح على طول.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: opening || total == 0 ? null : done / total,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                opening || total == 0
                    ? 'الواتساب بيفتح'
                    : '$done من $total شات',
              ),
              if (atPhone)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'بنطلب الباقي من الواتساب اللي على موبايلك. خلّي النت شغال.',
                    textAlign: TextAlign.center,
                  ),
                ),
              const Spacer(),
              const Text(
                'سيب التطبيق مفتوح لحد ما يخلص',
                style: TextStyle(fontSize: 12),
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
                    total == 0
                        ? 'الواتساب بيفتح'
                        : 'بيحمّل باقي الشاتات: $done من $total',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => hub.skip(false),
                  child: const Text('اعرض'),
                ),
              ],
            ),
          ),
          LinearProgressIndicator(
            minHeight: 2,
            value: total == 0 ? null : done / total,
          ),
        ],
      ),
    );
  }
}
