import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../text_utils.dart';
import 'common.dart';

class NextStep {
  const NextStep({this.kind = FollowUpKind.call, this.at});
  final FollowUpKind kind;
  final DateTime? at;
}

/// Picks what happens next with a customer, and when.
class NextStepPicker extends StatelessWidget {
  const NextStepPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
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
        Wrap(
          spacing: 8,
          children: [
            for (final p in presets.entries)
              ActionChip(
                label: Text(p.key),
                onPressed: () =>
                    onChanged(NextStep(kind: value.kind, at: p.value())),
              ),
            ActionChip(
              avatar: const Icon(Icons.event, size: 18),
              label: const Text('اختار معاد'),
              onPressed: () async {
                final at = await pickDateTime(context, value.at);
                if (at != null) onChanged(NextStep(kind: value.kind, at: at));
              },
            ),
          ],
        ),
        if (value.at case final at?)
          Row(
            children: [
              const Icon(Icons.notifications_active, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'هفكرك ${formatWhen(at)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'شيل المعاد',
                icon: const Icon(Icons.close),
                onPressed: () => onChanged(NextStep(kind: value.kind)),
              ),
            ],
          ),
      ],
    );
  }
}
