-- Every row belongs to one user; RLS keeps each user's data private.
create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  color bigint not null default 4280391411,
  whatsapp_app text not null default 'any' check (whatsapp_app in ('any','personal','business')),
  created_at timestamptz not null default now(),
  unique (id, user_id)
);

create table public.contacts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  account_id uuid,
  name text not null check (length(trim(name)) > 0),
  phone text,
  job text,
  company text,
  email text,
  website text,
  city text,
  address text,
  source text,
  deal_value numeric,
  about text,
  messenger text,
  instagram text,
  tiktok text,
  status text not null default 'lead'
    check (status in ('lead','qualified','negotiation','meeting','closed','lost')),
  last_contact_at timestamptz,
  created_at timestamptz not null default now(),
  unique (id, user_id),
  foreign key (account_id, user_id) references public.accounts (id, user_id)
    on delete set null (account_id)
);
create unique index contacts_user_phone on public.contacts (user_id, phone) where phone is not null;
create index contacts_account on public.contacts (account_id, user_id);

create table public.activities (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  contact_id uuid not null,
  type text not null check (type in
    ('call','whatsapp','messenger','instagram','tiktok','visit','meeting','note','status')),
  outcome text,
  body text,
  created_at timestamptz not null default now(),
  foreign key (contact_id, user_id) references public.contacts (id, user_id) on delete cascade
);
create index activities_contact on public.activities (contact_id, created_at desc);
create index activities_user on public.activities (user_id, created_at desc);

create table public.followups (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  contact_id uuid not null,
  kind text not null check (kind in ('call','message','visit','meeting')),
  due_at timestamptz not null,
  note text,
  done_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (contact_id, user_id) references public.contacts (id, user_id) on delete cascade
);
create index followups_contact on public.followups (contact_id, user_id);
create index followups_open on public.followups (user_id, due_at) where done_at is null;

alter table public.accounts enable row level security;
alter table public.contacts enable row level security;
alter table public.activities enable row level security;
alter table public.followups enable row level security;

create policy own on public.accounts for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy own on public.contacts for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy own on public.activities for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy own on public.followups for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

revoke all on public.accounts, public.contacts, public.activities, public.followups from anon;
grant select, insert, update, delete
  on public.accounts, public.contacts, public.activities, public.followups to authenticated;

-- Reaching out to a customer stamps the contact.
create function public.touch_contact() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.type not in ('note','status') then
    update public.contacts
      set last_contact_at = greatest(coalesce(last_contact_at, new.created_at), new.created_at)
      where id = new.contact_id;
  end if;
  return null;
end $$;
create trigger touch_contact after insert on public.activities
  for each row execute function public.touch_contact();

-- Status changes land in the timeline on their own.
create function public.log_status() returns trigger
language plpgsql set search_path = '' as $$
begin
  insert into public.activities (user_id, contact_id, type, outcome)
    values (new.user_id, new.id, 'status', new.status);
  return null;
end $$;
create trigger log_status after update of status on public.contacts
  for each row when (old.status is distinct from new.status)
  execute function public.log_status();
