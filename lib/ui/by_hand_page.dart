import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../broadcaster.dart';
import '../channels.dart';
import '../models.dart';
import '../reply_watch.dart' show WatchMemory;
import '../words.dart';
import 'common.dart';

/// Where a message to many cannot go out by itself, but the app can be opened
/// on each customer. Not for WhatsApp, whose pace is kept by [Broadcaster].
Channel? byHand(Contact c) => c.status == Status.ignored || c.noBroadcast
    ? null
    : const [
        Channel.messenger,
        Channel.instagram,
        Channel.tiktok,
      ].where((ch) => ch.availableFor(c)).firstOrNull;

/// One message to customers one after the other: it is copied, their page
/// opens, and the user pastes and sends it.
class ByHandPage extends StatefulWidget {
  const ByHandPage({
    super.key,
    required this.to,
    required this.body,
    this.memory,
  });
  final List<Contact> to;
  final String body;
  final WatchMemory? memory;

  @override
  State<ByHandPage> createState() => _ByHandPageState();
}

class _ByHandPageState extends State<ByHandPage> {
  late final _memory = widget.memory ?? WatchMemory('by_hand');
  final _codes = <String, String>{};

  /// Whoever was seen to with this same message, also on an earlier day.
  Set<String>? _done;
  bool _opened = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Map<String, dynamic>? kept;
    try {
      kept = await _memory.read();
    } catch (e) {
      debugPrint('By hand: $e');
    }
    if (!mounted) return;
    setState(
      () => _done = {
        if (kept?['body'] == widget.body) ...(kept!['done'] as List).cast(),
      },
    );
  }

  Future<void> _open(Contact c) async {
    final text = fillIn(
      widget.body,
      c,
      _codes[c.id] ??= '${10000 + Random.secure().nextInt(90000)}',
    );
    setState(() => _busy = true);
    final ok = await attempt(
      context,
      () =>
          Scope.launcherOf(context)
              .message(c, byHand(c)!, text, WhatsAppApp.any),
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _opened = ok;
      });
    }
  }

  Future<void> _next(Contact c, {required bool sent}) async {
    final crm = Scope.read(context);
    setState(() {
      _done!.add(c.id);
      _opened = false;
    });
    try {
      await _memory.write({'body': widget.body, 'done': _done!.toList()});
    } catch (e) {
      debugPrint('By hand: $e');
    }
    if (!sent || !mounted) return;
    await attempt(
      context,
      () => crm.log(
        c.id,
        byHand(c)?.type ?? ActivityType.note,
        body: 'رسالة جماعية بإيدك · كود ${_codes[c.id]}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Scope.watch(context);
    final done = _done;
    final left = [
      for (final c in widget.to)
        if (done != null && !done.contains(c.id) && byHand(c) != null) c,
    ];
    final c = left.firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(tr('ابعت بإيدك', 'Send by hand'))),
      body: done == null
          ? const Center(child: CircularProgressIndicator())
          : c == null
          ? EmptyState(Icons.done_all, tr('خلصت كل الناس', "That's everyone"))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(tr('فاضل ${left.length}', '${left.length} left')),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: Icon(
                      byHand(c)!.type.icon,
                      color: byHand(c)!.color,
                    ),
                    title: Text(c.shownName),
                    subtitle: Text(byHand(c)!.type.label),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(
                    'هننسخ الرسالة ونفتحلك صفحة العميل. الصقها هناك وابعتها.',
                    "We copy the message and open the customer's page. Paste it "
                        "there and send it.",
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _open(c),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(
                    _opened
                        ? tr('افتحها تاني', 'Open it again')
                        : tr('انسخ وافتح', 'Copy and open'),
                  ),
                ),
                const SizedBox(height: 8),
                if (_opened)
                  OutlinedButton(
                    onPressed: () => _next(c, sent: true),
                    child: Text(tr('بعتها، اللي بعده', 'Sent, next one')),
                  ),
                TextButton(
                  onPressed: () => _next(c, sent: false),
                  child: Text(tr('تخطّى العميل ده', 'Skip this customer')),
                ),
              ],
            ),
    );
  }
}
