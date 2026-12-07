s a
--     level_changed event (key 'level-start:<id>') when
--     level >= 5, so the tier is awarded at creation, not only on
--     a later level change.
--   * Idempotency keys make every emission re-runnable: a trigger firing
--     twice, or the backfill running twice, cannot double-award.
--     user_achievements (user_id, key, tier) PK is the second layer.
-- ============================================================================

set local lock_timeout = '5s';

-- ============================================================================
-- 1. Tables
-- ============================================================================

create table if not exists public.achievement_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null,
  campaign_id uuid references public.campaigns(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  character_id uuid references public.characters(id) on delete set null,
  payload jsonb not null default '{}'::jsonb,
  idempotency_key text,
  origin text not null default 'live'
    check (origin in ('live', 'backfill')),
  created_at timestamptz not null default now()
);

-- Unique idempotency key where present; NULL keys (manual / legacy rows)
-- are allowed more than once, hence a partial unique index, not a
-- table constraint.
create unique index if not exists achievement_events_idempotency_key
  on public.achievement_events (idempotency_key)
  where idempotency_key is not null;

create index if not exists achievement_events_user_type_created
  on public.achievement_events (user_id, event_type, created_at);

create table if not exists public.achievement_definitions (
  key text primary key,
  name text not null,
  image text not null,
  how text not null,
  rule_type text not null check (rule_type in
    ('first_event', 'count_events', 'count_distinct', 'threshold',
     'event_flag', 'state_check')),
  event_type text,
  threshold integer,
  tier_steps integer[],
  tier_step integer,
  tier_cap integer,
  distinct_field text,
  value_field text,
  value_source text not null default 'payload'
    check (value_source in ('payload', 'max_gold_on_hand')),
  payload_filter jsonb,
  flag_field text,
  state_rule text check (state_rule in
    ('both_sides', 'story_continues', 'table_regular',
     'story_worth_playing')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Completion snapshot (second hold review, 2026-12-06): one row per
-- completed campaign, written by the campaign_completed trigger at
-- the moment of completion. Roster + roles + member count as they
-- stood THEN. The story_started trigger reads the predecessor's row
-- here; it never re-reads campaign_members at start time, so members
-- leaving or joining between a completion and the next start cannot
-- rewrite history. No row = the campaign completed before the
-- tracker existed (or the backfill, which deliberately writes none)
-- and the_story_continues fails closed for it. Rows are never
-- updated: a campaign completes once (the trigger returns early if
-- completed_at was already set).
create table if not exists public.campaign_completion_snapshots (
  campaign_id uuid primary key references public.campaigns(id) on delete cascade,
  party_id uuid references public.parties(id) on delete set null,
  completed_at timestamptz not null,
  member_ids jsonb not null default '[]'::jsonb,
  roles jsonb not null default '{}'::jsonb,
  member_count integer not null default 0,
  created_at timestamptz not null default now()
);

-- First-start mark (second hold review, 2026-12-06): set by the
-- story_started trigger when a campaign genuinely starts at its
-- table. A later switch back to the same campaign is a resume, not
-- a start, and emits no story_started event. Pre-launch campaigns
-- get a best-effort mark in §7 below (completed_at, or character
-- evidence, or currently-active); only null-ness is load-bearing.
-- Campaigns §7 leaves unmarked are NOT treated as genuine starts
-- by the trigger: their first post-launch activation is ambiguous
-- (third hold review, 2026-12-06) and is recorded with no
-- predecessor, so the_story_continues cannot fire from it.
alter table public.campaigns
  add column if not exists first_started_at timestamptz;

-- Launch marker (third hold review, 2026-12-06): the moment the
-- tracker went live. The story_started trigger compares a
-- campaign's created_at against this row to tell a pre-launch
-- campaign (which may have started before the tracker existed,
-- with no surviving proof) from a post-launch one (whose first
-- activation the trigger itself witnesses). One row, written once
-- by this migration; never updated. RLS enabled with no policies
-- and no grants: only the migration owner reads/writes it, and
-- the security-definer trigger reads it past RLS.
create table if not exists public.achievement_tracker_launch (
  id integer primary key check (id = 1),
  launched_at timestamptz not null default now()
);
insert into public.achievement_tracker_launch (id, launched_at)
values (1, now())
on conflict (id) do nothing;
alter table public.achievement_tracker_launch enable row level security;
revoke all on public.achievement_tracker_launch from public, anon, authenticated;

-- Membership-created flag (fourth hold review, 2026-12-06): set by
-- respond_campaign_invite (§5b) from the party_members INSERT's
-- actual row count (GET DIAGNOSTICS after ON CONFLICT DO NOTHING).
-- TRUE means this acceptance's transaction actually inserted the
-- joiner's party_members row; FALSE means it inserted nothing (the
-- joiner was already a member, or the campaign has no party);
-- NULL means the invite was answered before this column existed
-- (unknown — fail closed). The invite_accepted trigger reads this
-- flag, never a timestamp comparison. A direct status update that
-- bypasses the RPC leaves NULL and earns nothing.
alter table public.campaign_invites
  add column if not exists membership_created boolean;

-- Sixth hold review (2026-12-06): a stale TRUE must not be able to
-- sit on a pending invite and be carried into a later acceptance.
-- The flag is written only by respond_campaign_invite (section 5b),
-- which sets it unconditionally on every answer, and a new invite
-- row starts NULL (send_campaign_invite never sets it). This CHECK
-- is the database-level backstop: membership_created may be TRUE
-- only on an accepted invite, and it must be NULL while the invite
-- is still pending -- so no writer, privileged or otherwise, can
-- leave a TRUE on a row that has not been accepted yet.
-- (No IF NOT EXISTS for ADD CONSTRAINT in Postgres: the DO block
-- below adds it only when pg_constraint does not already have it,
-- so re-running this chunk is safe.)
do $do$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'campaign_invites_membership_created_state'
       and conrelid = 'public.campaign_invites'::regclass) then
    alter table public.campaign_invites
      add constraint campaign_invites_membership_created_state
      check ((membership_created is not true or status = 'accepted')
         and (status <> 'pending' or membership_created is null));
  end if;
