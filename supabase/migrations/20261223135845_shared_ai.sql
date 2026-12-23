-- One AI key, the owner's, for everybody who pays. The free plan has no AI.
-- Only the edge function "assistant" gets near any of this.
drop table public.ai_keys;

create table public.ai_settings (
  id boolean primary key default true check (id),
  key text,
  -- What one subscriber may use in a month; an ordinary request counts as one.
  monthly_limit int not null default 1000 check (monthly_limit > 0),
  -- Why the key stopped working, for the owner to see.
  problem text
);
insert into public.ai_settings default values;

create table public.ai_usage (
  user_id uuid not null references auth.users on delete cascade,
  month date not null,
  units int not null default 0,
  tokens bigint not null default 0,
  primary key (user_id, month)
);
alter table public.ai_settings enable row level security;
alter table public.ai_usage enable row level security;
revoke all on public.ai_settings, public.ai_usage from anon, authenticated;
grant select, update on public.ai_settings to service_role;

-- Counts one request before it is made, so many at once cannot pass the limit.
create function public.ai_start(who uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.ai_settings;
  boss boolean := exists (select 1 from public.admins a where a.user_id = who);
begin
  if not boss and not public.is_pro(who) then
    return jsonb_build_object('code', 'plan');
  end if;
  select * into s from public.ai_settings;
  if s.key is null then
    return jsonb_build_object('code', 'nokey', 'admin', boss);
  end if;
  insert into public.ai_usage as u (user_id, month, units)
  values (who, date_trunc('month', now() at time zone 'utc')::date, 1)
  on conflict (user_id, month) do update set units = u.units + 1
    where boss or u.units < s.monthly_limit;
  if not found then return jsonb_build_object('code', 'limit'); end if;
  return jsonb_build_object('key', s.key, 'admin', boss);
end $$;

-- What it came to in the end: nothing when it failed, more when it was large.
create function public.ai_finish(who uuid, used int, used_tokens bigint, trouble text)
returns void language sql security definer set search_path = '' as $$
  update public.ai_usage u
    set units = greatest(0, u.units - 1 + used), tokens = u.tokens + used_tokens
    where u.user_id = who and u.month = date_trunc('month', now() at time zone 'utc')::date;
  update public.ai_settings s set problem = trouble
    where s.problem is distinct from trouble and (trouble is not null or used > 0);
$$;

create function public.ai_state(who uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with now_ as (select date_trunc('month', now() at time zone 'utc')::date as month),
  me as (select exists (select 1 from public.admins a where a.user_id = who) as admin)
  select jsonb_build_object(
    'admin', me.admin,
    'ready', s.key is not null,
    'limit', s.monthly_limit,
    'used', coalesce((select u.units from public.ai_usage u, now_
      where u.user_id = who and u.month = now_.month), 0)
  ) || case when me.admin then jsonb_build_object(
    'key', s.key,
    'problem', s.problem,
    'users', (select coalesce(jsonb_agg(x order by x.used desc), '[]') from (
      select coalesce(p.business, a.email) as name, u.units as used
      from public.ai_usage u
      join now_ on u.month = now_.month
      join auth.users a on a.id = u.user_id
      left join public.profiles p on p.user_id = u.user_id
      order by u.units desc limit 100
    ) x)
  ) else '{}' end
  from me, public.ai_settings s
$$;

revoke all on function public.ai_start(uuid), public.ai_state(uuid),
  public.ai_finish(uuid, int, bigint, text) from public, anon, authenticated;
grant execute on function public.ai_start(uuid), public.ai_state(uuid),
  public.ai_finish(uuid, int, bigint, text) to service_role;
