-- A follow-up may send ready-made messages by itself. Moving from 'waiting' to
-- 'sending' is what claims it, so that two phones never both send it.
alter table public.followups
  add column template_ids uuid[],
  add column send_state text check (send_state in ('waiting','sending','sent','failed')),
  add column send_note text,
  add constraint followups_auto check (
    (template_ids is null and send_state is null)
    or (kind = 'message' and cardinality(template_ids) between 1 and 10 and send_state is not null)
  );