end
$do$;

-- Server-recorded story activation (sixth hold review, 2026-12-06):
-- one row per campaign, written by the story_started trigger at
-- genuine first activation. It is the ONLY association
-- a_story_worth_playing may be awarded from: the source story,
-- the campaign, and the INITIATING account (the session user who
-- caused the activation -- auth.uid() in the trigger -- never
-- campaigns.owner_id, which is the campaign's creator and may not
-- be the account that switched the party to it). source_story_id /
-- author_id are filled only when exactly one copy row proves them
-- (see the trigger); a campaign with no copy, or with more than
-- one copy row, leaves them NULL and earns the author nothing.
-- DEFERRED (seventh hold review, 2026-12-06) and the copy trigger
-- is REMOVED, so NOTHING fills source_story_id / author_id in
-- when the copy arrives AFTER the activation (the app's
-- shared-story flow activates first, then copies): a later copy
-- leaves this row UNCHANGED — source/author stay NULL, no author
-- event is emitted, and the deferred badge earns nothing. The
-- clone plan (app-diff Step 2 probe 10e) asserts exactly that.
-- RLS enabled with no policies and no grants: only the
-- migration owner / security-definer triggers read or write it;
-- the browser can neither write it nor read it.
create table if not exists public.achievement_story_activations (
  campaign_id uuid primary key references public.campaigns(id) on delete cascade,
  party_id uuid references public.parties(id) on delete set null,
  starter_user_id uuid references auth.users(id) on delete set null,
  activated_at timestamptz not null default now(),
  source_story_id uuid references public.stories(id) on delete set null,
  author_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.achievement_story_activations enable row level security;
revoke all on public.achievement_story_activations from public, anon, authenticated;

-- ============================================================================
-- 2. Rule registry — all 22 definitions (wave 2 inactive until wave 2)
-- ============================================================================
-- Re-runnable: ON CONFLICT refreshes name/image/how/rule columns so a
-- re-run picks up wording fixes without duplicating rows.

insert into public.achievement_definitions
  (key, name, image, how, rule_type, event_type, threshold, tier_steps,
   tier_step, tier_cap, distinct_field, value_field, value_source,
   payload_filter, flag_field, state_rule, active)
values
  ('first_character', 'First Character', 'first-character',
   'Create your first character.',
   'first_event', 'character_created',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('seasoned_adventurer', 'Seasoned Adventurer', 'seasoned-adventurer',
   'Get a character to level 5. Higher tiers land at levels 10, 15, and 20.',
   'threshold', 'level_changed',
   5, array[5, 10, 15, 20], null, null, null, 'level_to', 'payload',
   null, null, null, true),

  ('published_storyteller', 'Published Storyteller', 'published-storyteller',
   'Publish a story to the Mission Board.',
   'first_event', 'story_published',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('both_sides_of_the_screen', 'Both Sides of the Screen', 'both-sides-of-the-screen',
   'Complete one campaign as a player and one as the DM.',
   'state_check', 'campaign_completed',
   null, null, null, null, null, null, 'payload', null, null,
   'both_sides', true),

  ('the_story_continues', 'The Story Continues', 'the-story-continues',
   'Finish a story, then start the next story at the same table with at least 2 of the same players.',
   'state_check', 'story_started',
   null, null, null, null, null, null, 'payload', null, null,
   'story_continues', true),

  ('welcoming_table', 'Welcoming Table', 'welcoming-table',
   'Invite someone who joins your table.',
   'first_event', 'invite_accepted',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('first_spell', 'First Spell', 'first-spell',
   'Cast your first spell.',
   'first_event', 'spell_cast',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('questing', 'Questing', 'questing',
   'Complete quests.',
   'count_events', 'quest_done',
   null, array[1, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70,
               75, 80, 85, 90, 95, 100],
   null, null, null, null, 'payload', null, null, null, true),

  ('treasure_hunter', 'Treasure Hunter', 'treasure-hunter',
   'Save up 500 gold on one character. Higher tiers land every 500 gold.',
   'threshold', 'gold_gained',
   500, null, 500, 10000, null, 'gold_to', 'payload',
   null, null, null, true),

  ('first_review', 'First Review', 'first-review',
   'Rate a story or campaign you played.',
   'first_event', 'review_submitted',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('five_star_story', 'Five-Star Story', 'five-star-story',
   'Receive a five-star rating on a story you published.',
   'first_event', 'rating_received',
   null, null, null, null, null, null, 'payload',
   '{"rating": 5}'::jsonb, null, null, true),

  -- DEFERRED (seventh hold review, 2026-12-06): inactive in wave 1.
  -- No author event is emitted anywhere, so this row can never be
  -- awarded live; the backfill writes no story_started events.
  ('a_story_worth_playing', 'A Story Worth Playing', 'a-story-worth-playing',
   'Have other people start your published story.',
   'state_check', 'story_started',
   null, null, null, null, null, null, 'payload', null, null,
   'story_worth_playing', false),

  ('new_tables_new_friends', 'New Tables, New Friends', 'new-tables-new-friends',
   'Play at five different tables.',
   'count_distinct', 'table_joined',
   null, array[5], null, null, 'party_id', null, 'payload',
   null, null, null, true),

  ('table_regular', 'Table Regular', 'table-regular',
   'Complete 3 stories at the same table.',
   'state_check', 'c