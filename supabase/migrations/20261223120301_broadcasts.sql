-- One message to many customers, sent one at a time while the app is open.
-- Each customer's line is kept, so stopping halfway never sends twice.
create table public.broadcasts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  body text not null check (length(trim(body)) > 0),
  every_seconds int not null check (every_seconds >= 30),
  daily int not null check (daily between 1 and 200),
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  unique (id, user_id)
);
create unique index broadcasts_open on public.broadcasts (user_id) where ended_at is null;

create table public.broadcast_targets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  broadcast_id uuid not null,
  contact_id uuid not null,
  code text not null,
  state text not null default 'waiting' check (state in ('waiting','sent','failed','skipped')),
  at timestamptz,
  unique (broadcast_id, contact_id),
  foreign key (broadcast_id, user_id) references public.broadcasts (id, user_id) on delete cascade,
  foreign key (contact_id, user_id) references public.contacts (id, user_id) on delete cascade
);
create index broadcast_targets_broadcast on public.broadcast_targets (broadcast_id, user_id);
create index broadcast_targets_contact on public.broadcast_targets (contact_id, user_id);
create index broadcast_targets_sent on public.broadcast_targets (user_id, at);

alter table public.broadcasts enable row level security;
alter table public.broadcast_targets enable row level security;
create policy own on public.broadcasts for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy own on public.broadcast_targets for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.broadcasts, public.broadcast_targets from anon;
grant select, insert, update, delete on public.broadcasts, public.broadcast_targets to authenticated;

-- Asked not to get messages like these.
alter table public.contacts add column no_broadcast boolean not null default false;
