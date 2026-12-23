import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models.dart';
import '../text_utils.dart';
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
      ? 'اختار الرسالة اللي هتتبعت'
      : at == null
      ? 'اختار اليوم والساعة'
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
      'بعد ساعتين': () => DateTime.now().add(const Duration(hours: 2)),
      'بكرة': () => inDays(1),
      'بعد 3 أيام': () => inDays(3),
      'بعد أسبوع': () => inDays(7),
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
              label: const Text('اختار معاد'),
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
                  '${value.templateIds == null ? 'هفكرك' : 'هتتبعت لوحدها'} '
                  '${formatWhen(at)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'شيل المعاد',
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
          title: const Text('ابعتها لوحدك في الميعاد'),
          subtitle: const Text('رسالة جاهزة تتبعت على الواتساب من غيري'),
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
                label: const Text('الرسايل الجاهزة'),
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
