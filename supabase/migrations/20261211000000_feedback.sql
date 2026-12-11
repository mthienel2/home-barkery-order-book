-- In-app feedback. Bakers can send; nobody can read it through the API (read it in the dashboard).
create table public.feedback (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  message      text not null check (length(message) between 1 and 5000),
  reply_to     text check (reply_to is null or length(reply_to) <= 320),
  app_version  text,
  device       text,
  os_version   text,
  created_at   timestamptz not null default now()
);
create index feedback_created_idx on public.feedback (created_at desc);
create index feedback_user_idx on public.feedback (user_id);

alter table public.feedback enable row level security;
create policy "users send their own feedback" on public.feedback for insert to authenticated
  with check (user_id = (select auth.uid()));
grant insert on public.feedback to authenticated;
