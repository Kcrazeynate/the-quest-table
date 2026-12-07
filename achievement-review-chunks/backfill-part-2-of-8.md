om achievement_backfill_runs (per run,
--     per section); a live-award total is NOT derivable from
--     the event query and must never be presented as one.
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
--     campaign_members row (someone actually sat at it). SUPERSEDED by the sixth hold review (2026-12-06): the
--     story_started section is omitted entirely — no copy row,
--     however strong, can prove the initiating account the live
--     award requires.
--   * ACTUALS, NOT PRE-CHECKS. Part 1 reports per section the events
--     actually inserted by THAT run and the new awards actually
--     returned by record_achievement_event, and persists them in
--     achievement_backfill_runs. Part 2 reports from that table.
--     "Skipped (already recorded)" is idempotency information only,
--     never the headline number. Inserted-ness comes from the
--     recorder's own return value ({"inserted": bool, ...}), not
--     from before/after key probes (third hold review, 2026-12-06).
--     Part 2 reports per run_id from achievement_backfill_runs
--     (sixth hold review, 2026-12-06); it no longer reports
--     cumulative user_achievements totals, and live awards are
--     never derived by subtracting section totals from them.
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
--   2. If the counts look right, run PART 1 — AFTER the writer
--      pause/drain step in the Part 1 header (zero in-flight
--      achievement writers, confirmed by the pg_stat_activity
--      check there). Part 1 opens ONE run with
--      begin_backfill_run(), runs each section as its own
--      transaction, and closes the run with finish_backfill_run().
--      It inserts events with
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
--      snapshot checks. Run it as one script with ON_ERROR_STOP:
--      Part 2 opens with a verification DO block that RAISES on a
--      missing or mismatched seal (eighth hold review,
--      2026-12-06) and suppresses the report — a report printed
--      under a failed verification is void.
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
--   * first_spell is NOT BACKFILLED AT ALL (twelfth hold review,
--     2026-12-07): the spell_cast section is omitted entirely —
--     see section 2 in Part 0a. A logged cast proves a cast
--     happened, not who owned the character or whether it was a
--     companion at the time, and character_changes carries no
--     cast-time actor. first_spell earns from launch day, when
--     the live trigger reads the owner at cast time. (It used
--     to be PARTIAL — every logged cast counted, even one later
--     undone — that assumed the current owner was the cast-time
--     owner, which the surviving tables cannot prove.)
--   * a_story_worth_playing is NOT BACKFILLED AT ALL (sixth hold
--     review, 2026-12-06).
--     The live award requires the server-recorded association in
--     chunk-1 achievement_story_activations (source story +
--     campaign + INITIATING account, recorded at activation time).
--     A copy row cannot prove who initiated the start, and the
--     old section inferred the starter from the campaign owner.
--     No historical row can reconstruct the initiating account,
--     so every story copy is omitted, however strong its other
--     evidence looks. DEFERRED (seventh hold review,
--     2026-12-06): the badge earns from NO activation in wave 1,
--     live or backfilled — there is no live author award for
--     this text to describe any more.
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
  run_id uuid not null,
  section text not null,
  run_at timestamptz not null default now(),
  inserted_events integer not null default 0,
  new_awards integer not null default 0,
  skipped integer not null default 0
);

-- Sixth hold review (2026-12-06): one run, one id. A Part 1 run
-- is opened by begin_backfill_run() (status 'running'), every
-- section row carries that run's run_id, and
-- finish_backfill_run() closes it ('