-- ============================================================================
-- Achievement Tracker — Wave 1 backfill (run AFTER chunk 1, clone first)
-- ============================================================================
-- Status: DRAFT for Nathan + reviewer review. DO NOT RUN ON PRODUCTION.
-- Run chunk 1 first (it creates record_achievement_event, which this
-- file calls). This file is intentionally separate from the migration:
-- it is run once, by hand, after the dry-run counts below are reviewed.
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
--     never the headline number. Cumulative user_achievements
--     totals in Part 2 include live awards earned since launch and
--     are labelled as such.
--   * PLAYER EXPECTATIONS ARE SNAPSHOT CHECKS ONLY. Part 2 lists
--     what the Dec 6 prod snapshot implies IF the frozen candidate
--     set matches it — as checks to verify against the frozen set,
--     not as predictions. If the clone's data differs, the numbers
--     differ, and that is expected.
--
-- How to use
--   0. Run PART 0a (FREEZE). It populates the candidate set once.
--      Read the NOTICE: per-section candidate counts. Nothing is
--      written to achievement_events yet.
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
--      0 inserted and 0 new awards everywhere.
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
--     exists AND has at least one campaign member (someone sat at
--     it). A copy row alone — let alone one with campaign_id NULL —
--     does not prove the story was started at a table.
--   * welcoming_table is PARTIAL: only invites that went through
--     campaign_invites with status 'accepted' AND whose joiner has a
--     party_members row in the invite's party with joined_at at or
--     after the invite's created_at (the membership the acceptance
--     created — a member from before the invite earns nothing).
--     Join-code joins have no inviter and cannot be recovered.
-- ============================================================================

-- ============================================================================
-- STAGING TABLES — the frozen candidate set + the run record
-- ============================================================================
-- achievement_backfill_candidates is the ONE fixed candidate set for
-- preview, write, and rerun. It is populated once by PART 0a and
-- never rebuilt: if it is non-empty the freeze refuses. Keep it
-- after the run as the audit trail of what was eligible.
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

-- ============================================================================
-- PART 0a — FREEZE (run once; builds the fixed candidate set)
-- ============================================================================
-- One transaction: either the whole set freezes or nothing does, so
-- a failed freeze can simply be re-run. Re-running after a
-- successful freeze reports the existing freeze and changes nothing.

do $do$
declare
  v_frozen_at timestamptz := now();
  v_n integer;
begin
  if exists (select 1 from public.achievement_backfill_candidates) then
    select min(frozen_at), count(*) into v_frozen_at, v_n
      from public.achievement_backfill_candidates;
    raise notice 'backfill freeze: candidate set already frozen at % (% rows). Reusing it; preview/write/rerun all read this set.', v_frozen_at, v_n;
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
  --    the joiner must have a party_members row in the invite's
  --    party whose joined_at is at or after the invite's created_at
  --    — the same proof the live trigger requires. A member from
  --    before the invite earns nothing. An accepted row with no
  --    membership behind it earns nothing.)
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
         coalesce(i.responded_at, i.created_at), v_frozen_at
    from public.campaign_invites i
    join public.campaigns c on c.id = i.campaign_id
   where i.status = 'accepted'
     and i.from_user_id <> i.to_user_id
     and exists (
       select 1 from public.party_members pm
        where pm.party_id = c.party_id
          and pm.user_id = i.to_user_id
          and pm.joined_at >= i.created_at)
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
  --    review): the copy's campaign_id must be non-null AND the
  --    campaign must have at least one campaign_members row
  --    (someone actually sat at it). A copy row alone does not prove
  --    the story was started at a table — prod has a copy with
  --    campaign_id NULL, which this excludes. Self-starts excluded.
  --    There is NO generic per-campaign story_started candidate:
  --    the_story_continues is NOT backfilled.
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
   where s.source_story_id is not null
     and s.campaign_id is not null
     and src.owner_id is not null
     and src.owner_id <> s.owner_id
     and exists (
       select 1 from public.campaign_members cm
        where cm.campaign_id = s.campaign_id)
  on conflict (idempotency_key) do nothing;

  raise notice 'backfill freeze complete at %. Candidate set is fixed from here on; preview, write, and rerun all read these rows.', v_frozen_at;
  -- Per-section counts are read by PART 0 below; the freeze itself
  -- reports only the total so the NOTICE stays short.
  select count(*) into v_n from public.achievement_backfill_candidates;
  raise notice 'backfill freeze: % total candidates frozen.', v_n;
