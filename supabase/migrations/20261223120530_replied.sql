-- Whether anybody ever answered this customer in the chat, also from outside
-- the app. Chats only show their newest message, so it is kept once seen.
alter table public.contacts add column replied boolean not null default false;
