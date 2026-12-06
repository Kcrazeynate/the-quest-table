-- ============================================================================
-- Achievement Tracker — Wave 1 backfill (run AFTER chunk 1, clone first)
-- ============================================================================
-- Status: DRAFT for Nathan + reviewer review. DO NOT RUN ON PRODUCTION.
-- Run chunk 1 first (it creates record_achievement_event, which this
-- file calls). This file is intentionally separate from the migration:
-- it is run once, by hand, after the dry-run counts below are reviewed.
--
-- Fourth hold review (2026-12-06 ~11:54 PT) — what changed in this file:
--   * INVITES: the proof is campaign_invites.membership_created
--     (set by respond_campaign_invite from the party_members
--     INSERT's actual row count — chunk-1 §5b), not a timestamp
--     comparison. The freeze requires membership_created IS TRUE.
--     Historical invites answered before that column existed have
--     NULL and are omitted as unprovable — a timestamp can be
--     equal by coincidence; the row count is the insert result.
--   * STORY COPIES: a copy's campaign must have been created AFTER
--     launch (created_at >= achievement_tracker_launch.launched_at)
--     as well as activated (first_started_at set) and started by
--     a campaign member. A §7 mark on a pre-launch campaign is
--     pre-launch evidence only — it does not prove this copy's
--     story started at a table after launch — so pre-launch
--     copies are omitted as unsupported historical candidates.
--   * RUNNER ORDER + SEAL: run_backfill_section processes a
--     section's rows in RECIPIENT lock order (ORDER BY user_id,
--     then source_created_at) instead of source timestamp order,
--     so its advisory-lock order matches live emitters, and it
--     REFUSES to run unless the freeze seal row exists — staged
--     rows are never consumed from an unsealed set.
--   * RERUN PASS CRITERIA (see Part 1): a rerun passes when THAT
--     run inserts 0 events and awards 0 new awards. Skipped
--     (already recorded) may be nonzero — that is the expected
--     idempotency signal, not a failure.
--
-- Third hold review (2026-12-06 ~11:39 PT) — what changed in this file:
--   * STAGING IS OPERATOR-ONLY. achievement_backfill_candidates,
--     achievement_backfill_runs, and achievement_backfill_freeze
--     have RLS enabled with NO policies and all grants revoked
--     from public/anon/authenticated: only the operator running
--     this file (the table owner) can read or write them.
--   * THE FREEZE SEALS EVEN WHEN EMPTY. The seal lives in
--     achievement_backfill_freeze (one row), not in "candidates is
--     non-empty": a freeze over empty source data still seals, so
--     a later re-run cannot silently rebuild a different set.
--   * ONE CONSISTENT SOURCE SNAPSHOT. PART 0a runs inside one
--     REPEATABLE READ transaction (BEGIN ... COMMIT around the DO
--     block), so every section's INSERT ... SELECT reads the same
--     snapshot. Without it, a row created mid-freeze could appear
--     in some sections and not others.
--   * COUNTS COME FROM THE RECORDER. run_backfill_section counts
--     inserted events from record_achievement_event's own return
--     ({"inserted": bool, "awards": [...]}), not from before/after
--     idempotency-key probes. The recorder is the only witness to
--     whether THIS call inserted.
--   * INVITES: joined_at >= responded_at, not created_at — the
--     same acceptance-created proof the live trigger requires
--     (responded_at null = no proof = omitted).
--   * STORY COPIES: a copy + a current member does NOT prove a
--     qualifying start. The copy's campaign must have
--     first_started_at set (chunk-1 §7/trigger: it was activated)
--     AND the starter must be a campaign member of it. A campaign
--     nobody activated, or a starter who never sat at it, earns
--     nothing. Verified on prod 2026-12-06: the only non-null copy
--     is Rick starting his OWN story (starter = author), so
--     a_story_worth_playing earns NOBODY from backfill on prod.
--
-- Second hold review (2026-12-06) — what changed in this file:
--   * ONE FIXED CANDIDATE SET. Part 0a (FREEZE) builds the candidate
--     rows once into achievement_backfill_candidates and never
--     rebuilds them. Preview (Part 0), the write (Part 1), and any
--     rerun all read the SAME frozen rows, so a preview count, a
--     write, and a rerun cannot disagree about what was eligible.
--     If the table is non-empty, the freeze refuses and reports the
--     existing freeze time.
--   * ONLY PROVABLE HISTORY. Removed outright: quest_done backfill
--     (quests carry no completion time, so current membership cannot
--     prove who was a member when a quest completed) and
--     campaign_completed backfill (current campaign_members.role is
--     NOT the role at completion — DM handoff paths update it — and
--     the current member count is NOT the count at completion).
--     both_sides_of_the_screen and table_regular therefore earn
--     from live events only; questing earns from launch day unless
--     a live quest_done event records it.
--   * STRONGER PROOF for the two partial sections. invite_accepted
--     counts ONLY when the joiner has a party_members row in the
--     invite's party — the same membership proof the live trigger
--     requires (an accepted row alone does not prove the membership
--     was created). story_started copies count ONLY when the copy's
--     campaign_id is not null AND the campaign has at least one
--     campaign_members row (someone actually sat at it). Prod proves
--     the point: one of the two surviving copies has campaign_id
--     NULL — a copy with no campaign behind it — and it is skipped.
--   * ACTUALS, NOT PRE-CHECKS. Part 1 reports per section the events
--     actually inserted by THAT run and the new awards actually
--     returned by record_achievement_event, and persists them in
--     achievement_backfill_runs. Part 2 reports from that table.
--     "Skipped (already recorded)" is idempotency information only,
--     never the headline number. Inserted-ness comes from the
--     recorder's own return value ({"inserted": bool, ...}), not
--     from before/after key probes (third hold review, 2026-12-06).
--     Cumulative user_achievements totals in Part 2 include live
--     awards earned since launch and are labelled as such.
--   * PLAYER EXPECTATIONS ARE SNAPSHOT CHECKS ONLY. Part 2 lists
--     what the Dec 6 prod snapshot implies IF the frozen candidate
--     set matches it — as checks to verify against the frozen set,
--     not as predictions. If the clone's data differs, the numbers
--     differ, and that is expected.
--
-- How to use
--   0. Run PART 0a (FREEZE) as one script, BEGIN through COMMIT —
--      the REPEATABLE READ wrapper is part of it, not optional.
--      It populates the candidate set once and seals the freeze
--      (even when it finds zero candidates). Read the NOTICE:
--      per-section candidate counts. Nothing is written to
--      achievement_events yet.
--   1. Run PART 0 (dry-run counts) and read the numbers. Nothing is
--      written by Part 0. It reports frozen eligible candidates AND
--      skips by reason for each section, so a surprising zero is
--      visible before anything is written.
--   2. If the counts look right, run PART 1. It inserts events with
--      created_at = the original row's time (character_created uses
--      updated_at — characters has no created_at), EXCEPT gold and
--      level, which are snapshots taken at freeze time
--      (created_at = freeze time, payload snapshot:true). earned_at
--      on user_achievements is the award time (when the tracker
--      learned of it), NOT the historical event time — never read it
--      as history. Each block reports inserted events vs new awards
--      vs skipped (already recorded); re-running Part 1 must report
--      0 inserted and 0 new awards FOR THAT RUN in every section
--      (fourth hold review, 2026-12-06) — skipped (already
--      recorded) MAY be nonzero on a rerun; that is the expected
--      idempotency signal, not a failure. Judge the rerun by the
--      run row it writes to achievement_backfill_runs, not by
--      skipped being zero.
--   3. Run PART 2 (report) and compare against Part 0 and the
--      snapshot checks.
--
-- Safety
--   * Every event uses the SAME canonical idempotency key the live
--     triggers use (no legacy prefix — a live event and a backfill
--     event for the same real occurrence share one key, so neither
--     can double-award). Every call passes origin 'backfill'.
--     Re-running Part 1 inserts nothing new (ON CONFLICT DO NOTHING)
--     and awards nothing twice (user_achievements PK).
--   * Backfill rule from the design: never award on a guess. A section
--     below lists exactly what is NOT backfilled and why.
--   * Order matters: character events come first so first_character /
--     class counts exist before anything else reads them.
--   * characters has NO created_at column — only updated_at. Character
--     backfill events use updated_at as created_at. That is approximate
--     (an edit moves updated_at), and it only affects ordering, never
--     whether the badge is earned.
--   * Gold and level are SNAPSHOTS, not historical gains: a gold
--     snapshot is emitted only when the character currently holds
--     500+ GP, a level snapshot only when the character is currently
--     level 5+, both with created_at = freeze time and payload
--     snapshot:true, gold_from / level_from null. They say
--     "this is true now", not "this happened then".
--
-- NOT backfilled (no trustworthy history — earns from launch day)
--   * lifesaver, back_from_the_brink, boss_slayer, flawless_victory,
--     last_one_standing, natural_20, natural_1 — wave 2 anyway.
--   * the_story_continues — surviving data cannot prove start
--     sequence / roster: it needs the predecessor campaign, the
--     roster at the old completion, and the roster at the new start,
--     and none of that is recoverable after the fact. Earns from
--     launch day, when the live trigger snapshots it. The backfill
--     also writes NO campaign_completion_snapshots rows.
--   * questing — REMOVED (second hold review). quests has no
--     completion time, so there is no way to prove a current member
--     was a member when a Done quest completed. Old quests credit
--     nobody. Earns from launch day via live quest_done events.
--   * both_sides_of_the_screen, table_regular — REMOVED (second hold
--     review). Both need completion-time facts (role, member count)
--     and the surviving tables only hold CURRENT role / count.
--     campaign_members.role is updated by DM handoff paths, so a
--     current 'dm'/'player' is not proof of the role at completion.
--     Earn from live events only.
--   * first_spell is PARTIAL: only casts that went through the RPCs and
--     were logged in character_changes (kinds slot / cantrip / ritual).
--     Every logged cast counts, even one later undone (the cast
--     happened; undo restores the slot mechanically).
--   * a_story_worth_playing is PARTIAL: only copies whose campaign
--     exists AND was actually activated (first_started_at is not
--     null, per chunk-1 §7 / the live trigger) AND whose starter
--     is a campaign member of it (the starter sat at the table)
--     AND whose campaign was created AFTER launch (created_at >=
--     achievement_tracker_launch.launched_at — fourth hold review,
--     2026-12-06: a pre-launch campaign's activation is ambiguous
--     even when §7 marked it started, so pre-launch copies are
--     omitted as unsupported historical candidates). A copy row
--     alone — let alone one with campaign_id NULL — does not prove
--     the story was started at a table, and a current member row
--     alone does not prove the starter started it
--     (third hold review, 2026-12-06).
--   * welcoming_table is PARTIAL: only invites that went through
--     campaign_invites with status 'accepted' AND whose acceptance
--     provably created the membership — campaign_invites.
--     membership_created IS TRUE, the flag respond_campaign_invite
--     sets from the party_members INSERT's actual row count
--     (chunk-1 §5b; fourth hold review, 2026-12-06). A timestamp
--     comparison is not proof. Invites answered before the flag
--     existed (membership_created NULL) are omitted as unprovable.
--     Join-code joins have no inviter and cannot be recovered.
--     An invite with responded_at null has no proof and is omitted.
-- ============================================================================

