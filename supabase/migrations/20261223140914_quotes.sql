-- Quotations: the business's details once, then a list of items each time.
create table public.companies (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) between 1 and 200),
  address text check (length(address) <= 500),
  phone text check (length(phone) <= 200),
  email text check (length(email) <= 200),
  tax_number text check (length(tax_number) <= 100),
  currency text not null default 'جنيه' check (length(trim(currency)) between 1 and 20),
  terms text check (length(terms) <= 3000),
  -- Its place in the "templates" bucket.
  logo text
);

create table public.quotes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  -- Counts up for each user; the trigger gives it out.
  number int not null default 0,
  contact_id uuid,
  customer text not null check (length(trim(customer)) between 1 and 200),
  items jsonb not null check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 200),
  discount numeric not null default 0 check (discount >= 0),
  discount_percent boolean not null default false,
  tax_rate numeric not null default 0 check (tax_rate between 0 and 100),
  notes text check (length(notes) <= 3000),
  valid_until date,
  created_at timestamptz not null default now(),
  unique (user_id, number),
  check (not discount_percent or discount <= 100),
  -- The quotation outlives the customer's entry.
  foreign key (contact_id, user_id) references public.contacts (id, user_id) on delete set null (contact_id)
);
create index on public.quotes (contact_id, user_id);

create function public.number_quote() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    new.number := old.number;
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('quote ' || new.user_id, 0));
  select coalesce(max(q.number), 0) + 1 into new.number
    from public.quotes q where q.user_id = new.user_id;
  return new;
end $$;
revoke all on function public.number_quote() from public, anon, authenticated;
create trigger number_quote before insert or update on public.quotes
  for each row execute function public.number_quote();

alter table public.companies enable row level security;
alter table public.quotes enable row level security;
revoke all on public.companies, public.quotes from anon;
create policy own on public.companies for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy own on public.quotes for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
