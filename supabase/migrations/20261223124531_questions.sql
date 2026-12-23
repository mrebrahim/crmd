-- What customers ask and how the user answers it, gathered from the chats and
-- suggested by the assistant. Nothing is told to customers before the user
-- approves it.
create table public.questions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  question text not null check (length(trim(question)) between 1 and 1000),
  answer text not null default '' check (length(answer) <= 5000),
  approved boolean not null default false,
  created_at timestamptz not null default now(),
  check (not approved or length(trim(answer)) > 0)
);
create index questions_user on public.questions (user_id, created_at);
alter table public.questions enable row level security;
create policy own on public.questions for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.questions from anon;
grant select, insert, update, delete on public.questions to authenticated;
grant select on public.questions to service_role;
