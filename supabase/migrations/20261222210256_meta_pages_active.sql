-- A token reaches every Page the user manages; only the chosen ones bring
-- customers. Those linked before this keep working.
alter table public.meta_pages add column active boolean not null default true;
alter table public.meta_pages alter column active set default false;
grant update (active) on public.meta_pages to authenticated;

-- Takes back what a Page brought in, except whoever was worked on: rated,
-- contacted, given a number, commented on or planned for.
create function public.remove_untouched(page text) returns integer
language sql security invoker set search_path = '' as $$
  with gone as (
    delete from public.contacts c
    where c.user_id = (select auth.uid()) and c.meta_page = page
      and c.status = 'inbox' and c.last_contact_at is null
      and c.phone is null and c.wa_id is null
      and not exists (select 1 from public.activities a where a.contact_id = c.id)
      and not exists (select 1 from public.followups f where f.contact_id = c.id)
    returning 1
  )
  select count(*)::integer from gone;
$$;
revoke all on function public.remove_untouched(text) from public, anon;
grant execute on function public.remove_untouched(text) to authenticated;