end
$do$;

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

-- Accepted invites whose joiner has NO membership row in the
-- invite's party, or whose membership PREDATES the invite (they
-- already belonged; the acceptance created nothing): no candidate
-- (second hold review, 2026-12-06).
select 'skip_invites_no_membership' as source, count(*) as rows
  from public.campaign_invites i
  join public.campaigns c on c.id = i.campaign_id
 where i.status = 'accepted'
   and i.from_user_id <> i.to_user_id
   and not exists (
     select 1 from public.party_members pm
      where pm.party_id = c.party_id
        and pm.user_id = i.to_user_id
        and pm.joined_at >= i.created_at);

-- Story copies with no campaign behind them, or a campaign nobody
-- sat at: the copy alone does not prove the story was started.
select 'skip_copies_no_campaign' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is null;

select 'skip_copies_no_members' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is not null
   and not exists (
     select 1 from public.campaign_members cm
      where cm.campaign_id = s.campaign_id);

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
-- (key absent before the call, present after it) and new awards
-- actually returned by record_achievement_event. Both numbers are
-- persisted in achievement_backfill_runs. "Skipped (already
-- recorded)" is idempotency information only, never the headline.
-- Re-running Part 1 must report 0 inserted and 0 new awards in
-- every section: the same frozen set, the same keys, all already
-- recorded. If any call fails, fix it and re-run: finished sections
-- insert nothing the second time.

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
  v_before boolean;
  v_after boolean;
  v_awards jsonb;
  v_inserted integer := 0;
  v_new_awards integer := 0;
  v_skipped integer := 0;
begin
  for v_c in
    select * from public.achievement_backfill_candidates
     where section = p_section
     order by source_created_at
  loop
    select exists (
      select 1 from public.achievement_events
       where idempotency_key = v_c.idempotency_key)
      into v_before;
    v_awards := public.record_achievement_event(
      v_c.user_id, v_c.event_type,
      v_c.campaign_id, v_c.party_id, v_c.character_id,
      v_c.payload, v_c.idempotency_key,
      v_c.source_created_at, 'backfill');
    select exists (
      select 1 from public.achievement_events
       where idempotency_key = v_c.idempotency_key)
      into v_after;
    if not v_before and v_after then
      -- Actually inserted by THIS run (key absent before, present
      -- after). A concurrent live event for the same historical key
      -- is not possible for these sections: the keys name historical
      -- rows (character:<id>, change:<id>, ...) that live triggers
      -- cannot re-emit.
      v_inserted := v_inserted + 1;
    elsif v_before then
      v_skipped := v_skipped + 1;
    else
      -- Absent before AND after: the recorder did not insert. That
      -- must not pass silently.
      v_skipped := v_skipped + 1;
      raise warning 'backfill %: candidate % was not recorded',
        p_section, v_c.idempotency_key;
    end if;
    v_new_awards := v_new_awards
      + coalesce(jsonb_array_length(v_awards), 0);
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
--   Accepted invites: 0. Campaign ratings: 0. Story ratings: 0
--     (so no five-star ratings anywhere). Done quests: 5 (all in
--     the completed couples campaign). Completed campaigns: 1.
--   Story copies: 2 — one with campaign_id NULL (SKIPPED, no
--     campaign behind it), one pointing at Rick's d322193f with
--     1 campaign member (counts, for the SOURCE story's author if
--     the starter differs).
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
--     (not backfilled — see header), welcoming_table (0 accepted
--     invites with membership), five_star_story (0 five-star
--     ratings), new_tables_new_friends (most tables per user is 2).
--   a_story_worth_playing: the author of the source story behind
--     the d322193f copy, if the starter differs from the author.
--   If the report shows anything else, stop and read the events
--   before telling Nathan the backfill is done.
