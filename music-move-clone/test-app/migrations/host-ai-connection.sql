-- Host AI connection (DM tools Stage 2, design DM-STORY-CREATOR-DESIGN.md).
-- One API connection for the whole site: a paying member (host)
-- connects their AI once, with an API key in Settings, and that
-- same connection powers the story creator drafting and the
-- campaign AI. A base or free player joining a paid host's
-- campaign needs no AI of their own: the host's connected AI
-- covers the whole campaign, and AI chat is how players reach it.
-- So the key cannot live only in the host's browser: it is stored
-- once, account-level, here.
-- Run this whole file once in the Supabase SQL editor (same project, lstaouwvgalwceswnwvi).
--
-- The host can turn the connection off (enabled flag) so nobody
-- can use the allotment: when off, the story creator and the
-- campaign AI do not use the key.
--
-- Known limitation, from review 2026-11-30: the key is stored in
-- plaintext here, readable back by the owner (the host's browser
-- needs it to call Gemini directly for drafting). Player-facing AI
-- (AI chat) must NOT read this table from the browser. Stage 4
-- adds a Supabase Edge Function that loads the key with the
-- service role, checks campaign membership, the enabled flag, and
-- the paid-host rule, and calls Gemini with the x-goog-api-key
-- header; the key then moves to Supabase Vault and this table
-- keeps only the secret id. That is also where per-campaign and
-- per-player rate limits and spending caps will live.
--
-- ADDITIVE ONLY. No existing table changes.
--
-- Access: owner-only. Only the account that saved the key can read
-- it. The app reads the signed-in user's row when it needs the key,
-- and never logs it or sends it anywhere except
-- generativelanguage.googleapis.com.

begin;

create table if not exists public.ai_connections (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  provider text not null default 'gemini' check (provider in ('gemini')),
  api_key text not null check (char_length(api_key) > 0 and char_length(api_key) <= 512),
  enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (owner_id)
);

-- One connection per account. The unique owner_id is already an
-- index and the upsert conflict target, so no separate index.

-- Authenticated only. The explicit grant does not remove anon's
-- default privileges on a new public table, so revoke anon outright.
-- RLS would still block anon (no policy applies to it); this is
-- defense in depth.
grant select, insert, update, delete on public.ai_connections to authenticated;
revoke all on public.ai_connections from anon;

alter table public.ai_connections enable row level security;

drop policy if exists "owner all" on public.ai_connections;
create policy "owner all" on public.ai_connections for all to authenticated
  using (auth.uid() = owner_id)
  with check (auth.uid() = owner_id);

-- Auto-update updated_at on changes. Same generic trigger function
-- as stories (create or replace, so running both migrations is fine).
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists ai_connections_updated_at on public.ai_connections;
create trigger ai_connections_updated_at
  before update on public.ai_connections
  for each row execute function public.set_updated_at();

commit;

-- Sanity check: the table exists and is empty.
-- select count(*) from public.ai_connections;
