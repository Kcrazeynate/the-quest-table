-- Story Creator (DM tools, design DM-STORY-CREATOR-DESIGN.md).
-- Stories are the DM's adventures: fields are the underlying model.
-- Run this whole file once in the Supabase SQL editor (same project, lstaouwvgalwceswnwvi).
--
-- ADDITIVE ONLY. No existing table changes, no behaviour change until
-- the app code that uses this table deploys.
--
-- Field layout (from the research report's must-have list):
-- - Scalar must-have fields are columns: title, premise, blurb,
--   level range + party size, setting + tone, length, hook + alt,
--   players_know, villain name/goal/plan/motive, stakes +
--   failure_condition, climax, rewards, progression, dm_background.
-- - List fields live in `fields` (jsonb): locations, npcs, encounters,
--   secrets, quests, endings, plus should-have extras as they are added
--   (factions, doom clock, random tables, and so on). Each list item is
--   an object, so the AI draft and import parse can fill them and the
--   DM can edit them one by one.
-- - `visibility` (jsonb) is the field-level flag map: field name ->
--   'player' | 'dm' | 'revealed'. Unlisted fields default to DM-only,
--   except the blurb, hook, read-aloud and players_know, which default
--   to player-facing.
-- - `checklist` (jsonb) is the six-element check state (decision 4):
--   element key -> true/false, filled in by the AI and corrected by
--   the DM. The Start warning reads it; it never blocks.
-- - `campaign_id` is set when the story is started as a campaign
--   (Stage 4). `source_story_id` marks a copy taken when a campaign
--   starts from a shared story (Stage 5), so later edits to the
--   original do not change running campaigns.
--
-- Access: owner-only. Only the DM who created a story can read or
-- write it. Players never read this table directly, so the `visibility`
-- flags do not expose player-facing content by themselves: Stage 5
-- copies the player-facing projection into the campaign at start time,
-- and the shared-story read path must expose only the columns meant to
-- be shared, never dm_background or secrets. Foreign keys alone do not
-- check ownership, so the policy's WITH CHECK also requires that a
-- campaign_id belongs to the owner and a source_story_id is the owner's
-- own story (via the is_my_story helper below, security definer like
-- the is_campaign_* helpers, so it does not recurse into this policy).

begin;

create table if not exists public.stories (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid()
    references auth.users(id) on delete cascade,
  campaign_id uuid references public.campaigns(id) on delete set null,
  source_story_id uuid references public.stories(id) on delete set null,
  title text not null default 'Untitled story',
  premise text,
  blurb text,
  level_min int,
  level_max int,
  party_size int,
  start_level int,
  setting text,
  tone text,
  length text,
  hook text,
  hook_alt text,
  players_know text,
  dm_background text,
  villain_name text,
  villain_goal text,
  villain_plan text,
  villain_motive text,
  stakes text,
  failure_condition text,
  climax text,
  rewards text,
  progression text,
  structure text,
  status text not null default 'draft' check (status in ('draft', 'ready')),
  fields jsonb not null default '{}'::jsonb,
  visibility jsonb not null default '{}'::jsonb,
  checklist jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (level_min is null or (level_min between 1 and 20)),
  check (level_max is null or (level_max between 1 and 20)),
  check (start_level is null or (start_level between 1 and 20)),
  check (level_min is null or level_max is null or level_min <= level_max),
  check (party_size is null or party_size > 0),
  check (jsonb_typeof(fields) = 'object'
     and jsonb_typeof(visibility) = 'object'
     and jsonb_typeof(checklist) = 'object')
);

create index if not exists stories_owner_id_idx on public.stories (owner_id);
create index if not exists stories_campaign_id_idx on public.stories (campaign_id);
create index if not exists stories_source_story_id_idx on public.stories (source_story_id);

-- Authenticated only. No grant to anon: a future policy mistake must not
-- expose the table to logged-out users.
grant select, insert, update, delete on public.stories to authenticated;

alter table public.stories enable row level security;

-- Helper for the policy below: is this story mine? Security definer so
-- it reads past RLS instead of recursing into this table's own policy.
create or replace function public.is_my_story(p_story uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.stories
    where id = p_story
      and owner_id = auth.uid()
  );
$$;

revoke execute on function public.is_my_story(uuid) from public, anon;
grant execute on function public.is_my_story(uuid) to authenticated;

drop policy if exists "owner all" on public.stories;
create policy "owner all" on public.stories for all to authenticated
  using (auth.uid() = owner_id)
  with check (
    auth.uid() = owner_id
    and (campaign_id is null or public.is_campaign_owner(campaign_id))
    and (source_story_id is null or public.is_my_story(source_story_id))
  );

-- Auto-update updated_at on story changes. Generic trigger function,
-- reusable by later tables (campaign_ratings has its own per-table one
-- from Phase 3; it is left alone).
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

drop trigger if exists stories_updated_at on public.stories;
create trigger stories_updated_at
  before update on public.stories
  for each row execute function public.set_updated_at();

commit;

-- Sanity check: the table exists and is empty.
-- select count(*) from public.stories;
