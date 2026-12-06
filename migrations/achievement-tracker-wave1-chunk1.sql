-- ============================================================================
-- Achievement Tracker — Wave 1, chunk 1
-- ============================================================================
-- Status: DRAFT for Nathan + reviewer review. DO NOT RUN ON PRODUCTION.
-- Clone-test first, per the Phase B rule. Backfill is a separate file:
--   migrations/achievement-backfill-wave1.sql (dry-run counts, then run)
--
-- What this does
--   * achievement_events: append-only server-written event log.
--   * achievement_definitions: 22 badge rules as data (15 wave-1 active,
--     7 wave-2 inactive until wave 2 lands). Adding a badge later is one
--     INSERT here (+ art + one app display line), not a code change.
--   * record_achievement_event() / evaluate_achievements(): one generic
--     evaluator dispatched on rule_type. No `if key = ...` branches.
--   * recheck_achievements(): the ONLY safety net the app calls, after
--     check_achievements(); re-evaluates the caller's recent events
--     (event replay only, bounded 1-30 days). There is NO
--     reconcile-from-source-tables function in this chunk: the second
--     hold review (2026-12-06) removed reconcile_achievements()
--     outright. A missing historical event stays missing unless
--     authoritative evidence reconstructs it (see the backfill file);
--     a reconcile that derived awards from current source tables
--     credited quests to members who joined later, roles and member
--     counts as they stand now, and invites with no membership proof.
--     The only current-state derivations the tracker allows are the
--     explicitly approved ones, and they run at event/backfill time,
--     never in a reconcile scan (see "Approved current-state rules"
--     below).
--   * campaign_completion_snapshots: roster + roles + member count
--     captured at completion time by the campaign_completed trigger.
--     The story_started trigger reads the PREDECESSOR's snapshot,
--     never live campaign_members, so membership changes between a
--     completion and the next start cannot rewrite history.
--   * campaigns.first_started_at: set by the story_started trigger
--     on a campaign's first genuine start at its table. A later
--     switch back to the same campaign is a resume, not a start,
--     and emits no story_started event. An unmarked PRE-LAUNCH
--     campaign's first post-launch activation is ambiguous: it is
--     recorded, but with no predecessor, so the_story_continues
--     cannot fire from it (third hold review, 2026-12-06).
--   * achievement_tracker_launch: one row, the moment the tracker
--     went live. The story_started trigger uses it to tell a
--     pre-launch campaign (which may have started before the
--     tracker existed, with no surviving proof) from a post-launch
--     one (whose first activation the trigger itself witnesses).
--
-- Approved current-state rules (second hold review, 2026-12-06).
-- These are the ONLY derivations from current state the tracker
-- allows, and each is provable from the state it reads:
--   * treasure_hunter — the rule IS current state, but only as
--     RECORDED IN THE EVENT: the evaluator reads gold_to from the
--     gold event's payload (the balance at the moment it changed),
--     never a fresh max(gold) over live characters. A gold event
--     is the only thing that can award it, so recheck is strictly
--     event-only: a balance that reached 500 GP with no gold event
--     earns nothing on recheck. The backfill reads the same balance
--     as a snapshot dated at run time. value_source
--     'max_gold_on_hand' is RETIRED (third hold review,
--     2026-12-06): no definition may use it, and the validator
--     rejects it.
--   * seasoned_adventurer tiers — a character currently at level L
--     proves the level >= tier condition holds now (the rule is a
--     threshold on current level, not a memory of reaching it).
--     Live: level_changed events carry level_to. Backfill: a level
--     snapshot dated at run time.
--   * first_character — a non-companion, non-dismissed character row
--     existing now proves a character was created. (Event log is the
--     primary source; the backfill seeds it from the same rows.)
--   * character_for_every_occasion — the classes on the player's
--     current characters prove those classes were created.
--   * new_tables_new_friends — a party_members row proves the user
--     joined that table (joining is the decided proxy). Current rows
--     under-count tables a player left; that fails closed.
--   * published_storyteller / first_review / five_star_story —
--     a shared story row / a rating row proves the publication /
--     rating happened (rating rows are append-only evidence).
-- NOT approved from current state (removed with reconcile):
--   questing (a Done quest + current membership does not prove the
--   user was a member when it completed — quests carry no completion
--   time), welcoming_table (an accepted invite row does not prove
--   the membership was created), both_sides_of_the_screen and
--   table_regular (current role / member count are not the role /
--   count at completion — campaign_members.role IS updated by DM
--   handoff paths), the_story_continues (needs start sequence and
--   rosters at two moments; only live snapshots prove them).
--   * Triggers emit events at the point the thing already happens, so NO
--     existing RPC body is rewritten in this chunk. (That is deliberate:
--     rewriting spend_spell_slot / respond_campaign_invite /
--     create_party_campaign by hand-copying their bodies would drift.)
--
-- Locked decisions (Nathan, 2026-12-06, see
-- achievement-tracker-design.md)
--   Q1 Treasure Hunter: CURRENT gold on hand, tiered every 500 GP
--      (500, 1000, 1500, ... capped at 10,000 GP / 20 tiers). Not lifetime
--      earned, not a single gain. Awards are permanent once earned.
--   Q2 Questing tiers 1, then every 5 to 100.
--   Q3 Table Regular: 3 completed stories at the same table.
--   Q4 The Story Continues: same table + at least 2 of the same players.
--   Q5 rolls.natural column: wave 2 (not this chunk).
--   Q6 First Review: a story rating OR a campaign rating counts.
--   Q7 Back from the Brink: wave 2.
--   Q8 Boss flag: wave 2.
--   Q9 Waves: wave 1 = these 15, wave 2 = 7 combat/rolls badges.
--
-- Wave 1 (15, active): first_character, seasoned_adventurer,
--   published_storyteller, both_sides_of_the_screen, the_story_continues,
--   welcoming_table, first_spell, questing, treasure_hunter, first_review,
--   five_star_story, a_story_worth_playing, new_tables_new_friends,
--   table_regular, character_for_every_occasion.
-- Wave 2 (7, active = false here): natural_20, natural_1, boss_slayer,
--   flawless_victory, lifesaver, back_from_the_brink, last_one_standing.
--
-- Reviewer assumptions — RESOLVED (2026-12-06, verified against live
-- prod schema/code; see the review notes in the design doc)
--   A1 character_for_every_occasion: 3 distinct classes. LOCKED by the
--      backfill expectation: Nathan has 4 distinct classes, so the
--      backfill awards him this badge.
--   A2 Treasure Hunter tier cap 10,000 GP (20 tiers). Unbounded tiers
--      would mint a new user_achievements row per 500 GP forever.
--   A3/A4 story_continues overlap is SNAPSHOT-based, not read from
--      current membership. The campaign_completed trigger writes the
--      roster + roles + member count into
--      campaign_completion_snapshots AT COMPLETION TIME; the
--      story_started trigger reads the PREDECESSOR's snapshot row,
--      never live campaign_members. Membership changes between a
--      completion and the next start cannot rewrite history. The
--      predecessor is the campaign that was active immediately
--      before the switch (old.active_campaign_id), not "the latest
--      completed campaign at the party" — an unfinished story saved
--      in between must not let an older completion stand in for it.
--      A switch back to a campaign that already started at this
--      table (campaigns.first_started_at is set) is a RESUME and
--      emits no story_started event at all, even with overlap >= 2.
--      The backfill does NOT backfill the_story_continues and does
--      NOT write completion snapshots — surviving data cannot prove
--      start sequence / roster at completion (see the backfill file).
--      quest_done / campaign_completed backfill was REMOVED by the
--      second hold review (2026-12-06): current members, current
--      roles, and current member counts cannot prove who was there
--      at completion time. Live triggers fire at the real moment,
--      so live awards are exact.
--   A5 check_achievements() (the old 7) is NOT touched in this chunk.
--      The app keeps calling it; recheck_achievements() is called
--      alongside it (see achievement-tracker-wave1-app-diff.md).
--      There is no reconcile_achievements() any more (second hold
--      review, 2026-12-06): see the header note above.
--
-- Safety notes
--   * Events are server-written only: no INSERT/UPDATE/DELETE grants on
--     achievement_events to anon/authenticated; only security-definer
--     functions write it. Reads: own rows only.
--   * Trigger functions are SECURITY DEFINER (they must read
--     campaign_members / party_members regardless of the caller's RLS)
--     with search_path = '' and fully qualified public.* names.
--   * LOCK ORDER (second hold review, 2026-12-06, tightened by the
--     third, 2026-12-06 — the old "triggers take no locks" claim
--     was wrong and is withdrawn). record_achievement_event()
--     takes a per-user advisory lock (pg_advisory_xact_lock on
--     'achievement:<user_id>') for every recipient, so a
--     multi-recipient emitter DOES take locks. Deadlock rule, for
--     the WHOLE TRANSACTION, not per emitter: every advisory lock
--     in a transaction is taken in ASCENDING user_id order. Every
--     multi-recipient emitter loops its recipients in that order
--     (ORDER BY user_id), including the story-rating trigger,
--     which emits for TWO users (rater + author) and orders the
--     pair by user_id — so concurrent reciprocal ratings (A rates
--     B's story while B rates A's) take the same two locks in the
--     same order instead of deadlocking. Quest completion nests
--     campaign completion: the quest_done trigger locks the quest's
--     members (sorted), then maybe_auto_complete_campaign sets
--     completed_at and the campaign_completed trigger re-locks the
--     SAME members in the SAME order, in the SAME transaction —
--     advisory xact locks are re-entrant within a transaction, so
--     the nested completion cannot deadlock against the quest that
--     caused it.
--     CORRECTION (third hold review, 2026-12-06): the claim that
--     achievement work "never locks a party, campaign, character,
--     or quest row" was wrong. The story_started trigger DOES take
--     a row lock on a source table: its first_started_at UPDATE
--     locks the newly active campaign's row. That is the ONLY
--     source-row lock in the tracker, it is a single row, and it
--     is safe: it always follows the lock on that campaign's OWN
--     party row (Phase B party-first order in
--     create_party_campaign / set_party_active_campaign; one party
--     per campaign), and two transactions switching the same party
--     serialize on the party row before either trigger runs. No
--     other trigger locks a source row: the completion trigger
--     only INSERTs into campaign_completion_snapshots, and the
--     rest only read.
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

  ('a_story_worth_playing', 'A Story Worth Playing', 'a-story-worth-playing',
   'Have other people start your published story.',
   'state_check', 'story_started',
   null, null, null, null, null, null, 'payload', null, null,
   'story_worth_playing', true),

  ('new_tables_new_friends', 'New Tables, New Friends', 'new-tables-new-friends',
   'Play at five different tables.',
   'count_distinct', 'table_joined',
   null, array[5], null, null, 'party_id', null, 'payload',
   null, null, null, true),

  ('table_regular', 'Table Regular', 'table-regular',
   'Complete 3 stories at the same table.',
   'state_check', 'campaign_completed',
   null, null, null, null, null, null, 'payload', null, null,
   'table_regular', true),

  ('character_for_every_occasion', 'Character for Every Occasion', 'character-for-every-occasion',
   'Create characters from 3 different classes.',
   'count_distinct', 'character_created',
   null, array[3], null, null, 'class', null, 'payload',
   null, null, null, true),

  -- Wave 2: inactive until chunk 2 (rolls.natural, combatants.is_boss,
  -- record_combat_outcome) lands. Evaluator ignores inactive rows.
  ('natural_20', 'Natural 20', 'natural-20',
   'Roll a natural 20.',
   'first_event', 'roll',
   null, null, null, null, null, null, 'payload',
   '{"natural": 20}'::jsonb, null, null, false),

  ('natural_1', 'It Could Have Gone Better', 'natural-1',
   'Roll a natural 1.',
   'first_event', 'roll',
   null, null, null, null, null, null, 'payload',
   '{"natural": 1}'::jsonb, null, null, false),

  ('boss_slayer', 'Boss Slayer', 'boss-slayer',
   'Defeat a boss.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'boss_defeated', null, false),

  ('flawless_victory', 'Flawless Victory', 'flawless-victory',
   'Win a combat without anyone dropping to 0 HP.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'flawless', null, false),

  ('lifesaver', 'Lifesaver', 'lifesaver',
   'Heal or revive a downed party member.',
   'event_flag', 'heal',
   null, null, null, null, null, null, 'payload',
   null, 'target_was_down', null, false),

  ('back_from_the_brink', 'Back from the Brink', 'back-from-the-brink',
   'Survive death saving throws: 3 successes after at least 1 failure.',
   'event_flag', 'death_save',
   null, null, null, null, null, null, 'payload',
   null, 'stabilized', null, false),

  ('last_one_standing', 'Last One Standing', 'last-one-standing',
   'Be the only party member still conscious at the end of a fight.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'last_one_standing', null, false)
on conflict (key) do update set
  name = excluded.name,
  image = excluded.image,
  how = excluded.how,
  rule_type = excluded.rule_type,
  event_type = excluded.event_type,
  threshold = excluded.threshold,
  tier_steps = excluded.tier_steps,
  tier_step = excluded.tier_step,
  tier_cap = excluded.tier_cap,
  distinct_field = excluded.distinct_field,
  value_field = excluded.value_field,
  value_source = excluded.value_source,
  payload_filter = excluded.payload_filter,
  flag_field = excluded.flag_field,
  state_rule = excluded.state_rule,
  active = excluded.active;

-- ============================================================================
-- 3. Evaluator
-- ============================================================================

-- Safe integer read from a payload: returns NULL (never raises) when
-- the field is missing or is not a plain integer. Migration-time
-- validation cannot protect against a malformed payload arriving
-- later, so every payload cast in the evaluator goes through here
-- (second hold review, 2026-12-06). A bad value reads as NULL and
-- the rule is skipped; it never aborts the gameplay transaction.
create or replace function public.achievement_safe_int(
  p_payload jsonb, p_field text)
returns integer
language sql
immutable
set search_path = ''
as $function$
  select case
    when p_payload is null or p_field is null then null
    when (p_payload ->> p_field) ~ '^-?[0-9]+$'
      then (p_payload ->> p_field)::integer
    else null
  end;
$function$;

-- Award one (key, tier) if not already earned; append to v_new when it
-- is a genuinely new award (ON CONFLICT DO NOTHING ... RETURNING only
-- returns a row on insert).
create or replace function public.evaluate_achievements(p_event_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_def record;
  v_new jsonb := '[]'::jsonb;
  v_count integer;
  v_value integer;
  v_max_tier integer;
  v_tier integer;
  v_rk text;
  v_rt integer;
  v_ok boolean;
begin
  select id, user_id, event_type, campaign_id, party_id, character_id,
         payload, created_at
    into v_ev
    from public.achievement_events where id = p_event_id;
  if not found then
    raise exception 'evaluate_achievements: event % not found.', p_event_id;
  end if;

  for v_def in
    select *
      from public.achievement_definitions
     where active is true
       and event_type = v_ev.event_type
     order by key
  loop
  begin
    v_ok := false;
    v_count := null;
    v_value := null;

    if v_def.rule_type = 'first_event' then
      -- Current event included: count >= 1 means "has happened".
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_count >= 1 then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'count_events' then
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'count_distinct' then
      select count(distinct (e.payload ->> v_def.distinct_field))::integer
        into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter)
         and nullif(e.payload ->> v_def.distinct_field, '') is not null;
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'threshold' then
      -- Event-only (third hold review, 2026-12-06): the value comes
      -- from THIS event's payload, never from a fresh read of a
      -- source table. For treasure_hunter that is gold_to — the
      -- balance recorded when the gold changed (Q1 LOCKED: current
      -- gold on hand; spending afterwards never revokes). The old
      -- live max(characters.gold) read is gone: it let recheck
      -- award from a current balance with no gold event behind it.
      -- A balance that reached 500 GP without an event earns
      -- nothing, on insert or on recheck.
      if v_def.value_field is not null then
        v_value := public.achievement_safe_int(v_ev.payload, v_def.value_field);
      else
        -- No usable value in this event's payload: skip it. A bad
        -- payload must not fail the gameplay transaction that emitted
        -- the event (safe-int read above returns NULL for a malformed
        -- value; the per-definition exception guard is the backstop).
        -- Malformed definitions are caught at migration time by
        -- validate_achievement_definitions() and at edit time by the
        -- definitions row trigger, not here.
        v_value := null;
      end if;
      if v_value is not null then
        if v_def.tier_steps is not null then
          foreach v_tier in array v_def.tier_steps loop
            if v_value >= v_tier then
              insert into public.user_achievements (user_id, key, tier)
              values (v_ev.user_id, v_def.key, v_tier)
              on conflict do nothing
              returning key, tier into v_rk, v_rt;
              if found then
                v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
              end if;
            end if;
          end loop;
        elsif v_def.tier_step is not null then
          -- Every multiple of tier_step up to tier_cap (treasure: 500s).
          v_max_tier := least(
            (v_value / v_def.tier_step) * v_def.tier_step,
            coalesce(v_def.tier_cap, 2147483647));
          for v_tier in
            select generate_series(v_def.tier_step, v_max_tier, v_def.tier_step)
          loop
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end loop;
        end if;
      end if;

    elsif v_def.rule_type = 'event_flag' then
      -- Text comparison, not a ::boolean cast: a malformed payload
      -- value ('yes', '1') reads as false instead of raising.
      if (v_ev.payload ->> v_def.flag_field) = 'true' then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'state_check' then
      v_ok := false;
      if v_def.state_rule = 'both_sides' then
        -- One completed campaign as player, a different one as DM/owner.
        -- Roles come from the campaign_completed events' payloads,
        -- snapshotted from campaign_members.role at completion time.
        v_ok := exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' in ('dm', 'owner'))
          and exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' = 'player'
             and e.payload ->> 'campaign_id' not in (
               select x.payload ->> 'campaign_id'
                 from public.achievement_events x
                where x.user_id = v_ev.user_id
                  and x.event_type = 'campaign_completed'
                  and x.payload ->> 'role' in ('dm', 'owner')));
      elsif v_def.state_rule = 'table_regular' then
        -- 3 completed campaigns at this table (Q3 LOCKED), with the
        -- promised two-member gate: only completions whose snapshot
        -- member_count was >= 2 count. member_count is snapshotted
        -- into the campaign_completed payload at trigger time.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'campaign_completed'
           and e.payload ->> 'party_id' = v_ev.payload ->> 'party_id'
           and coalesce(public.achievement_safe_int(e.payload, 'member_count'), 0) >= 2;
        v_ok := v_count >= 3;
      elsif v_def.state_rule = 'story_continues' then
        -- Q4 LOCKED, snapshot-based: everything comes from this
        -- story_started event's own payload (predecessor roster and
        -- new roster snapshotted at trigger time). No live reads of
        -- campaigns / campaign_members here.
        -- "Players" means people at the table, DM included: a duo of
        -- player + DM must be able to earn it.
        v_ok := (v_ev.payload ->> 'predecessor_campaign_id') is not null
          and coalesce(public.achievement_safe_int(v_ev.payload, 'overlap'), 0) >= 2
          and (v_ev.payload -> 'predecessor_members') ? v_ev.user_id::text
          and (v_ev.payload -> 'new_members') ? v_ev.user_id::text;
      elsif v_def.state_rule = 'story_worth_playing' then
        -- Another player started one of my published stories.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'story_started'
           and e.payload ->> 'author_id' = v_ev.user_id::text
           and e.payload ->> 'starter_id' is distinct from v_ev.user_id::text;
        v_ok := v_count >= 1;
      else
        raise exception 'unknown state_rule % for %.',
          v_def.state_rule, v_def.key;
      end if;
      if v_ok then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    else
      raise exception 'unknown rule_type % for %.',
        v_def.rule_type, v_def.key;
    end if;
  exception when others then
    -- Runtime guard (second hold review, 2026-12-06): one bad
    -- definition or malformed payload must not abort the gameplay
    -- transaction that emitted the event. The failing definition is
    -- skipped with a warning (visible in Postgres logs); the other
    -- definitions for this event still evaluate. The subtransaction
    -- rolls back any partial award the failed definition made.
    -- Migration-time validation + the definitions row trigger catch
    -- bad definitions at write time; this is the last line of
    -- defence, not the first.
    raise warning 'evaluate_achievements: skipping definition % for event %: %',
      v_def.key, p_event_id, sqlerrm;
  end;
  end loop;

  return v_new;
end;
$function$;

-- Single entry point for emitters (triggers + backfill). Inserts the
-- event (idempotent on the key), evaluates it in the same transaction,
-- and returns {"inserted": <boolean>, "awards": [{key, tier}, ...]}.
-- "inserted" says whether THIS call recorded the event (false on a
-- duplicate key, or when p_user_id is null); "awards" is what the
-- evaluator newly awarded for it, so a future toast can use it. The
-- backfill counts its inserted events from this return value, not
-- from before/after key probes (third hold review, 2026-12-06).
-- p_origin is 'live' for trigger emissions and 'backfill' for the
-- backfill run. An explicit NULL p_created_at falls back to now()
-- (it must not override the default with NULL).
create or replace function public.record_achievement_event(
  p_user_id uuid,
  p_event_type text,
  p_campaign_id uuid,
  p_party_id uuid,
  p_character_id uuid,
  p_payload jsonb,
  p_idempotency_key text,
  p_created_at timestamptz default now(),
  p_origin text default 'live')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_event_id uuid;
  v_new jsonb := '[]'::jsonb;
begin
  if p_user_id is null then
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  if p_event_type is null or btrim(p_event_type) = '' then
    raise exception 'record_achievement_event requires an event_type.';
  end if;
  -- Per-user serialization: concurrent events for one user cannot both
  -- miss a tier count (e.g. two quests finishing at once). Transaction
  -- scoped (released at commit/rollback); per-user only, no
  -- source-table locks.
  perform pg_advisory_xact_lock(hashtext('achievement:' || p_user_id::text));
  insert into public.achievement_events
    (user_id, event_type, campaign_id, party_id, character_id, payload,
     idempotency_key, created_at, origin)
  values
    (p_user_id, p_event_type, p_campaign_id, p_party_id, p_character_id,
     coalesce(p_payload, '{}'::jsonb), p_idempotency_key,
     coalesce(p_created_at, now()), coalesce(p_origin, 'live'))
  -- Partial unique index: the arbiter must name its predicate, or
  -- Postgres rejects the ON CONFLICT clause outright.
  on conflict (idempotency_key) where idempotency_key is not null do nothing
  returning id into v_event_id;
  if not found then
    -- Duplicate key: this moment was already recorded. No re-evaluation;
    -- the first recording already awarded anything due.
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  v_new := public.evaluate_achievements(v_event_id);
  return jsonb_build_object('inserted', true, 'awards', v_new);
end;
$function$;

-- Safety net — the ONLY one (second hold review, 2026-12-06):
-- re-evaluate the caller's own recent events (e.g. after a missed
-- insert-time evaluation). Event replay ONLY: it never derives an
-- award from a source table, so it cannot invent history a missing
-- event never recorded. A missing event stays missing unless
-- authoritative evidence reconstructs it (that is the backfill's
-- job, with its provable-only rules — not a runtime reconcile).
-- Idempotent: awards use ON CONFLICT DO NOTHING, so re-running
-- never double-awards. p_days is clamped to 1..30 (default 7) so a
-- caller cannot ask for an unbounded scan.
create or replace function public.recheck_achievements(
  p_days integer default 7)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_new jsonb := '[]'::jsonb;
  v_one jsonb;
  v_days integer := greatest(least(coalesce(p_days, 7), 30), 1);
begin
  if auth.uid() is null then
    raise exception 'recheck_achievements requires a signed-in user.';
  end if;
  for v_ev in
    select id from public.achievement_events
     where user_id = auth.uid()
       and created_at >= now() - make_interval(days => v_days)
     order by created_at asc
  loop
    v_one := public.evaluate_achievements(v_ev.id);
    v_new := v_new || v_one;
  end loop;
  return v_new;
end;
$function$;

-- Migration-time validation for the rule registry. Raises on any
-- definition row (active or not) that the evaluator cannot run
-- honestly. This runs at migration time (see the post-check DO
-- block), NOT per event — so a malformed definition can never abort
-- a gameplay write; the migration fails instead, before any event
-- is recorded. evaluate_achievements itself only raises for an
-- unknown rule_type / state_rule.
--
-- Two entry points (third hold review, 2026-12-06):
--   * validate_achievement_definition_row(p_def) validates ONE row.
--     The BEFORE trigger on achievement_definitions calls it with
--     NEW — the row being written. (The old trigger called the
--     whole-registry validator, which only ever saw STORED rows:
--     on INSERT the new row was not in the table yet, and on UPDATE
--     the stored row was the OLD one — so a malformed NEW row
--     sailed straight through. Validating NEW is the whole point.)
--   * validate_achievement_definitions() loops the stored registry
--     through the same row check, for migration-time validation.
create or replace function public.validate_achievement_definition_row(
  p_def public.achievement_definitions)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_step integer;
  v_prev integer;
begin
    -- Every rule type fires on an event_type: a definition with no
    -- event_type can never be loaded by the evaluator, so it is
    -- rejected here instead of sitting in the registry looking live.
    if p_def.event_type is null or btrim(p_def.event_type) = '' then
      raise exception 'achievement definition % (%): event_type is required.',
        p_def.key, p_def.rule_type;
    end if;

    if p_def.rule_type = 'count_distinct'
       and (p_def.distinct_field is null
            or btrim(p_def.distinct_field) = '') then
      raise exception 'achievement definition % (count_distinct): distinct_field is required.',
        p_def.key;
    end if;

    if p_def.rule_type = 'event_flag'
       and (p_def.flag_field is null or btrim(p_def.flag_field) = '') then
      raise exception 'achievement definition % (event_flag): flag_field is required.',
        p_def.key;
    end if;

    if p_def.tier_steps is not null then
      -- tier_steps values must be integers >= 1 (integer[] by type).
      foreach v_step in array p_def.tier_steps loop
        if v_step < 1 then
          raise exception 'achievement definition %: tier_steps must be >= 1 (got %).',
            p_def.key, v_step;
        end if;
      end loop;
    end if;

    if p_def.rule_type in ('count_events', 'count_distinct') then
      if p_def.tier_steps is null or cardinality(p_def.tier_steps) = 0 then
        raise exception 'achievement definition % (%): tier_steps must be non-empty.',
          p_def.key, p_def.rule_type;
      end if;
      v_prev := null;
      foreach v_step in array p_def.tier_steps loop
        if v_step <= 0 then
          raise exception 'achievement definition %: tier_steps must be > 0 (got %).',
            p_def.key, v_step;
        end if;
        if v_prev is not null and v_step <= v_prev then
          raise exception 'achievement definition %: tier_steps must be strictly ascending.',
            p_def.key;
        end if;
        v_prev := v_step;
      end loop;
    end if;

    if p_def.rule_type = 'threshold' then
      -- A bare threshold can never award: the evaluator only awards
      -- from tier_steps (a list) or tier_step (a step + cap). A
      -- threshold-only row would sit in the registry looking live
      -- while no event could ever earn it, so it is rejected here
      -- (second hold review, 2026-12-06). `threshold` is
      -- documentation of the first tier, not an award path.
      if p_def.tier_steps is null and p_def.tier_step is null then
        raise exception 'achievement definition % (threshold): needs tier_steps or tier_step; a bare threshold cannot award.',
          p_def.key;
      end if;
      if p_def.tier_step is not null and p_def.tier_step <= 0 then
        raise exception 'achievement definition %: tier_step must be > 0 (got %).',
          p_def.key, p_def.tier_step;
      end if;
      if p_def.tier_cap is not null
         and p_def.tier_step is not null
         and p_def.tier_cap < p_def.tier_step then
        raise exception 'achievement definition %: tier_cap (%) must be >= tier_step (%).',
          p_def.key, p_def.tier_cap, p_def.tier_step;
      end if;
      -- A threshold awards from a payload field (third hold review,
      -- 2026-12-06): value_source 'max_gold_on_hand' is retired —
      -- the evaluator never reads live balances, so no definition
      -- may use it.
      if p_def.value_field is null then
        raise exception 'achievement definition % (threshold): needs value_field (a payload field).',
          p_def.key;
      end if;
      if p_def.value_source = 'max_gold_on_hand' then
        raise exception 'achievement definition % (threshold): value_source ''max_gold_on_hand'' is retired (2026-12-06); the evaluator never reads live balances.',
          p_def.key;
      end if;
    end if;

    if p_def.rule_type = 'state_check'
       and (p_def.state_rule is null or btrim(p_def.state_rule) = '') then
      raise exception 'achievement definition % (state_check): state_rule is required.',
        p_def.key;
    end if;

    if p_def.payload_filter is not null
       and jsonb_typeof(p_def.payload_filter) <> 'object' then
      raise exception 'achievement definition %: payload_filter must be a JSON object.',
        p_def.key;
    end if;
end;
$function$;

create or replace function public.validate_achievement_definitions()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_def public.achievement_definitions;
begin
  for v_def in select * from public.achievement_definitions loop
    perform public.validate_achievement_definition_row(v_def);
  end loop;
end;
$function$;

-- ============================================================================
-- 4. RLS + grants (Phase B style: explicit revokes, exact grants)
-- ============================================================================

alter table public.achievement_events enable row level security;
alter table public.achievement_definitions enable row level security;

drop policy if exists "Own events read" on public.achievement_events;
create policy "Own events read" on public.achievement_events
  for select using (user_id = auth.uid());

drop policy if exists "Definitions read" on public.achievement_definitions;
create policy "Definitions read" on public.achievement_definitions
  for select using (auth.uid() is not null);

-- No INSERT / UPDATE / DELETE policies on either table: only
-- security-definer functions write them.
revoke all on public.achievement_events from public, anon, authenticated;
revoke all on public.achievement_definitions from public, anon, authenticated;
grant select on public.achievement_events to authenticated;
grant select on public.achievement_definitions to authenticated;

revoke all on function public.record_achievement_event(
  uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text)
  from public, anon, authenticated;
revoke all on function public.evaluate_achievements(uuid)
  from public, anon, authenticated;
revoke all on function public.recheck_achievements(integer)
  from public, anon;
grant execute on function public.recheck_achievements(integer)
  to authenticated;

-- reconcile_achievements() is DELETED by the second hold review
-- (2026-12-06): no grant, and any copy left by an earlier draft run
-- is dropped so a stale overload cannot survive beside this chunk.
drop function if exists public.reconcile_achievements();

-- Effective EXECUTE on EVERY overload (second hold review,
-- 2026-12-06): the 9-arg signature above is the only one this chunk
-- creates, but record_achievement_event's defaults also make it
-- callable with fewer arguments, and an earlier draft may have left
-- a shorter overload behind. Revoking one signature is not enough:
-- loop pg_proc and revoke execute on every overload of the two
-- server-only entry points.
do $do$
declare
  v_fn record;
begin
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    -- REVOKE takes a function name, not an oid variable, so the
    -- revoke is built dynamically from the regprocedure identity
    -- (which carries the argument list, so each overload is exact).
    execute format('revoke all on function %s from public, anon, authenticated',
                   v_fn.oid::regprocedure);
  end loop;
end
$do$;

-- Runtime guard for later edits (second hold review, 2026-12-06;
-- tightened by the third, 2026-12-06): migration-time validation
-- does not protect a definition edited or inserted AFTER the
-- migration runs. A BEFORE trigger validates the NEW row on every
-- insert/update, so a malformed definition can never be saved. (The
-- old trigger re-validated the whole stored registry instead — which
-- never saw NEW at all — so a malformed insert or update sailed
-- through.) The evaluator's per-definition exception guard is the
-- backstop if one ever slips through.
create or replace function public.trg_validate_achievement_definition()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- Validate NEW, not the stored rows: on INSERT the new row is not
  -- in the table yet, and on UPDATE the stored row is the OLD one.
  perform public.validate_achievement_definition_row(new);
  return new;
end;
$function$;

drop trigger if exists validate_achievement_definition
  on public.achievement_definitions;
create trigger validate_achievement_definition
  before insert or update on public.achievement_definitions
  for each row execute function public.trg_validate_achievement_definition();

-- ============================================================================
-- 5. Emitters — triggers on the tables where the thing already happens
-- ============================================================================

-- --- Characters -----------------------------------------------------------
-- One INSERT trigger covers both creation paths: vault creation (direct
-- browser INSERT, the only browser INSERT Phase B allows) and seated
-- creation (create_character_at_table RPC). Companions (no owner, or
-- player slot npc_*) never earn player achievements.
create or replace function public.trg_achievement_character_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.record_achievement_event(
    new.user_id, 'character_created',
    new.campaign_id, new.party_id, new.id,
    jsonb_build_object(
      'class', new.class, 'gold', coalesce(new.gold, 0),
      'level', coalesce(new.level, 1)),
    'character:' || new.id::text);
  if coalesce(new.gold, 0) >= 500 then
    -- Created already holding 500+ GP: the gold balance counts from now.
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', new.gold, 'gold_from', 0, 'gold_to', new.gold),
      'character-gold:' || new.id::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_character_created
  on public.characters;
create trigger achievements_character_created
  after insert on public.characters
  for each row execute function public.trg_achievement_character_created();

-- Level / gold changes arrive through apply_character_change (seated)
-- and through direct sheet UPDATEs (vault). One UPDATE trigger sees
-- both. Gold only fires on an increase; the evaluator reads the live
-- balance anyway (Q1: current gold on hand).
-- Keys must NOT depend on revision: a direct sheet UPDATE may not
-- bump it, so the level/gold keys carry the from/to values instead.
-- Eligibility flips are covered too: when a character stops being
-- dismissed, or stops being an npc_* companion, a zero-amount gold
-- event is emitted so a character already holding 500+ GP gets
-- evaluated the moment it becomes eligible.
create or replace function public.trg_achievement_character_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  if new.level is distinct from old.level then
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', old.level, 'level_to', new.level),
      'level:' || new.id::text
        || ':' || coalesce(old.level, 0)::text
        || ':' || coalesce(new.level, 0)::text);
  end if;
  if coalesce(new.gold, 0) > coalesce(old.gold, 0) then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', coalesce(new.gold, 0) - coalesce(old.gold, 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0)),
      'gold:' || new.id::text
        || ':' || coalesce(old.gold, 0)::text
        || ':' || coalesce(new.gold, 0)::text);
  end if;
  if (coalesce(old.dismissed, false) is true
        and coalesce(new.dismissed, false) is false)
     or (left(coalesce(old.player, ''), 4) = 'npc_'
        and left(coalesce(new.player, ''), 4) <> 'npc_') then
    -- Became eligible while possibly already holding 500+ GP.
    -- Starting gold counts: it is gold on hand.
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', 0,
        'gold_from', coalesce(new.gold, 0),
        'gold_to', coalesce(new.gold, 0),
        'snapshot', true),
      'gold-eligibility:' || new.id::text
        || ':' || coalesce(new.revision, 0)::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_character_stats
  on public.characters;
