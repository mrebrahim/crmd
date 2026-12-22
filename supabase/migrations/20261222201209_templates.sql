-- Ready-made messages, with files kept in a private bucket under the owner's id.
create table public.templates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (length(trim(title)) > 0),
  body text,
  files jsonb not null default '[]' check (jsonb_typeof(files) = 'array'),
  created_at timestamptz not null default now()
);
create index templates_user on public.templates (user_id, created_at);
alter table public.templates enable row level security;
create policy own on public.templates for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.templates from anon;
grant select, insert, update, delete on public.templates to authenticated;

insert into storage.buckets (id, name, public, file_size_limit)
  values ('templates', 'templates', false, 31457280);
create policy templates_own on storage.objects for all to authenticated
  using (bucket_id = 'templates' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'templates' and (storage.foldername(name))[1] = (select auth.uid())::text);
