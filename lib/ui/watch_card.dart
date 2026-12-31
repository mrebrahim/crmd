import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../platform/device.dart';
import '../reply_watch.dart';
import '../words.dart';

/// Offers, once, to keep listening for replies while the app is closed.
class WatchOffer extends StatelessWidget {
  const WatchOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final watch = Scope.repliesOf(context);
    final hub = Scope.hubOf(context);
    final meta = Scope.metaOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([watch, hub, meta]),
      builder: (context, _) {
        if (onDesktop ||
            watch.on ||
            watch.asked ||
            (hub.sessions.isEmpty && meta.sessions.isEmpty)) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'اعرف أول ما العميل يرد',
                      'Know as soon as a customer replies',
                    ),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    tr(
                      'يجيلك إشعار حتى والتطبيق مقفول.',
                      'Get a notification even when the app is closed.',
                    ),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => watch.turn(true),
                        child: Text(
                          tr('شغّل الإشعارات', 'Turn on notifications'),
                        ),
                      ),
                      TextButton(
                        onPressed: watch.notNow,
                        child: Text(tr('مش دلوقتي', 'Not now')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class WatchSettings extends StatelessWidget {
  const WatchSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final watch = Scope.repliesOf(context);
    return ListenableBuilder(
      listenable: watch,
      builder: (context, _) => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              title: Text(tr('شغّال في الخلفية', 'Running in the background')),
              subtitle: Text(
                tr(
                  'بينبهك بالردود ويحمّل الجديد في الشاتات حتى والتطبيق مقفول. '
                      'بياخد شوية من البطارية',
                  'Tells you about replies and loads new messages even when the '
                      'app is closed. Uses a little battery',
                ),
              ),
              value: watch.on,
              onChanged: watch.turn,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    tr(
                      'لما يرد عميل متقيّم:',
                      'When a customer with one of these statuses replies:',
                    ),
                  ),
                  for (final s in ReplyWatch.choices)
                    FilterChip(
                      label: Text(s.label),
                      selected: watch.statuses.contains(s),
                      onSelected: (on) => watch.choose(s, on),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
