-- Customers arrive by themselves from WhatsApp: "inbox" is not sorted yet,
-- "ignored" is someone who is not a customer and must not come back.
alter table public.contacts add column wa_id text;
alter table public.contacts drop constraint contacts_status_check;
alter table public.contacts add constraint contacts_status_check check
  (status in ('inbox','lead','qualified','negotiation','meeting','closed','lost','ignored'));
create unique index contacts_wa on public.contacts (user_id, account_id, wa_id) where wa_id is not null;
