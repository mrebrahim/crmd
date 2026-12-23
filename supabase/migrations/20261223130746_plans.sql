-- Free: one WhatsApp number. Pro: any number of them, and Facebook Pages.
-- What anybody paid is only ever written by the server or an admin.

create table public.profiles (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  business text not null check (length(trim(business)) between 1 and 100),
  sector text not null check (length(trim(sector)) between 1 and 100),
  created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;
create policy own on public.profiles for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.profiles from anon;
grant select, insert, update on public.profiles to authenticated;
grant select on public.profiles to service_role;

create table public.admins (
  user_id uuid primary key references auth.users on delete cascade
);
alter table public.admins enable row level security;
revoke all on public.admins from anon, authenticated;

-- Where to pay. A single row, filled in by hand: it is not for the repository.
create table public.app_settings (
  id boolean primary key default true check (id),
  monthly_link text,
  yearly_link text,
  portal_link text,
  instapay_phone text,
  instapay_link text,
  egp_month int check (egp_month > 0),
  egp_year int check (egp_year > 0)
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;
insert into public.app_settings default values;

-- Stripe tells about a subscription and about whose it is in two messages,
-- in any order, so either half may be missing for a moment.
create table public.subscriptions (
  id text primary key,
  user_id uuid references auth.users on delete cascade,
  source text not null check (source in ('stripe', 'instapay', 'gift')),
  plan text check (plan in ('month', 'year')),
  until timestamptz,
  renews boolean not null default false,
  event_at timestamptz,
  created_at timestamptz not null default now()
);
create index subscriptions_user on public.subscriptions (user_id, until);
alter table public.subscriptions enable row level security;
revoke all on public.subscriptions from anon, authenticated;

-- InstaPay has no way to tell us, so the customer sends the reference and an
-- admin looks it up.
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  plan text not null check (plan in ('month', 'year')),
  sender text not null check (length(trim(sender)) between 1 and 100),
  reference text not null check (length(trim(reference)) between 1 and 100),
  state text not null default 'waiting' check (state in ('waiting', 'approved', 'refused')),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create unique index payments_waiting on public.payments (user_id) where state = 'waiting';
create index payments_user on public.payments (user_id, created_at);
alter table public.payments enable row level security;
create policy own_read on public.payments for select to authenticated
  using (user_id = (select auth.uid()));
create policy own_add on public.payments for insert to authenticated
  with check (user_id = (select auth.uid()) and state = 'waiting');
revoke all on public.payments from anon, authenticated;
grant select on public.payments to authenticated;
grant insert (plan, sender, reference) on public.payments to authenticated;

create function public.is_pro(who uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.subscriptions s where s.user_id = who and s.until > now()
  )
$$;
revoke all on function public.is_pro(uuid) from public, anon, authenticated;
grant execute on function public.is_pro(uuid) to service_role;

create function public.limit_accounts() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- Two at the same moment must not both be the first.
  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
  if not public.is_pro(new.user_id)
    and exists (select 1 from public.accounts a where a.user_id = new.user_id)
  then
    raise exception 'plan_limit';
  end if;
  return new;
end $$;
revoke all on function public.limit_accounts() from public, anon, authenticated;
create trigger limit_accounts before insert on public.accounts
  for each row execute function public.limit_accounts();

create function public.limit_pages() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_pro(new.user_id) then raise exception 'plan_limit'; end if;
  return new;
end $$;
revoke all on function public.limit_pages() from public, anon, authenticated;
create trigger limit_pages before insert on public.meta_pages
  for each row execute function public.limit_pages();

-- All the app has to know about the user's plan, in one question.
create function public.billing() returns jsonb
language sql stable security definer set search_path = '' as $$
  with best as (
    select s.* from public.subscriptions s
    where s.user_id = auth.uid() and s.until > now()
    order by s.until desc limit 1
  ), me as (
    select exists (select 1 from public.admins a where a.user_id = auth.uid()) as admin
  )
  select jsonb_build_object(
    'user_id', auth.uid(),
    'email', (select u.email from auth.users u where u.id = auth.uid()),
    'profile', (select jsonb_build_object('business', p.business, 'sector', p.sector)
      from public.profiles p where p.user_id = auth.uid()),
    'subscription', (select jsonb_build_object(
      'source', b.source, 'plan', b.plan, 'until', b.until, 'renews', b.renews) from best b),
    'payment', (select p.state from public.payments p
      where p.user_id = auth.uid() order by p.created_at desc limit 1),
    'admin', me.admin,
    'waiting', case when me.admin
      then (select count(*) from public.payments p where p.state = 'waiting') else 0 end,
    'settings', (select to_jsonb(s) - 'id' from public.app_settings s)
  ) from me where auth.uid() is not null
$$;

create function public.waiting_payments() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.admins a where a.user_id = auth.uid()) then
    raise exception 'not_admin';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'plan', p.plan, 'sender', p.sender, 'reference', p.reference,
      'created_at', p.created_at, 'email', u.email, 'business', f.business
    ) order by p.created_at), '[]')
    from public.payments p
    join auth.users u on u.id = p.user_id
    left join public.profiles f on f.user_id = p.user_id
    where p.state = 'waiting'
  );
