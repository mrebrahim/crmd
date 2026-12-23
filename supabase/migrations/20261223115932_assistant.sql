-- What the assistant may tell customers, written or read from files.
create table public.knowledge (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (length(trim(title)) > 0),
  body text not null check (length(trim(body)) between 1 and 100000),
  created_at timestamptz not null default now()
);
create index knowledge_user on public.knowledge (user_id, created_at);
alter table public.knowledge enable row level security;
create policy own on public.knowledge for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.knowledge from anon;
grant select, insert, update, delete on public.knowledge to authenticated;
grant select on public.knowledge to service_role;

-- The Gemini key never reaches the app: no policy and no grant, only the edge
-- function "assistant".
create table public.ai_keys (
  user_id uuid primary key references auth.users on delete cascade,
  key text not null
);
alter table public.ai_keys enable row level security;
revoke all on public.ai_keys from anon, authenticated;
grant all on public.ai_keys to service_role;
