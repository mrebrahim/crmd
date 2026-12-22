-- The user's linked Facebook Pages (with their Instagram). The edge function
-- "meta" writes them; the app only reads, picks the account, and unlinks.
create table public.meta_pages (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  page_id text not null,
  name text not null,
  instagram text,
  account_id uuid,
  created_at timestamptz not null default now(),
  primary key (user_id, page_id),
  foreign key (account_id, user_id) references public.accounts (id, user_id)
    on delete set null (account_id)
);
create index meta_pages_account on public.meta_pages (account_id, user_id);
alter table public.meta_pages enable row level security;
create policy own on public.meta_pages for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.meta_pages from anon, authenticated;
grant select, delete, update (account_id) on public.meta_pages to authenticated;
grant all on public.meta_pages to service_role;

-- Tokens never reach the app: no policy and no grant, only the edge function.
create table public.meta_tokens (
  user_id uuid not null,
  page_id text not null,
  token text not null,
  primary key (user_id, page_id),
  foreign key (user_id, page_id) references public.meta_pages (user_id, page_id) on delete cascade
);
alter table public.meta_tokens enable row level security;
revoke all on public.meta_tokens from anon, authenticated;
grant all on public.meta_tokens to service_role;

-- "messenger:<person>" or "instagram:<person>", as that Page knows them.
alter table public.contacts add column meta_id text, add column meta_page text;
create unique index contacts_meta on public.contacts (user_id, meta_page, meta_id) where meta_id is not null;