end $$;

create function public.decide_payment(payment uuid, approve boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.payments;
begin
  if not exists (select 1 from public.admins a where a.user_id = auth.uid()) then
    raise exception 'not_admin';
  end if;
  update public.payments
    set state = case when approve then 'approved' else 'refused' end, decided_at = now()
    where id = payment and state = 'waiting'
    returning * into p;
  if p.id is null or not approve then return; end if;
  -- Paying early adds to what is left.
  insert into public.subscriptions (id, user_id, source, plan, until)
  values ('instapay:' || p.id, p.user_id, 'instapay', p.plan,
    greatest(now(), coalesce((select max(s.until) from public.subscriptions s
      where s.user_id = p.user_id), now()))
    + case p.plan when 'year' then interval '1 year' else interval '1 month' end);
end $$;

create function public.save_egp_prices(month int, year int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.admins a where a.user_id = auth.uid()) then
    raise exception 'not_admin';
  end if;
  update public.app_settings set egp_month = month, egp_year = year where id;
end $$;

revoke all on function public.billing(), public.waiting_payments(),
  public.decide_payment(uuid, boolean), public.save_egp_prices(int, int) from public, anon;
grant execute on function public.billing(), public.waiting_payments(),
  public.decide_payment(uuid, boolean), public.save_egp_prices(int, int) to authenticated;

-- Called by the edge function "stripe-webhook" after it checked the signature.
create function public.stripe_owner(subscription text, owner uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.subscriptions (id, user_id, source)
  select 'stripe:' || subscription, u.id, 'stripe' from auth.users u where u.id = owner
  on conflict (id) do update set user_id = excluded.user_id
$$;

create function public.stripe_state(
  subscription text, plan text, until timestamptz, renews boolean,
  event_at timestamptz, first boolean
) returns void language sql security definer set search_path = '' as $$
  insert into public.subscriptions as s (id, source, plan, until, renews, event_at)
  values ('stripe:' || subscription, 'stripe', plan, until, renews, event_at)
  on conflict (id) do update set plan = excluded.plan, until = excluded.until,
    renews = excluded.renews, event_at = excluded.event_at
  -- Messages can arrive late: news never gives way to something older, and
  -- "created" is always the oldest.
  where s.event_at is null or (not first and excluded.event_at >= s.event_at)
$$;
revoke all on function public.stripe_owner(text, uuid),
  public.stripe_state(text, text, timestamptz, boolean, timestamptz, boolean)
  from public, anon, authenticated;
grant execute on function public.stripe_owner(text, uuid),
  public.stripe_state(text, text, timestamptz, boolean, timestamptz, boolean) to service_role;

-- Takes everything of the user's along. A running Stripe subscription would
-- go on charging a user who no longer exists, so that has to be stopped first.
create function public.delete_me() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.subscriptions s
    where s.user_id = auth.uid() and s.renews and s.until > now())
  then
    raise exception 'still_renewing';
  end if;
  delete from auth.users where id = auth.uid();
end $$;
revoke all on function public.delete_me() from public, anon;
grant execute on function public.delete_me() to authenticated;

-- Read by the edge functions alone; filled in by hand.
create table public.server_secrets (
  name text primary key,
  value text not null
);
alter table public.server_secrets enable row level security;
revoke all on public.server_secrets from anon, authenticated;
grant select on public.server_secrets to service_role;
