-- The title WhatsApp shows for a chat, to recognise the customer when the
-- chat is saved under a name and shows no number.
alter table public.contacts add column wa_name text;
