import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../autopilot.dart';
import '../models.dart';
import '../words.dart';
import 'common.dart';
import 'next_step.dart';

/// "How did it go?": result, comment, status and next step in one place.
class ResultSheet extends StatefulWidget {
  const ResultSheet({
    super.key,
    required this.contact,
    required this.kind,
    this.type,
    this.activity,
    this.followUp,
  });
  final Contact contact;
  final FollowUpKind kind;
  final ActivityType? type;
  final Activity? activity;
  final FollowUp? followUp;

  @override
  State<ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends State<ResultSheet> {
  final _comment = TextEditingController();
  // Someone the user is rating is at least a lead.
  late Status _status = widget.contact.status == Status.inbox
      ? Status.lead
      : widget.contact.status;
  CallOutcome? _outcome;
  NextStep _next = const NextStep();
  bool _saving = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final comment = _comment.text.trim();
    final ok = await attempt(
      context,
      () => Scope.read(context).finishStep(
        widget.contact,
        widget.kind,
        type: widget.type,
        activity: widget.activity,
        followUp: widget.followUp,
        outcome: _outcome,
        comment: comment.isEmpty ? null : comment,
        status: _status,
        nextAt: _next.at,
        nextKind: _next.kind,
        nextNote: comment.isEmpty ? null : comment,
        nextTemplates: _next.templateIds,
      ),
    );
    if (!mounted) return;
    if (ok) {
      if (_next.templateIds != null) Autopilot.allowBackground().ignore();
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr(
          '${widget.type?.label ?? widget.kind.label} ${widget.contact.shownName}: حصل إيه؟',
          '${widget.type?.label ?? widget.kind.label} · '
              '${widget.contact.shownName}: how did it go?',
        ),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (widget.kind == FollowUpKind.call) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final o in CallOutcome.values)
              ChoiceChip(
                label: Text(o.label),
                selected: _outcome == o,
                onSelected: (_) => setState(() {
                  _outcome = o;
                  // Not reached: suggest trying again tomorrow.
                  if (_next.at == null &&
                      (o == CallOutcome.noAnswer ||
                          o == CallOutcome.busy ||
                          o == CallOutcome.off)) {
                    _next = _next.when(NextStepPicker.inDays(1));
                  }
                }),
              ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      TextField(
        controller: _comment,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(labelText: tr('الكومنت', 'Note')),
      ),
      SectionTitle(tr('الحالة', 'Status')),
      StatusPicker(
        value: _status,
        onChanged: (s) => setState(() => _status = s),
      ),
      SectionTitle(tr('الخطوة الجاية', 'Next step')),
      NextStepPicker(
        value: _next,
        contact: widget.contact,
        onChanged: (n) => setState(() => _next = n),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _saving || _next.missing != null ? null : _save,
        child: Text(tr('حفظ', 'Save')),
      ),
    ],
  );
}

/// Plans a follow-up without having talked to the customer.
class FollowUpSheet extends StatefulWidget {
  const FollowUpSheet({super.key, required this.contact});
  final Contact contact;

  @override
  State<FollowUpSheet> createState() => _FollowUpSheetState();
}

class _FollowUpSheetState extends State<FollowUpSheet> {
  final _note = TextEditingController();
  NextStep _next = const NextStep();
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final note = _note.text.trim();
    final ok = await attempt(
      context,
      () => Scope.read(context).addFollowUp(
        widget.contact.id,
        _next.kind,
        _next.at!,
        note.isEmpty ? null : note,
        templateIds: _next.templateIds,
      ),
    );
    if (!mounted) return;
    if (ok) {
      if (_next.templateIds != null) Autopilot.allowBackground().ignore();
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr(
          'الخطوة الجاية مع ${widget.contact.shownName}',
          'Next step with ${widget.contact.shownName}',
        ),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 12),
      NextStepPicker(
        value: _next,
        contact: widget.contact,
        onChanged: (n) => setState(() => _next = n),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        decoration: InputDecoration(
          labelText: tr('ملاحظة (اختياري)', 'Note (optional)'),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _saving || _next.at == null || _next.missing != null
            ? null
            : _save,
        child: Text(tr('حفظ', 'Save')),
      ),
    ],
  );
}
