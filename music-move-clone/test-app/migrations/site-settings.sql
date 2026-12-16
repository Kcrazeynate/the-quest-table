-- Site-wide settings (fix-batch item 28)
--
-- A key/value table for settings the whole site shares, starting
-- with the AI Chat watcher hours. The hook that wakes Rick to reply
-- runs outside the app, so it cannot read localStorage; it reads
-- this table through the service key instead. The app reads and
-- writes it from Settings (story group, "AI Chat hours" card).
--
-- This table holds PUBLIC-SAFE settings only: values any signed-in
-- player may read. Do not store keys, webhook URLs, or other
-- secrets here. The read policy below allowlists the keys that may
-- be read; add a new key to that list deliberately when a new
-- public-safe setting is added.
--
-- Keys:
--   ai_chat_start  "HH:MM" in Pacific time, e.g. "09:00"
--   ai_chat_end    "HH:MM" in Pacific time, e.g. "23:30"
-- The hook treats the window as start-inclusive, end-exclusive,
-- and handles an overnight window (start later than end, e.g.
-- 22:00 to 06:00) by wrapping past midnight. If start equals end
-- the window is EMPTY (the watcher never runs); the app rejects
-- equal start and end so this cannot be set by accident. If a key
-- is missing or unreadable, the hook falls back to 09:00-23:30.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

create table if not exists public.site_settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

alter table public.site_settings enable row level security;

-- Time values for the AI Chat hours must be zero-padded "HH:MM"
-- (00-23 : 00-59). Other keys are unrestricted, so a future
-- setting can hold any value. Note: the pattern is
-- ([01][0-9]|2[0-3]), not ([0-9]|2[0-3]), because the latter
-- rejects zero-padded hours like "09:00".
alter table public.site_settings
  drop constraint if exists site_settings_time_chk;
alter table public.site_settings add constraint site_settings_time_chk
  check (key not in ('ai_chat_start', 'ai_chat_end')
    or value ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$');

-- updated_at refreshes on every update, using the existing
-- set_updated_at() function (same as ai_connections).
drop trigger if exists site_settings_updated_at on public.site_settings;
create trigger site_settings_updated_at
  before update on public.site_settings
  for each row execute function public.set_updated_at();

-- Reads are allowlisted to the public-safe keys. Any signed-in
-- player may read the hours; a new key must be added here
-- deliberately before the app can read it.
drop policy if exists "Signed-in read site settings" on public.site_settings;
create policy "Signed-in read site settings" on public.site_settings
  for select using (auth.uid() is not null
    and key in ('ai_chat_start', 'ai_chat_end'));

-- Only admins can change site settings. Nathan is in the admins
-- table, so he can save the hours; other players cannot.
drop policy if exists "Admins write site settings" on public.site_settings;
create policy "Admins write site settings" on public.site_settings
  for insert with check (public.is_admin());

drop policy if exists "Admins update site settings" on public.site_settings;
create policy "Admins update site settings" on public.site_settings
  for update using (public.is_admin()) with check (public.is_admin());

grant select, insert, update on public.site_settings to authenticated;

-- Seed the current hours (09:00-23:30) so the hook and the app have
-- a value from day one. Existing rows are left alone on re-run.
insert into public.site_settings (key, value)
values ('ai_chat_start', '09:00'), ('ai_chat_end', '23:30')
on conflict (key) do nothing;
