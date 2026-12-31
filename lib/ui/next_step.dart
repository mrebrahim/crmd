import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../text_utils.dart';
import '../words.dart';
import 'common.dart';
import 'templates.dart';

class NextStep {
  const NextStep({this.kind = FollowUpKind.call, this.at, this.templateIds});
  final FollowUpKind kind;
  final DateTime? at;

  /// The ready-made messages to send by itself; null to only be reminded.
  final List<String>? templateIds;

  /// What is still to be chosen before it can be saved.
  String? get missing => templateIds == null
      ? null
      : templateIds!.isEmpty
      ? tr('اختار الرسالة اللي هتتبعت', 'Choose the message to send')
      : at == null
      ? tr('اختار اليوم والساعة', 'Choose the day and time')
      : null;

  NextStep when(DateTime? at) =>
      NextStep(kind: kind, at: at, templateIds: templateIds);

  NextStep sending(List<String>? ids) =>
      NextStep(kind: kind, at: at, templateIds: ids);
}

/// Picks what happens next with a customer, and when.
class NextStepPicker extends StatelessWidget {
  const NextStepPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.contact,
  });

  /// Who it is with.
  final Contact? contact;
  final NextStep value;
  final ValueChanged<NextStep> onChanged;

  static DateTime inDays(int days) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + days, 12);
  }

  @override
  Widget build(BuildContext context) {
    final presets = {
      tr('بعد ساعتين', 'In 2 hours'): () =>
          DateTime.now().add(const Duration(hours: 2)),
      tr('بكرة', 'Tomorrow'): () => inDays(1),
      tr('بعد 3 أيام', 'In 3 days'): () => inDays(3),
      tr('بعد أسبوع', 'In a week'): () => inDays(7),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final k in FollowUpKind.values)
              ChoiceChip(
                avatar: Icon(k.icon, size: 18),
                showCheckmark: false,
                label: Text(k.label),
                selected: value.kind == k,
                onSelected: (_) => onChanged(NextStep(kind: k, at: value.at)),
              ),
          ],
        ),
        if (value.kind == FollowUpKind.message &&
            (contact?.phone != null || contact?.waId != null))
          _Automatic(value: value, onChanged: onChanged),
        Wrap(
          spacing: 8,
          children: [
            for (final p in presets.entries)
              ActionChip(
                label: Text(p.key),
                onPressed: () => onChanged(value.when(p.value())),
              ),
            ActionChip(
              avatar: const Icon(Icons.event, size: 18),
              label: Text(tr('اختار معاد', 'Choose a time')),
              onPressed: () async {
                final at = await pickDateTime(context, value.at);
                if (at != null) onChanged(value.when(at));
              },
            ),
          ],
        ),
        if (value.at case final at?)
          Row(
            children: [
              Icon(
                value.templateIds == null
                    ? Icons.notifications_active
                    : Icons.schedule_send,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(
                    '${value.templateIds == null ? 'هفكرك' : 'هتتبعت لوحدها'} '
                        '${formatWhen(at)}',
                    '${value.templateIds == null ? "We'll remind you" : 'It will be sent automatically'} '
                        '${formatWhen(at)}',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: tr('شيل المعاد', 'Remove the time'),
                icon: const Icon(Icons.close),
                onPressed: () => onChanged(value.when(null)),
              ),
            ],
          ),
      ],
    );
  }
}

/// Chooses between a reminder and messages that send themselves, and which.
class _Automatic extends StatelessWidget {
  const _Automatic({required this.value, required this.onChanged});
  final NextStep value;
  final ValueChanged<NextStep> onChanged;

  @override
  Widget build(BuildContext context) {
    final templates = Scope.watch(context).templates;
    final chosen = value.templateIds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            tr('ابعتها لوحدك في الميعاد', 'Send it automatically at that time'),
          ),
          subtitle: Text(
            tr(
              'رسالة جاهزة تتبعت على الواتساب من غيري',
              'Send a WhatsApp template without me',
            ),
          ),
          value: chosen != null,
          onChanged: (on) => onChanged(value.sending(on ? const [] : null)),
        ),
        if (chosen != null) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final t in templates)
                FilterChip(
                  label: Text(t.title),
                  selected: chosen.contains(t.id),
                  // Sent in the order they were picked.
                  onSelected: (on) => onChanged(
                    value.sending([
                      for (final id in chosen)
                        if (id != t.id) id,
                      if (on) t.id,
                    ]),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(tr('الرسايل الجاهزة', 'Templates')),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const TemplatesPage(),
                  ),
                ),
              ),
            ],
          ),
          for (final id in chosen)
            for (final t in templates)
              if (t.id == id)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${chosen.length > 1 ? '${chosen.indexOf(id) + 1}. ' : ''}'
                    '${[?t.body, for (final f in t.files) '📎 ${f.name}'].join('\n')}',
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
        ],
        if (value.missing case final missing?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              missing,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
      ],
    );
  }
}