-- ============================================================================
-- STAGING TABLES — the frozen candidate set + the run record
-- ============================================================================
-- achievement_backfill_candidates is the ONE fixed candidate set for
-- preview, write, and rerun. It is populated once by PART 0a and
-- never rebuilt: if the freeze seal row exists (or candidates exist
-- without a seal), the freeze refuses. achievement_backfill_freeze
-- is the seal: one row proving the freeze ran, even when it found
-- zero candidates. Keep the set after the run as the audit trail
-- of what was eligible.
-- achievement_backfill_runs records what each Part 1 run ACTUALLY
-- inserted and awarded, per section. Part 2 reports from it — never
-- from a pre-insert existence check and never from cumulative
-- user_achievements totals (those include live awards since launch).

create table if not exists public.achievement_backfill_candidates (
  section text not null,
  idempotency_key text primary key,
  user_id uuid not null,
  event_type text not null,
  campaign_id uuid,
  party_id uuid,
  character_id uuid,
  payload jsonb not null default '{}'::jsonb,
  source_created_at timestamptz not null,
  frozen_at timestamptz not null default now()
);

create table if not exists public.achievement_backfill_runs (
  id uuid primary key default gen_random_uuid(),
  section text not null,
  run_at timestamptz not null default now(),
  inserted_events integer not null default 0,
  new_awards integer not null default 0,
  skipped integer not null default 0
);