create trigger achievements_character_stats
  after update of level, gold, dismissed, player on public.characters
  for each row execute function public.trg_achievement_character_stats();

-- --- Spells ----------------------------------------------------------------
-- spend_spell_slot / log_cantrip_cast / log_ritual_cast all log a
-- character_changes row (kinds slot / cantrip / ritual). One trigger
-- on that log sees all three, so no RPC body is rewritten.
create or replace function public.trg_achievement_spell_cast()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user uuid;
  v_player text;
begin
  if new.kind not in ('slot', 'cantrip', 'ritual') then
    return new;
  end if;
  select user_id, player into v_user, v_player
    from public.characters where id = new.character_id;
  if v_user is null then
    return new;
  end if;
  if left(coalesce(v_player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.record_achievement_event(
    v_user, 'spell_cast',
    new.campaign_id, null, new.character_id,
    jsonb_build_object(
      'spell', new.meta ->> 'spell',
      'kind', case new.kind when 'slot' then 'slot'
               when 'cantrip' then 'cantrip' else 'ritual' end,
      'level', new.amount),
    'change:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_spell_cast
  on public.character_changes;
create trigger achievements_spell_cast
  after insert on public.character_changes
  for each row execute function public.trg_achievement_spell_cast();

-- --- Quests ----------------------------------------------------------------
-- set_quest_status is the only writer (direct writes are guarded), and
-- maybe_auto_complete_campaign fires on the same status change. The
-- trigger awards every current campaign member (see A3/A4: live awards
-- are exact; only backfill history is approximate).
-- LOCK ORDER (second hold review, 2026-12-06): recipients are looped
-- in ASCENDING user_id order, so concurrent quest completions take
-- the same users' advisory locks in the same order. The nested
-- campaign completion below (maybe_auto_complete_campaign sets
-- completed_at in this same transaction) re-locks the same members
-- in the same order — advisory xact locks are re-entrant within a
-- transaction, so the nested completion cannot deadlock against the
-- quest that caused it. Tests assert the events/tiers immediately
-- after commit, BEFORE any recheck runs.
-- Reopen decision: a quest re-completed after reopening credits the
-- members present at re-completion — but the same user + quest can
-- never count twice, because the idempotency key is
-- 'quest-done:<quest>:<user>' and the second recording is a no-op.
create or replace function public.trg_achievement_quest_done()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
begin
  if new.status is distinct from 'Done' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'Done' then
    return new;
  end if;
  for v_member in
    select user_id from public.campaign_members
     where campaign_id = new.campaign_id
     order by user_id
  loop
    perform public.record_achievement_event(
      v_member.user_id, 'quest_done',
      new.campaign_id, null, null,
      jsonb_build_object('quest_id', new.id, 'title', new.title),
      'quest-done:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_quest_done on public.quests;
create trigger achievements_quest_done
  after insert or update of status on public.quests
  for each row execute function public.trg_achievement_quest_done();

-- --- Campaign completion ---------------------------------------------------
-- Fires on completed_at being set, whether by auto-complete
-- (maybe_auto_complete_campaign) or manual set_campaign_complete.
-- One event per member; role comes from that member's
-- campaign_members.role at completion time ('owner'/'dm' -> 'dm',
-- 'player' -> 'player') — never from campaigns.owner_id or the
-- current party_members role, both of which can misstate who ran it.
-- member_count is snapshotted here for the table_regular two-member gate.
-- COMPLETION SNAPSHOT (second hold review, 2026-12-06): the same
-- trigger writes one row into campaign_completion_snapshots with the
-- roster + roles + member count as they stand AT COMPLETION. The
-- story_started trigger reads that row for the predecessor; it never
-- re-reads campaign_members at start time, so members leaving or
-- joining between a completion and the next start cannot rewrite
-- history. The snapshot row is never updated (a campaign completes
-- once: the guard below returns early if completed_at was set).
-- LOCK ORDER: recipients looped in ascending user_id order (same
-- rule as every multi-recipient emitter; see the header note).
create or replace function public.trg_achievement_campaign_completed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_role text;
  v_member_count integer;
  v_member_ids jsonb;
  v_roles jsonb;
begin
  if old.completed_at is not null or new.completed_at is null then
    return new;
  end if;
  select count(*)::integer into v_member_count
    from public.campaign_members where campaign_id = new.id;
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb),
         coalesce(jsonb_object_agg(user_id::text,
                    case when role in ('owner', 'dm') then 'dm' else 'player' end),
                  '{}'::jsonb)
    into v_member_ids, v_roles
    from public.campaign_members where campaign_id = new.id;
  insert into public.campaign_completion_snapshots
    (campaign_id, party_id, completed_at, member_ids, roles, member_count)
  values
    (new.id, new.party_id, new.completed_at,
     coalesce(v_member_ids, '[]'::jsonb),
     coalesce(v_roles, '{}'::jsonb), v_member_count)
  on conflict (campaign_id) do nothing;
  for v_member in
    select user_id, role from public.campaign_members
     where campaign_id = new.id
     order by user_id
  loop
    if v_member.role in ('owner', 'dm') then
      v_role := 'dm';
    else
      v_role := 'player';
    end if;
    perform public.record_achievement_event(
      v_member.user_id, 'campaign_completed',
      new.id, new.party_id, null,
      jsonb_build_object(
        'campaign_id', new.id, 'party_id', new.party_id, 'role', v_role,
        'member_count', v_member_count),
      'campaign-completed:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_campaign_completed
  on public.campaigns;
create trigger achievements_campaign_completed
  after update of completed_at on public.campaigns
  for each row execute function public.trg_achievement_campaign_completed();

-- --- Stories: publish + copy ----------------------------------------------
create or replace function public.trg_achievement_story_published()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.shared is not true or coalesce(old.shared, false) is true then
    return new;
  end if;
  perform public.record_achievement_event(
    new.owner_id, 'story_published',
    new.campaign_id, null, null,
    jsonb_build_object('story_id', new.id),
    'story-published:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_story_published on public.stories;
create trigger achievements_story_published
  after update of shared on public.stories
  for each row execute function public.trg_achievement_story_published();

-- copy_shared_story inserts a stories row with source_story_id set.
-- The earner is the SOURCE author (not the starter); the starter is
-- recorded so story_worth_playing can exclude self-starts.
create or replace function public.trg_achievement_story_copied()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
begin
  if new.source_story_id is null then
    return new;
  end if;
  select owner_id into v_author
    from public.stories where id = new.source_story_id;
  if v_author is null or v_author = new.owner_id then
    return new;
  end if;
  perform public.record_achievement_event(
    v_author, 'story_started',
    new.campaign_id, null, null,
    jsonb_build_object(
      'author_id', v_author::text,
      'starter_id', new.owner_id::text,
      'source_story_id', new.source_story_id,
      'campaign_id', new.campaign_id),
    'story-copy:' || new.source_story_id::text
      || ':' || new.campaign_id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_story_copied on public.stories;
create trigger achievements_story_copied
  after insert on public.stories
  for each row execute function public.trg_achievement_story_copied();

-- --- Story started at a table ----------------------------------------------
-- Both start paths end by pointing the party at the new active story:
-- create_party_campaign (new campaign) and set_party_active_campaign
-- (switch to a saved one). They do NOT agree on ordering:
-- create_party_campaign inserts campaign_members BEFORE updating
-- parties.active_campaign_id, but set_party_active_campaign updates
-- parties.active_campaign_id BEFORE inserting campaign_members. So a
-- trigger on parties.active_campaign_id CANNOT see the new
-- campaign_members on the switch path — the roster snapshot here
-- comes from party_members (the current roster), which is correct
-- on both start paths.
--
-- GENUINE START ONLY (second hold review, 2026-12-06). A switch back
-- to a campaign that already started at this table is a RESUME, not
-- a start: campaigns.first_started_at is set on first start, and a
-- resume emits NO story_started event at all — even when a completed
-- predecessor with >= 2 overlapping players exists. A resume is not
-- "the next story", it is the old story again.
--
-- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06).
-- A campaign created before the tracker launched (created_at <
-- achievement_tracker_launch.launched_at) with first_started_at
-- still NULL may already have started before launch: §7 found no
-- evidence for it (its characters have since moved to another
-- active campaign, it is not currently active, it never completed).
-- The write path cannot prove this activation is a genuine first
-- start, so it is recorded (for story_worth_playing) but with NO
-- predecessor — the_story_continues cannot fire from it. Only a
-- post-launch campaign, whose first activation this trigger
-- witnesses, gets a predecessor. If the launch marker is missing,
-- the activation is treated as ambiguous (fail closed).
--
-- ELIGIBLE PREDECESSOR (second hold review, 2026-12-06). The
-- predecessor is the campaign that was active IMMEDIATELY before
-- this switch (old.active_campaign_id) — not "the latest completed
-- campaign at the party". An unfinished story saved in between must
-- not let an older completion stand in for it. The predecessor must
-- be completed (completed_at not null) at trigger time; in the 'end'
-- flow the old campaign's completed_at is set to now() in this same
-- transaction (now() is the transaction start), so the check sees it.
-- The predecessor's roster + roles come from its
-- campaign_completion_snapshots row, written at completion time —
-- never from live campaign_members, so members leaving or joining
-- between the completion and this start cannot rewrite history. If
-- no snapshot row exists (the predecessor completed before the
-- tracker launched), the start is still recorded (so
-- story_worth_playing can count it) but the predecessor fields stay
-- empty and the_story_continues cannot fire: fail closed.
-- The payload is a SNAPSHOT taken at trigger time. The evaluator
-- reads only this payload — it never re-reads campaigns /
-- campaign_members, so later membership changes cannot rewrite
-- history. campaigns.starter_id is a catalog id, kept as-is;
-- it is NOT a user id.
-- LOCK ORDER: recipients looped in ascending user_id order (same
-- rule as every multi-recipient emitter; see the header note).
create or replace function public.trg_achievement_story_started()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_starter text;
  v_source uuid;
  v_author uuid;
  v_pred uuid;
  v_pred_completed timestamptz;
  v_pred_members jsonb;
  v_pred_roles jsonb;
  v_new_members jsonb;
  v_overlap integer;
  v_already_started boolean;
  v_launched_at timestamptz;
  v_created_at timestamptz;
  v_ambiguous boolean;
begin
  if new.active_campaign_id is null then
    return new;
  end if;
  if old.active_campaign_id is not distinct from new.active_campaign_id then
    return new;
  end if;
  -- Resume check FIRST: a campaign that already started at this
  -- table is being switched back to. No event, no award.
  select exists (
    select 1 from public.campaigns
     where id = new.active_campaign_id
       and first_started_at is not null)
    into v_already_started;
  if coalesce(v_already_started, false) then
    return new;
  end if;
  -- Genuine start: mark it, so a later switch back is a resume.
  update public.campaigns
     set first_started_at = now()
   where id = new.active_campaign_id
     and first_started_at is null;
  -- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06):
  -- a campaign created before the tracker launched, with
  -- first_started_at still NULL (§7 found no evidence for it), may
  -- already have started before launch. The write path cannot prove
  -- this activation is a genuine first start, so the predecessor
  -- lookup below is skipped for it: the start is still recorded
  -- (for story_worth_playing) but with NO predecessor, and
  -- the_story_continues cannot fire. Only a post-launch campaign,
  -- whose first activation this trigger witnesses, gets a
  -- predecessor. A missing launch marker fails closed (ambiguous).
  select launched_at into v_launched_at
    from public.achievement_tracker_launch where id = 1;
  select created_at into v_created_at
    from public.campaigns where id = new.active_campaign_id;
  v_ambiguous := v_launched_at is null
    or v_created_at is null
    or v_created_at < v_launched_at;
  select starter_id into v_starter
    from public.campaigns where id = new.active_campaign_id;
  select source_story_id into v_source
    from public.stories
   where campaign_id = new.active_campaign_id
     and source_story_id is not null
   limit 1;
  -- author_id is the SOURCE story's author, not the snapshot row's
  -- owner (the snapshot owner is the person who started it). Null
  -- when this is not a copy, so a table start can never feed
  -- story_worth_playing for its own starter.
  if v_source is not null then
    select owner_id into v_author
      from public.stories where id = v_source;
  else
    v_author := null;
  end if;
  -- The predecessor is the campaign active immediately before this
  -- switch. Anything else is not "the story we just finished".
  -- Skipped entirely for an ambiguous pre-launch activation (above):
  -- v_pred stays null and the_story_continues cannot fire.
  v_pred := null;
  v_pred_members := '[]'::jsonb;
  v_pred_roles := '{}'::jsonb;
  v_overlap := 0;
  if not v_ambiguous then
  v_pred := old.active_campaign_id;
  if v_pred is not null and v_pred <> new.active_campaign_id then
    select completed_at into v_pred_completed
      from public.campaigns where id = v_pred;
    if v_pred_completed is not null then
      select member_ids, roles into v_pred_members, v_pred_roles
        from public.campaign_completion_snapshots
       where campaign_id = v_pred;
      if not found then
        -- Completed before the tracker existed: no snapshot, so no
        -- provable roster. The start below is still recorded (for
        -- story_worth_playing), but the predecessor fields stay
        -- empty and the_story_continues cannot fire.
        v_pred := null;
        v_pred_members := '[]'::jsonb;
        v_pred_roles := '{}'::jsonb;
      end if;
    else
      -- The previous story was saved, not finished: no eligible
      -- predecessor. The start is still recorded (for
      -- story_worth_playing); story_continues cannot fire.
      v_pred := null;
    end if;
  else
    v_pred := null;
  end if;
  end if;
  -- New roster at start time, from party_members (correct on both
  -- start paths — see the header comment above).
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb)
    into v_new_members
    from public.party_members
   where party_id = new.id;
  if v_pred is not null then
    -- Overlap counts PEOPLE at the table, DM included: a duo of
    -- player + DM must be able to earn it. Roster intersection is
    -- snapshot (predecessor) against live-at-start (new roster).
    select count(*)::integer into v_overlap
      from jsonb_array_elements_text(v_pred_members) as pm(uid)
     where pm.uid in (
       select user_id::text from public.party_members
        where party_id = new.id);
  end if;
  for v_member in
    select user_id from public.party_members
     where party_id = new.id
     order by user_id
  loop
    perform public.record_achievement_event(
      v_member.user_id, 'story_started',
      new.active_campaign_id, new.id, null,
      jsonb_build_object(
        'campaign_id', new.active_campaign_id,
        'party_id', new.id,
        'predecessor_campaign_id', v_pred,
        'predecessor_members', v_pred_members,
        'predecessor_roles', v_pred_roles,
        'new_members', v_new_members,
        'overlap', v_overlap,
        'starter_id', v_starter,
        'author_id', v_author::text,
        'source_story_id', v_source),
      'story-start:' || new.id::text
        || ':' || new.active_campaign_id::text
        || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_story_started on public.parties;
create trigger achievements_story_started
  after update of active_campaign_id on public.parties
  for each row execute function public.trg_achievement_story_started();

-- --- Table joins -------------------------------------------------------------
create or replace function public.trg_achievement_table_joined()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'table_joined',
    null, new.party_id, null,
    jsonb_build_object('party_id', new.party_id),
    'table-joined:' || new.party_id::text || ':' || new.user_id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_table_joined on public.party_members;
create trigger achievements_table_joined
  after insert on public.party_members
  for each row execute function public.trg_achievement_table_joined();

-- --- Invites -----------------------------------------------------------------
-- Earner is the INVITER (from_user_id); the joiner is in the payload.
-- Join-code joins have no inviter and correctly earn nobody this badge.
create or replace function public.trg_achievement_invite_accepted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
begin
  if new.status is distinct from 'accepted' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'accepted' then
    return new;
  end if;
  if new.from_user_id = new.to_user_id then
    return new;
  end if;
  select party_id into v_party
    from public.campaigns where id = new.campaign_id;
  -- Membership proof: respond_campaign_invite inserts campaign_members
  -- + party_members BEFORE setting status = 'accepted', so a
  -- party_members row for the joiner must exist by the time this
  -- trigger fires. No row, no award (fail closed).
  -- CREATED-BY-THIS-ACCEPTANCE (second hold review, 2026-12-06;
  -- tightened by the third, 2026-12-06): the membership must have
  -- been created BY this acceptance, not merely after the invite
  -- was sent. respond_campaign_invite inserts party_members with
  -- ON CONFLICT DO NOTHING (joined_at defaults to now()) and then,
  -- in the SAME transaction, sets status = 'accepted' with
  -- responded_at = now(). now() is the transaction start, so a
  -- membership this acceptance created has joined_at =
  -- responded_at exactly. A joiner who joined by code AFTER the
  -- invite was sent and then accepts has joined_at < responded_at
  -- (an earlier transaction) — the acceptance inserted no row and
  -- must earn nothing. The old joined_at >= invite.created_at
  -- check wrongly credited exactly that case. If responded_at is
  -- null the acceptance did not come through the RPC — fail closed.
  -- The backfill enforces the same rule.
  if v_party is null
     or new.responded_at is null
     or not exists (
       select 1 from public.party_members pm
        where pm.party_id = v_party
          and pm.user_id = new.to_user_id
          and pm.joined_at >= new.responded_at) then
    return new;
  end if;
  perform public.record_achievement_event(
    new.from_user_id, 'invite_accepted',
    new.campaign_id, v_party, null,
    jsonb_build_object(
      'joiner_id', new.to_user_id::text,
      'campaign_id', new.campaign_id,
      'party_id', v_party),
    'invite-accepted:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_invite_accepted
  on public.campaign_invites;
create trigger achievements_invite_accepted
  after insert or update of status on public.campaign_invites
  for each row execute function public.trg_achievement_invite_accepted();

-- --- Ratings / reviews -------------------------------------------------------
-- campaign_ratings: review only (five_star_story is about stories).
-- story_ratings: review for the rater + rating_received for the author,
-- emitted ONLY for a first QUALIFYING five-star (rating = 5). A rating
-- later lowered 5 -> 4 does NOT retract the award: awards are
-- permanent. Played / non-author enforcement lives at the write path
-- (the rate_story RPC + can_rate_story); the trigger inherits it and
-- does not re-check it here.
create or replace function public.trg_achievement_campaign_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    new.campaign_id, null, null,
    jsonb_build_object('campaign_id', new.campaign_id, 'rating', new.rating),
    'review-campaign:' || new.campaign_id::text || ':' || new.user_id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_campaign_rating
  on public.campaign_ratings;
create trigger achievements_campaign_rating
  after insert on public.campaign_ratings
  for each row execute function public.trg_achievement_campaign_rating();

create or replace function public.trg_achievement_story_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
  v_author_event boolean := false;
begin
  -- rating_received only for a five-star. The insert consumed no
  -- five-star key when the rating was not 5, so a later 4 -> 5
  -- upgrade is caught by the UPDATE trigger below with the same key.
  if new.rating = 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    v_author_event := v_author is not null and v_author <> new.user_id;
  end if;
  -- LOCK ORDER (third hold review, 2026-12-06): this trigger emits
  -- for TWO users in one transaction (rater + author), so the pair
  -- is emitted in ascending user_id order. A concurrent reciprocal
  -- rating — the author rating the rater's story at the same time —
  -- takes the same two advisory locks in the same order instead of
  -- deadlocking. The events themselves are unchanged; only their
  -- order is sorted.
  if v_author_event and v_author < new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    null, null, null,
    jsonb_build_object('story_id', new.story_id, 'rating', new.rating),
    'review-story:' || new.story_id::text || ':' || new.user_id::text);
  if v_author_event and v_author > new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_story_rating
  on public.story_ratings;
create trigger achievements_story_rating
  after insert on public.story_ratings
  for each row execute function public.trg_achievement_story_rating();

-- A 4 -> 5 upgrade earns five_star_story (same idempotency key as the
-- insert path, so it can only ever fire once per story + rater).
-- review_submitted stays insert-only: any rating counts for
-- first_review, and it was already recorded at insert time.
create or replace function public.trg_achievement_story_rating_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
begin
  if new.rating = 5 and old.rating is distinct from 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    if v_author is not null and v_author <> new.user_id then
      perform public.record_achievement_event(
        v_author, 'rating_received',
        null, null, null,
        jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                           'rater_id', new.user_id::text),
        'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_story_rating_update
  on public.story_ratings;
create trigger achievements_story_rating_update
  after update of rating on public.story_ratings
  for each row execute function public.trg_achievement_story_rating_update();

-- ============================================================================
-- 6. Post-checks (fail the migration if the registry is wrong)
-- ============================================================================

do $do$
declare
  v_total integer;
  v_active integer;
  -- Declared explicitly (third hold review, 2026-12-06): the
  -- privilege loop below uses v_fn, and the §4 revoke loop already
  -- declares it the same way. (PL/pgSQL auto-declares FOR-loop
  -- variables, so this is defensive, not load-bearing — but the
  -- undeclared name read as a compile risk, and matching §4 costs
  -- nothing.)
  v_fn record;
begin
  -- Registry validation runs at migration time, not per event: a
  -- malformed definition fails this migration before any event is
  -- recorded, so it can never abort a gameplay write.
  perform public.validate_achievement_definitions();
  select count(*), count(*) filter (where active)
    into v_total, v_active
    from public.achievement_definitions;
  if v_total <> 22 then
    raise exception 'achievement_definitions has % rows, expected 22.', v_total;
  end if;
  if v_active <> 15 then
    raise exception 'achievement_definitions has % active rows, expected 15 (wave 1).', v_active;
  end if;
  if not exists (
    select 1 from public.achievement_definitions
     where key = 'treasure_hunter'
       and rule_type = 'threshold'
       and value_source = 'payload'
       and value_field = 'gold_to'
       and threshold = 500 and tier_step = 500 and tier_cap = 10000) then
    raise exception 'treasure_hunter rule is not the locked 500 GP tiered rule.';
  end if;
  -- value_source 'max_gold_on_hand' is retired (third hold review,
  -- 2026-12-06): the evaluator must never read live balances, so no
  -- definition may use it. Recheck is strictly event-only.
  if exists (
    select 1 from public.achievement_definitions
     where value_source = 'max_gold_on_hand') then
    raise exception 'value_source ''max_gold_on_hand'' is retired; use a payload value_field.';
  end if;
  if not exists (
    select 1 from public.achievement_tracker_launch where id = 1) then
    raise exception 'achievement_tracker_launch row is missing.';
  end if;
  -- Privilege asserts: the server-only entry points must not be
  -- callable by authenticated users, on ANY overload; the only
  -- self-heal entry point (recheck) must be. reconcile_achievements
  -- no longer exists (second hold review, 2026-12-06).
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    if has_function_privilege('authenticated', v_fn.oid, 'execute') then
      raise exception 'server-only function % must be revoked from authenticated (all overloads).',
        v_fn.oid::regprocedure;
    end if;
  end loop;
  if not has_function_privilege('authenticated',
       'public.recheck_achievements(integer)', 'execute') then
    raise exception 'recheck_achievements must be granted to authenticated.';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'reconcile_achievements') then
    raise exception 'reconcile_achievements must not exist (removed 2026-12-06).';
  end if;
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'campaign_completion_snapshots') then
    raise exception 'campaign_completion_snapshots table is missing.';
  end if;
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaigns'
       and column_name = 'first_started_at') then
    raise exception 'campaigns.first_started_at column is missing.';
  end if;
  if not exists (
    select 1 from information_schema.triggers
     where trigger_schema = 'public'
       and event_object_table = 'achievement_definitions'
       and trigger_name = 'validate_achievement_definition') then
    raise exception 'achievement_definitions validation trigger is missing.';
  end if;
end
$do$;

-- ============================================================================
-- 7. Pre-launch campaign start marks (first_started_at backfill)
-- ============================================================================
-- campaigns.first_started_at starts NULL for every pre-existing
-- campaign. The story_started trigger treats a NULL mark as "never
-- started", so the first post-launch activation of a saved pre-launch
-- campaign would be misread as a genuine start. Mark the campaigns
-- that provably already started, from evidence that only exists if
-- the campaign was activated:
--   * completed_at is not null — a finished campaign was started.
--   * characters currently point at the campaign —
--     create_party_campaign and set_party_active_campaign both move
--     every party character's campaign_id to the newly active
--     campaign, so a character pointing at it proves it was active
--     (timestamp: the earliest such character's updated_at).
--   * the campaign is a party's active_campaign_id right now — it is
--     active, so it started (timestamp: the campaign's created_at;
--     only null-ness is load-bearing).
-- Anything else stays NULL: its first post-launch activation is
-- AMBIGUOUS (third hold review, 2026-12-06) — the story_started
-- trigger records the start but with no predecessor, so
-- the_story_continues cannot fire from it. Only a campaign created
-- after launch, whose first activation the trigger itself
-- witnesses, gets a predecessor. Verified on prod 2026-12-06
-- (read-only):
-- the couples table's be05183e (active now, 2 characters point at
-- it) and the new-test campaign a3b87b1a (active now, 1 character)
-- both get marked, as does Rick's d322193f (active now). The
-- completed couples campaign gets its completed_at.
do $do$
declare
  v_marked integer := 0;
begin
  update public.campaigns c
     set first_started_at = coalesce(
           c.completed_at,
           (select min(ch.updated_at) from public.characters ch
             where ch.campaign_id = c.id),
           c.created_at)
   where c.first_started_at is null
     and (c.completed_at is not null
          or exists (select 1 from public.characters ch
                      where ch.campaign_id = c.id)
          or exists (select 1 from public.parties p
                      where p.active_campaign_id = c.id));
  get diagnostics v_marked = row_count;
  raise notice 'first_started_at backfill: % pre-launch campaigns marked as already started', v_marked;
end
$do$;

-- Verification queries (run by hand after the migration, clone first):
--   select key, rule_type, event_type, active
--     from public.achievement_definitions order by key;
--   select count(*) from public.achievement_events;  -- 0 before backfill
--   -- RLS: as anon, select from achievement_events must be DENIED
--   -- (42501), not silently 0 rows — anon holds no grant at all.
--   -- As a signed-in user, select shows only that user's own rows;
--   -- another user's rows read as 0 rows (policy filter), never as
--   -- an error. Direct INSERT into achievement_events /
--   -- user_achievements as authenticated must be denied (42501).
--   -- Grants: select grantee, privilege_type from information_schema...
--   -- Effective EXECUTE: loop pg_proc for record_achievement_event
--   -- and evaluate_achievements and confirm no overload is
--   -- executable by authenticated (the 9-arg signature is not the
--   -- only callable shape — defaults make shorter calls work too).
--   -- See achievement-tracker-wave1-app-diff.md § Clone test plan.
