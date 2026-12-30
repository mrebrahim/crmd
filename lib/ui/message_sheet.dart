import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../channels.dart';
import '../models.dart';
import '../platform/device.dart';
import '../text_utils.dart';
import 'common.dart';
import 'result_sheet.dart';
import 'templates.dart';

/// Write once, pick the channel, land in the customer's chat.
class MessageSheet extends StatefulWidget {
  const MessageSheet({super.key, required this.contact, this.initial});
  final Contact contact;
  final Channel? initial;

  @override
  State<MessageSheet> createState() => _MessageSheetState();
}

class _MessageSheetState extends State<MessageSheet> {
  final _text = TextEditingController();
  late Channel? _channel =
      widget.initial ??
      Channel.values.where((c) => c.availableFor(widget.contact)).firstOrNull;
  late WhatsAppApp _app =
      Scope.read(context).account(widget.contact.accountId)?.whatsApp ??
      WhatsAppApp.any;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final crm = Scope.read(context);
    final launcher = Scope.launcherOf(context);
    final contact = widget.contact;
    final channel = _channel!;
    final text = _text.text.trim();
    setState(() => _busy = true);
    Activity? activity;
    final ok = await attempt(context, () async {
      await launcher.message(contact, channel, text, _app);
      activity = await crm.log(
        contact.id,
        channel.type,
        body: text.isEmpty ? null : text,
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    final messageDue = crm
        .followUpsOf(contact.id)
        .any(
          (f) => f.kind == FollowUpKind.message && daysFromToday(f.dueAt) <= 0,
        );
    if (messageDue) {
      await showSheet<void>(
        navigator.context,
        ResultSheet(
          contact: crm.contact(contact.id) ?? contact,
          kind: FollowUpKind.message,
          activity: activity,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final channel = _channel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'رسالة لـ ${widget.contact.name}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(hintText: 'اكتب الرسالة'),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () async {
              final choice = await showSheet<TemplateChoice>(
                context,
                const TemplateSheet(textOnly: true),
              );
              if (choice != null && mounted) {
                _text.text = choice.template.body!;
              }
            },
            icon: const Icon(Icons.bolt),
            label: const Text('رسالة جاهزة'),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final c in Channel.values)
              ChoiceChip(
                avatar: Icon(c.type.icon, size: 18),
                showCheckmark: false,
                label: Text(c.type.label),
                selected: c == channel,
                onSelected: c.availableFor(widget.contact)
                    ? (_) => setState(() => _channel = c)
                    : null,
              ),
          ],
        ),
        // A computer has one WhatsApp at most.
        if (channel == Channel.whatsapp && !onDesktop) ...[
          const SectionTitle('تتبعت من'),
          Wrap(
            spacing: 8,
            children: [
              for (final a in WhatsAppApp.values)
                ChoiceChip(
                  label: Text(a.label),
                  selected: a == _app,
                  onSelected: (_) => setState(() => _app = a),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Text(switch (channel) {
          null => 'ضيف رقم أو حساب للعميل الأول عشان تقدر تبعتله',
          Channel.whatsapp => 'هيفتح الشات والرسالة مكتوبة. دوس إرسال.',
          Channel.tiktok =>
            'الرسالة هتتنسخ ويفتح بروفايل العميل. دوس رسالة، والصق، وابعت.',
          _ => 'الرسالة هتتنسخ ويفتح الشات. الصق وابعت.',
        }, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: channel == null || _busy ? null : _send,
          icon: const Icon(Icons.open_in_new),
          label: Text(
            channel == null ? 'افتح الشات' : 'افتح ${channel.type.label}',
          ),
        ),
      ],
    );
  }
}