-- Freeze seal (third hold review, 2026-12-06): one row proving the
-- candidate set was frozen, even when the freeze found ZERO
-- candidates. The old guard ("candidates is non-empty") did not
-- seal an empty freeze: a re-run over empty source data would
-- rebuild a different set instead of refusing. The freeze refuses
-- whenever this row exists, whatever the candidate count is.
create table if not exists public.achievement_backfill_freeze (
  id integer primary key check (id = 1),
  frozen_at timestamptz not null default now()
);

-- Staging is OPERATOR-ONLY (third hold review, 2026-12-06): RLS
-- enabled with NO policies, and all grants revoked from
-- public/anon/authenticated. Only the operator running this file
-- (the table owner) can read or write the frozen set, the run
-- record, or the seal. A browser caller must never see — let alone
-- rewrite — what the backfill will award.
alter table public.achievement_backfill_candidates enable row level security;
alter table public.achievement_backfill_runs enable row level security;
alter table public.achievement_backfill_freeze enable row level security;
revoke all on public.achievement_backfill_candidates from public, anon, authenticated;
revoke all on public.achievement_backfill_runs from public, anon, authenticated;
revoke all on public.achievement_backfill_freeze from public, anon, authenticated;

-- ============================================================================
-- PART 0a — FREEZE (run once; builds the fixed candidate set)
-- ============================================================================
-- Run the WHOLE block below, BEGIN through COMMIT, as one script:
-- the freeze reads the source tables in many statements, and only
-- the REPEATABLE READ transaction gives every section the SAME
-- snapshot. Running just the DO block (without the wrapper) loses
-- that guarantee: a row created mid-freeze could appear in some
-- sections and not others. One transaction: either the whole set
-- freezes or nothing does, so a failed freeze can simply be
-- re-run. Re-running after a successful freeze reports the existing
-- freeze and changes nothing — the seal row in
-- achievement_backfill_freeze proves the freeze happened even when
-- it found zero candidates (third hold review, 2026-12-06).

begin;
set transaction isolation level repeatable read;

do $do$
declare
  v_frozen_at timestamptz := now();
  v_n integer;
begin
  if exists (select 1 from public.achievement_backfill_freeze) then
    select frozen_at into v_frozen_at
      from public.achievement_backfill_freeze where id = 1;
    select count(*) into v_n
      from public.achievement_backfill_candidates;
    raise notice 'backfill freeze: candidate set already frozen at % (% rows). Reusing it; preview/write/rerun all read this set.', v_frozen_at, v_n;
    return;
  end if;
  if exists (select 1 from public.achievement_backfill_candidates) then
    -- Candidates without a seal: a freeze from the older draft,
    -- which sealed on "candidates is non-empty" and could not seal
    -- an empty set. Do not build over it — inspect it first.
    raise notice 'backfill freeze: candidates exist but there is no freeze seal row. Refusing to rebuild over an unsealed set; inspect achievement_backfill_candidates first.';
    return;
  end if;

  -- 1. character_created (+ level / gold SNAPSHOT candidates for the
  --    same rows). character_created uses updated_at as created_at
  --    (characters has no created_at; ordering-only approximation).
  --    Gold / level are snapshots at freeze time (payload
  --    snapshot:true, from-value null): "this is true now".
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'character_created',
         'character:' || c.id::text,
         c.user_id, 'character_created',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'class', c.class, 'gold', coalesce(c.gold, 0),
           'level', coalesce(c.level, 1)),
         c.updated_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'level_snapshot',
         'level-snapshot:' || c.id::text,
         c.user_id, 'level_changed',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'level_from', null, 'level_to', c.level),
         v_frozen_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
     and coalesce(c.level, 1) >= 5
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'gold_snapshot',
         'gold-snapshot:' || c.id::text,
         c.user_id, 'gold_gained',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'gold_from', null, 'gold_to', c.gold),
         v_frozen_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
     and coalesce(c.gold, 0) >= 500
  on conflict (idempotency_key) do nothing;

  -- 2. spell_cast from the change log (partial history — see header).
  --    ALL logged casts count (slot / cantrip / ritual), regardless
  --    of any later undone flag: a logged spell cast counts even if
  --    later undone (the cast happened; undo restores the slot
  --    mechanically). Companions are skipped.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'spell_cast',
         'change:' || cc.id::text,
         ch.user_id, 'spell_cast',
         cc.campaign_id, null, cc.character_id,
         jsonb_build_object(
           'spell', cc.meta ->> 'spell',
           'kind', case cc.kind when 'slot' then 'slot'
                    when 'cantrip' then 'cantrip' else 'ritual' end,
           'level', cc.amount),
         cc.created_at, v_frozen_at
    from public.character_changes cc
    join public.characters ch on ch.id = cc.character_id
   where cc.kind in ('slot', 'cantrip', 'ritual')
     and ch.user_id is not null
     and left(coalesce(ch.player, ''), 4) <> 'npc_'
  on conflict (idempotency_key) do nothing;

  -- 3. story_published.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'story_published',
         'story-published:' || s.id::text,
         s.owner_id, 'story_published',
         s.campaign_id, null, null,
         jsonb_build_object('story_id', s.id),
         coalesce(s.shared_at, s.updated_at), v_frozen_at
    from public.stories s
   where s.shared is true
  on conflict (idempotency_key) do nothing;

  -- 4. table_joined from party memberships. A party_members row
  --    proves the user joined that table (joining is the decided
  --    proxy for new_tables_new_friends). Tables a player left are
  --    missing and fail closed.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'table_joined',
         'table-joined:' || pm.party_id::text || ':' || pm.user_id::text,
         pm.user_id, 'table_joined',
         null, pm.party_id, null,
         jsonb_build_object('party_id', pm.party_id),
         pm.joined_at, v_frozen_at
    from public.party_members pm
  on conflict (idempotency_key) do nothing;

  -- 5. invite_accepted (partial — invite-table accepts only, AND
  --    only where the acceptance provably created the membership:
  --    campaign_invites.membership_created IS TRUE — the flag
  --    respond_campaign_invite sets from the party_members INSERT's
  --    actual row count (chunk-1 §5b; fourth hold review,
  --    2026-12-06). A timestamp comparison (joined_at >=
  --    responded_at) is NOT proof: two timestamps can be equal by
  --    coincidence or by a manual write, and the trigger cannot
  --    tell that from a real insert. Historical invites answered
  --    before the flag existed have membership_created NULL and
  --    are omitted — unprovable, never awarded on a guess. A
  --    member from before the invite, or a member who joined by
  --    code and then accepted, has membership_created FALSE and
  --    earns nothing.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'invite_accepted',
         'invite-accepted:' || i.id::text,
         i.from_user_id, 'invite_accepted',
         i.campaign_id, c.party_id, null,
         jsonb_build_object(
           'joiner_id', i.to_user_id::text,
           'campaign_id', i.campaign_id,
           'party_id', c.party_id),
         i.responded_at, v_frozen_at
    from public.campaign_invites i
    join public.campaigns c on c.id = i.campaign_id
   where i.status = 'accepted'
     and i.from_user_id <> i.to_user_id
     and i.responded_at is not null
     and i.membership_created is true
  on conflict (idempotency_key) do nothing;

  -- 6. Reviews (both tables) + 5-star rating_received for story
  --    authors. rating_received is a candidate ONLY for a five-star
  --    rating, with the canonical live key
  --    'rating-story-5:<story>:<rater>'.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'review_submitted',
         'review-campaign:' || r.campaign_id::text || ':' || r.user_id::text,
         r.user_id, 'review_submitted',
         r.campaign_id, null, null,
         jsonb_build_object('campaign_id', r.campaign_id, 'rating', r.rating),
         r.created_at, v_frozen_at
    from public.campaign_ratings r
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'review_submitted',
         'review-story:' || r.story_id::text || ':' || r.user_id::text,
         r.user_id, 'review_submitted',
         null, null, null,
         jsonb_build_object('story_id', r.story_id, 'rating', r.rating),
         r.created_at, v_frozen_at
    from public.story_ratings r
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'rating_received',
         'rating-story-5:' || r.story_id::text || ':' || r.user_id::text,
         s.owner_id, 'rating_received',
         null, null, null,
         jsonb_build_object('story_id', r.story_id, 'rating', r.rating,
                            'rater_id', r.user_id::text),
         r.created_at, v_frozen_at
    from public.story_ratings r
    join public.stories s on s.id = r.story_id
   where r.rating = 5
     and s.owner_id is not null
     and s.owner_id <> r.user_id
  on conflict (idempotency_key) do nothing;

  -- 7. story_started — board copies ONLY (author-side events, for
  --    a_story_worth_playing). Stronger proof required (second hold
  --    review; tightened by the third, 2026-12-06, and the fourth,
  --    2026-12-06): the copy's campaign_id must be non-null AND the
  --    campaign must have been actually activated (first_started_at
  --    is not null, per chunk-1 §7 / the live trigger — a copy + a
  --    current member does NOT prove a qualifying start: the
  --    campaign may never have been activated at a table) AND the
  --    starter must be a campaign member of it (the starter sat at
  --    the table — a member row for someone else does not prove the
  --    starter started it) AND the campaign must have been created
  --    AFTER launch (created_at >= achievement_tracker_launch.
  --    launched_at). The last gate is the fourth hold review's:
  --    a pre-launch campaign's activation is ambiguous even when
  --    §7 marked it started — the mark is pre-launch evidence
  --    (completed_at / character updated_at / created_at), not
  --    proof this copy's story started at a table after launch —
  --    so pre-launch copies are omitted as unsupported historical
  --    candidates. If the launch marker is missing, the comparison
  --    is NULL and no copy qualifies (fail closed). A copy row
  --    alone does not prove the story was started at a table —
  --    prod has a copy with campaign_id NULL, which this excludes.
  --    Self-starts excluded. There is NO generic per-campaign
  --    story_started candidate: the_story_continues is NOT
  --    backfilled.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'story_started',
         'story-copy:' || s.source_story_id::text || ':' || s.campaign_id::text,
         src.owner_id, 'story_started',
         s.campaign_id, null, null,
         jsonb_build_object(
           'author_id', src.owner_id::text,
           'starter_id', s.owner_id::text,
           'source_story_id', s.source_story_id,
           'campaign_id', s.campaign_id),
         s.created_at, v_frozen_at
    from public.stories s
    join public.stories src on src.id = s.source_story_id
    join public.campaigns c on c.id = s.campaign_id
   where s.source_story_id is not null
     and s.campaign_id is not null
     and src.owner_id is not null
     and src.owner_id <> s.owner_id
     and c.first_started_at is not null
     and c.created_at >= (select launched_at
                            from public.achievement_tracker_launch
                           where id = 1)
     and exists (
       select 1 from public.campaign_members cm
        where cm.campaign_id = s.campaign_id
          and cm.user_id = s.owner_id)
  on conflict (idempotency_key) do nothing;

  raise notice 'backfill freeze complete at %. Candidate set is fixed from here on; preview, write, and rerun all read these rows.', v_frozen_at;
  -- Per-section counts are read by PART 0 below; the freeze itself
  -- reports only the total so the NOTICE stays short.
  select count(*) into v_n from public.achievement_backfill_candidates;
  raise notice 'backfill freeze: % total candidates frozen.', v_n;
  -- Seal the freeze even when v_n is 0 (third hold review,
  -- 2026-12-06): an empty candidate set is still a frozen set, and
  -- a later re-run must refuse instead of rebuilding over changed
  -- source data.
  insert into public.achievement_backfill_freeze (id, frozen_at)
  values (1, v_frozen_at);
end
$do$;

commit;

-- ============================================================================
-- PART 0 — DRY RUN COUNTS (read-only; run this after the freeze)
-- ============================================================================
-- Eligible counts come ONLY from the frozen candidate set — never
-- from a fresh read of the source tables, so the preview cannot
-- disagree with the write. Skip counts are live explanatory reads:
-- they say why a row did NOT become a candidate.

-- Freeze identity: when the set was fixed, and how many rows it has.
select min(frozen_at) as frozen_at, count(*) as candidates
  from public.achievement_backfill_candidates;

-- Eligible candidates per section (frozen set).
select section, count(*) as candidates
  from public.achievement_backfill_candidates
 group by section order by section;

-- Skips by reason (what did NOT become a candidate, and why). Read
-- these alongside the eligible counts above: a surprising zero in
-- Part 1 should be explainable from a number here.
select 'skip_dismissed_characters' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and coalesce(dismissed, false) = true;

select 'skip_companion_characters' as source, count(*) as rows
  from public.characters
 where user_id is null
    or left(coalesce(player, ''), 4) = 'npc_';

select 'skip_self_invites' as source, count(*) as rows
  from public.campaign_invites
 where status = 'accepted'
   and from_user_id = to_user_id;

select 'skip_self_starts' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.owner_id = (select owner_id from public.stories
                      where id = s.source_story_id);

-- Accepted invites whose acceptance did NOT create the membership
-- (membership_created is false — the joiner was already a member,
-- or joined by code first — or NULL: answered before the flag
-- existed, or answered by a path that bypassed the RPC): no
-- candidate (fourth hold review, 2026-12-06: the proof is the
-- INSERT result flag, not a timestamp comparison).
select 'skip_invites_no_membership' as source, count(*) as rows
  from public.campaign_invites i
  join public.campaigns c on c.id = i.campaign_id
 where i.status = 'accepted'
   and i.from_user_id <> i.to_user_id
   and (i.responded_at is null
        or i.membership_created is not true);

-- Story copies with no campaign behind them, or a campaign that was
-- never activated, or a starter who never sat at it: the copy alone
-- (and a current member row alone) does not prove the story was
-- started (third hold review, 2026-12-06).
select 'skip_copies_no_campaign' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is null;

select 'skip_copies_never_started' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.first_started_at is null;

-- Story copies whose campaign was created BEFORE launch: the
-- activation is ambiguous even when §7 marked the campaign
-- started (fourth hold review, 2026-12-06) — a pre-launch mark
-- is pre-launch evidence, not proof this copy's story started at
-- a table after launch. Omitted as unsupported historical
-- candidates.
select 'skip_copies_prelaunch_ambiguous' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.created_at < (select launched_at
                         from public.achievement_tracker_launch
                        where id = 1);

select 'skip_copies_starter_not_member' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is not null
   and not exists (
     select 1 from public.campaign_members cm
      where cm.campaign_id = s.campaign_id
        and cm.user_id = s.owner_id);

-- NOT backfilled at all (second hold review, 2026-12-06): Done
-- quests and completed campaigns credit nobody from history. These
-- counts are shown so the omission is visible, not silent.
select 'not_backfilled_quests_done' as source, count(*) as rows
  from public.quests q
 where q.status = 'Done';

select 'not_backfilled_campaigns_completed' as source, count(*) as rows
  from public.campaigns c
 where c.completed_at is not null;

select 'gold_below_500_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(gold, 0) < 500;

select 'level_below_5_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(level, 1) < 5;

-- Candidates whose key is already recorded (live event or an earlier
-- backfill run). These will report as "skipped (already recorded)"
-- in Part 1 — idempotency information, not a failure.
select section, count(*) as already_recorded
  from public.achievement_backfill_candidates bc
 where exists (
   select 1 from public.achievement_events e
    where e.idempotency_key = bc.idempotency_key)
 group by section order by section;

-- ============================================================================
-- PART 1 — THE RUN (writes events + awards from the FROZEN set)
-- ============================================================================
-- Run the section calls in order below. Each call reads ONLY the
-- frozen candidate rows for its section — never the source tables —
-- so preview, write, and rerun all agree on what was eligible.
-- Each call reports ACTUALS for that run: events this run inserted
-- (from the recorder's own {"inserted": ...} return — third hold
-- review, 2026-12-06, not from before/after key probes) and new
-- awards actually returned by record_achievement_event. Both
-- numbers are persisted in achievement_backfill_runs. "Skipped
-- (already recorded)" is idempotency information only, never the
-- headline.
-- Re-running Part 1 must report 0 inserted and 0 new awards FOR
-- THAT RUN in every section (fourth hold review, 2026-12-06):
-- judge it by the run row it writes to
-- achievement_backfill_runs — inserted_events = 0 AND new_awards
-- = 0. Skipped (already recorded) MAY be nonzero on a rerun; that
-- is the expected idempotency signal, not a failure. If any call
-- fails, fix it and re-run: finished sections insert nothing the
-- second time. A call before the freeze seal exists raises
-- instead of running (run_backfill_section requires the seal).

-- Backfill-only tooling. Security definer (it writes events), but
-- NOT granted to any role: only the database owner running this file
-- can execute it. A browser caller must never be able to run the
-- backfill.
create or replace function public.run_backfill_section(p_section text)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_c record;
  v_result jsonb;
  v_inserted integer := 0;
  v_new_awards integer := 0;
  v_skipped integer := 0;
begin
  -- SEAL REQUIRED (fourth hold review, 2026-12-06): never consume
  -- staged rows from an unsealed set. Part 1 runs only after Part
  -- 0a froze the candidates and wrote the seal row; a call before
  -- the freeze (or against a candidates table built by hand)
  -- raises instead of awarding from an unfrozen set.
  if not exists (select 1 from public.achievement_backfill_freeze where id = 1) then
    raise exception 'backfill %: no freeze seal row — run PART 0a (FREEZE) before PART 1.', p_section;
  end if;
  -- RECIPIENT LOCK ORDER (fourth hold review, 2026-12-06): rows are
  -- processed in ascending user_id order (then source time within
  -- a user), NOT in source timestamp order. record_achievement_event
  -- takes a per-user advisory lock, and live emitters take those
  -- locks in ascending user_id order for the whole transaction —
  -- the backfill runner must take them in the same order, so a
  -- backfill running alongside live play cannot deadlock against
  -- it. source_created_at is only the tiebreak within one user,
  -- where order cannot deadlock (one lock, re-entrant).
  for v_c in
    select * from public.achievement_backfill_candidates
     where section = p_section
     order by user_id, source_created_at, idempotency_key
  loop
    -- Inserted-ness comes from the recorder's own return value
    -- (third hold review, 2026-12-06), NOT from before/after
    -- idempotency-key probes: a before/after probe counts a key,
    -- not this call, and a concurrent insert between the two
    -- probes would be misattributed to this run. The recorder
    -- returns {"inserted": bool, "awards": [...]}; a duplicate key
    -- reports inserted=false with no awards.
    v_result := public.record_achievement_event(
      v_c.user_id, v_c.event_type,
      v_c.campaign_id, v_c.party_id, v_c.character_id,
      v_c.payload, v_c.idempotency_key,
      v_c.source_created_at, 'backfill');
    if coalesce((v_result ->> 'inserted')::boolean, false) then
      v_inserted := v_inserted + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
    v_new_awards := v_new_awards
      + coalesce(jsonb_array_length(v_result -> 'awards'), 0);
  end loop;
  insert into public.achievement_backfill_runs
    (section, inserted_events, new_awards, skipped)
  values (p_section, v_inserted, v_new_awards, v_skipped);
  raise notice 'backfill %: % events inserted, % new awards, % skipped (already recorded)',
    p_section, v_inserted, v_new_awards, v_skipped;
end;
$function$;

revoke all on function public.run_backfill_section(text)
  from public, anon, authenticated;

-- Character events first so first_character / class counts exist
-- before anything else reads them.
select public.run_backfill_section('character_created');
select public.run_backfill_section('level_snapshot');
select public.run_backfill_section('gold_snapshot');
select public.run_backfill_section('spell_cast');
select public.run_backfill_section('story_published');
select public.run_backfill_section('table_joined');
select public.run_backfill_section('invite_accepted');
select public.run_backfill_section('review_submitted');
select public.run_backfill_section('rating_received');
select public.run_backfill_section('story_started');

-- ============================================================================
-- PART 2 — REPORT (read-only; compare against Part 0 + snapshot checks)
-- ============================================================================
-- Only backfill-origin events are reported here: live events recorded
-- after launch must not be mistaken for backfilled history. Note that
-- earned_at on user_achievements is the AWARD time (when the tracker
-- learned of it), not the historical event time — never read it as
-- history.

-- What each run ACTUALLY inserted and awarded, per section.
-- This is the authoritative backfill record — not a pre-insert
-- existence check and not a cumulative total.
select section,
       sum(inserted_events) as events_inserted_total,
       sum(new_awards) as new_awards_total,
       sum(skipped) as skipped_total,
       max(run_at) as last_run_at
  from public.achievement_backfill_runs
 group by section order by section;

-- Backfill-origin events by type (the event log's own record).
select event_type, count(*) as events, count(distinct user_id) as users
  from public.achievement_events
 where origin = 'backfill'
 group by event_type order by event_type;

-- Awards by key/tier for the wave-1 keys. CUMULATIVE: this includes
-- any LIVE awards earned since launch for the same keys. Compare
-- against achievement_backfill_runs (above) for the
-- backfill-attributable numbers; a key whose cumulative count exceeds
-- its run-table new_awards gained the difference from live play.
select key, tier, count(*) as players
  from public.user_achievements
 where key in (
   'first_character', 'seasoned_adventurer', 'published_storyteller',
   'both_sides_of_the_screen', 'the_story_continues', 'welcoming_table',
   'first_spell', 'questing', 'treasure_hunter', 'first_review',
   'five_star_story', 'a_story_worth_playing', 'new_tables_new_friends',
   'table_regular', 'character_for_every_occasion')
 group by key, tier order by key, tier;

-- ============================================================================
-- SNAPSHOT CHECKS — verify against the FROZEN candidate set, not predictions
-- ============================================================================
-- The numbers below are the Dec 6, 2026 prod snapshot (read-only
-- verification that day). They are CHECKS: if the frozen candidate
-- set was built from the same data, the backfill must produce
-- exactly this. If the clone's data differs from the snapshot, the
-- numbers differ — and that is expected. A mismatch against the
-- frozen set itself (not against this snapshot) is what stops the
-- run: read the events before telling Nathan the backfill is done.
--
-- Snapshot (prod, 2026-12-06):
--   Nathan: 4 characters, 4 distinct classes, max level 5,
--     max gold 414 GP. 1 party membership. 1 shared story.
--   Rick: 1 character, 1 class, max level 1, max gold 15 GP.
--     2 party memberships. 1 shared story.
--   Angela: 1 character, 1 class, max level 2, max gold 19 GP.
--     1 party membership.
--   Logged spell casts (character_changes slot/cantrip/ritual): 0.
--   Campaign invites: 0 rows at all (so no accepted invites).
--   Campaign ratings: 0. Story ratings: 0 (so no five-star ratings
--     anywhere). Done quests: 5 (all in the completed couples
--     campaign). Completed campaigns: 1.
--   Story copies: 2 — one with campaign_id NULL (SKIPPED, no
--     campaign behind it), one pointing at Rick's d322193f whose
--     single campaign member is Rick himself (SKIPPED: it is Rick
--     starting his OWN story cff7db3a — starter = source author, a
--     self-start; verified 2026-12-06, third hold review — and
--     d322193f was created 2026-12-03, BEFORE launch, so it is
--     also excluded as an ambiguous pre-launch activation by the
--     fourth hold review's created_at >= launched_at gate). So
--     a_story_worth_playing earns NOBODY from backfill on prod.
--
-- Expected from the frozen set IF it matches the snapshot:
--   Nathan: first_character, seasoned_adventurer tier 5,
--     character_for_every_occasion (4 classes),
--     published_storyteller.
--   Rick: first_character, published_storyteller.
--   Angela: first_character.
--   NOBODY: treasure_hunter (richest balance is 414 GP — nobody
--     reaches 500), first_spell (0 logged casts), questing /
--     both_sides_of_the_screen / table_regular / the_story_continues
--     (not backfilled — see header), welcoming_table (0 invite rows
--     at all), five_star_story (0 five-star ratings),
--     new_tables_new_friends (most tables per user is 2),
--     a_story_worth_playing (both copies excluded — one has no
--     campaign, one is a self-start on a pre-launch campaign,
--     so it is also ambiguous under the fourth hold review's
--     post-launch gate).
--   If the report shows anything else, stop and read the events
--   before telling Nathan the backfill is done.
