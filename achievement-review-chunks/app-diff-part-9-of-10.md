ck cannot invent the event — it is event replay
    only). There is NO reconcile step any more; the missing award
    stays missing until the event is reconstructed by authoritative
    evidence. Do NOT test a "disable trigger then recover" path —
    that test was deleted with `reconcile_achievements()`.

Delete all fixture rows afterwards (scratch user, party,
campaign, quest, characters, their events and awards) so the
clone stays clean for the next rehearsal.

### Step 3 — Backfill dry-run, then run, on the clone
- Run Part 0a (FREEZE) of
  `migrations/achievement-backfill-wave1.sql` AS ONE SCRIPT,
  BEGIN through COMMIT (the REPEATABLE READ wrapper is part of
  it — third hold review, 2026-12-06). Record the freeze time and
  per-section candidate counts. Run it again: expect the "already
  frozen" NOTICE and zero changes (same set, hash verified
  against the seal — sixth hold review, 2026-12-06). Verify the
  seal row exists: `select count(*) from
  public.achievement_backfill_freeze;` → `1` — even if the freeze
  found zero candidates — and that it carries `candidates_hash`
  and `candidate_count`, and that the candidate table still
  hashes to the sealed value (`select
  public.achievement_backfill_candidates_hash();`), and that
  `achievement_backfill_freeze_sections` has 8 rows whose digests
  match (Part 0's per-section seal check, eighth hold review,
  2026-12-06).
- WRITER PAUSE / DRAIN (sixth hold review, 2026-12-06): before
  Part 1, pause live writers and run the Part 1 header's
  `pg_stat_activity` check — proceed only with zero in-flight
  achievement writers. If pause/drain cannot be established,
  do NOT run the backfill concurrently with live play. The
  `pg_stat_activity` query is the CHECK that the drain
  happened, after writers have been paused — it is not the
  pause itself (fourteenth hold review, 2026-12-07).
- ONE SEQUENCE (thirteenth hold review, 2026-12-07 — the old
  text described Part 1 running before the Part 0 dry-run
  review, then running Part 1 again; there is exactly one
  order now): (1) FREEZE — Part 0a, as above. (2) PREVIEW AND
  REVIEW — run Part 0 (the diagnostics below the freeze: eligible
  counts FROM the frozen set + skipped counts per section) and
  review them BEFORE any write; a wrong preview stops the run
  here, it does not get fixed by running Part 1 twice. (3)
  PAUSE AND DRAIN — the writer pause/drain gate above, for the
  whole Part 1 write phase. (4) FIRST RUN — Part 1 as ONE RUN:
  `select public.begin_backfill_run(gen_random_uuid());` (copy
  the returned run_id — the SAME id goes into every section call
  and into finish), then each section as its OWN transaction
  (separate SELECTs, never wrapped in BEGIN ... COMMIT), e.g.
  `select public.run_backfill_section('<run_id>', 'character_created');`,
  then `select public.finish_backfill_run('<run_id>');` — 8 sections,
  no `story_started` call (that section is omitted, sixth hold
  review, 2026-12-06). If a section fails, close the run as
  failed and re-run as a NEW run_id. (5) VERIFIED REPORT — run
  Part 2 and compare its report against the run's own rows (see
  below). (6) RERUN — a NEW run_id against the SAME seal (no
  re-freeze), same pause/drain, same verification; see the
  rerun criteria below. No step is repeated to paper over a
  failed one: a failed run is marked failed and replaced by a
  new run_id.
- PART 1c — LIVE-EVENT STRICT AUDIT (fourteenth hold review,
  2026-12-07): after the first run, run
  `select public.audit_live_events_strict();` as its own
  transaction. It re-evaluates every pre-existing live-origin
  event in strict mode and repairs missed awards; it RAISES
  (and logs a 'failed' audit row) if any event fails, and
  Part 2 refuses the seal until a passing audit exists for
  that seal hash. A complete backfill run proves NEWLY
  INSERTED events were evaluated successfully; pre-existing
  keys were NOT re-evaluated by the run — the audit is the
  separate path that proves them.
- ACCEPTANCE (fourteenth hold review, 2026-12-07): after the
  rerun, call
  `select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>');`.
  It RAISES unless both runs are 'complete', eight sections
  each, per-section inserted+skipped equals the sealed
  candidate count, and the rerun inserted ZERO everywhere.
  A rerun that inserted anything was a RECOVERY run — report
  it as one, with the failed run it recovered from, not as
  the idempotency rerun. Part 2's DO block verifies the SEAL
  only; this function is the named-run acceptance.
- Run Part 2 after Part 1. Compare against the Part 2 snapshot
  checks in the backfill file (Nathan: `first_character`,
  `seasoned_adventurer` tier 5, `character_for_every_occasion`
  (4 classes), `published_storyteller`; NO `treasure_hunter` for
  Nathan — max gold on hand is 414 GP; NO `questing`,
  `both_sides_of_the_screen`, `the_story_continues`, or
  `table_regular` from clone history — those are not backfilled
  any more; NO `a_story_worth_playing` for anyone — the
  `story_started` backfill section is omitted entirely (sixth
  hold review, 2026-12-06: no copy can prove the initiating
  account); NO `welcoming_table` — zero invite rows
  at all). Verify Part 2's numbers come from
  `achievement_backfill_runs` UNDER THE RUN'S run_id (actual
  inserted events and new awards per section, counted from the
  recorder's return), not from cumulative `user_achievements`
  totals (Part 2 no longer reports those at all).
- SEAL GUARD (fourth hold review, 2026-12-06; hash + run guards
  by the sixth; explicit run id + pinned snapshot by the seventh,
  2026-12-06; pinned snapshot + failing Part 2 by the eighth,
  2026-12-06): before Part 1, prove the guards work — call
  `run_backfill_section('<run_id>', '<section>')` for one section
  on a scratch clone state with NO freeze seal row (or in a
  transaction that deletes the seal and rolls back) and expect it
  to RAISE instead of consuming staged rows; call it with a seal
  but NO open run and expect it to RAISE; call it under a STALE
  or UNKNOWN run id and assert it RAISES and writes NOTHING
  under the sole open run (thirteenth hold review, 2026-12-07 —
  this REPLACES the old test that called a section under a
  DIFFERENT OPEN run's id: two open runs can never exist, the
  one-running-run index forbids them, so that test was
  unbuildable. The stale/unknown-ID test proves the same thing
  the old test was for — a section cannot be attributed to the
  wrong run — in a form the index allows: a completed run's id,
  and a random uuid that was never opened, must both raise, and
  `achievement_backfill_runs` must show no row under either id
  and no extra row under the open run); call
  `begin_backfill_run(gen_random_uuid())`
  with a candidate table whose hash no longer matches the seal
  (add then remove a scratch candidate row in a rolled-back
  transaction, or point it at a tampered set) and expect it to
  RAISE; call `begin_backfill_run('<same-id>')` twice with the
  SAME id and expect the second to RAISE (a run id is single-use);
  open a second run while one is 'running' and expect it to
  RAISE (the partial unique index on one 'running' run — and a
  direct INSERT of a second 'running' row into
  `achievement_backfill_run_log` must raise a unique violation
  at the INDEX, not just at the function check); re-seal the
  freeze (new frozen_at) after opening a run, then call a
  section under that run and expect it to RAISE (the pinned
  snapshot no longer matches the seal); call the SAME section
  twice under one run and expect the second to RAISE (unique
  (run_id, section) — and a direct INSERT of a duplicate
  (run_id, section) row into `achievement_backfill_runs` must
  raise a unique violation at the INDEX);   TAMPER, WHOLE SET (eighth hold): change one candidate row's
  payload (in a scratch clone, or in a rolled-back transaction)
  and call the section — expect it to RAISE on the whole-set
  digest mismatch BEFORE consuming anything. This exercises the
  whole-set hash guard; it does NOT demonstrate the
  consumed-section guard, because the whole-set check fires
  first. TAMPER, SECTION SEAL ONLY (ninth hold review,
  2026-12-06): change ONLY the per-section seal row for one
  section (`achievement_backfill_freeze_sections.candidates_hash`
  for e.g. 'gold_snapshot'), leaving the candidates AND the
  whole-set seal intact — then call that section and expect it
  to RAISE on the per-section digest mismatch (the digest
  recomputed from the consumed temp snapshot no longer matches
  the tampered seal). This is the test that proves the
  consumed-section guard works on its own. RUN-FAILED
  SERIALIZATION (eighth hold): in one
  session hold the run row lock (`SELECT ... FOR UPDATE` on the
  run_log row, transaction left open), then call
  run_backfill_section in a second session — it must BLOCK (not
  pass the 'running' check) until the first session commits;
  have the first session mark the run failed and commit, then
  the blocked section call must RAISE (status 'failed'), not
  run; FINISH, DISTINCT SECTIONS (eighth hold): hand-build a run
  with eight DISTINCT section rows where one name is UNEXPECTED
  (e.g. 'story_started') and one expected section is MISSING
  (e.g. no 'gold_snapshot'), then call finish_backfill_run and
  expect it to RAISE (missing expected section). NOTE: the old
  test — 9 rows but only 8 distinct sections — is UNBUILDABLE
  under the unique index on (run_id, section) (a duplicate
  section row cannot be inserted at all), so it is replaced by
  this test; do not try to build the old state. PART 2 FAILS
  (eighth hold): delete the seal row (scratch clone, or
  rolled-back) and run Part 2 — expect the verification DO block
  to RAISE and the report to be suppressed (no report queries
  print); restore the seal and re-run for a clean report.
- EVALUATION FAILURE, STRICT VS LIVE (thirteenth hold review,
  2026-12-07): a completed run must prove evaluation SUCCEEDED,
  not just that keys were already recorded. Controlled failure
  test, on the scratch clone, in a rolled-back transaction:
  disable the definitions validator trigger
  (`validate_achievement_definition` on
  `achievement_definitions`), insert a definition
  with an unknown `rule_type` (e.g. `rule_type = 'bogus'`), then
  (a) call `evaluate_achievements(<an event id>, true)` — it
  MUST RAISE naming the definition; (b) call it with
  `p_strict = false` (the live default) — it must WARN, award
  nothing for that definition, and still evaluate the OTHER
  definitions for the event; (c) call
  `run_backfill_section` for a section containing an event of
  that type with strict mode on — it MUST RAISE and the section
  must write NO result row (the transaction rolls back whole),
  so `finish_backfill_run` cannot complete that run. Roll the
  transaction back afterwards (the bogus definition must never
  survive into the rehearsal). This is the test that
  distinguishes "no award due" (zero awards, section completes
  clean) from "evaluation failed" (section raises, run cannot
  complete) — the rerun's all-zero criterion alone cannot tell
  them apart.
- EVALUATION FAILURE, PRE-EXISTING FAIL-SOFT EVENT
  (fourteenth hold review, 2026-12-07 — the new-insert
  rollback case above does NOT cover this): a live event can
  already exist after a fail-soft evaluation warned and skipped
  a definition, and the backfill's duplicate-key path returns
  it without reevaluating. Controlled case, on the scratch
  clone, in a rolled-back transaction: disable the definitions
  validator trigger, insert a definition with an unknown
  `rule_type` (`rule_type = 'bogus'`), record a live event of
  that type with `p_strict = false` (it must WARN and record
  the event with NO award for that definition), then run
  `select public.audit_live_events_strict();` — it MUST report
  the failure (failures = 1, status 'failed' in
  `achievement_live_audit_log`) and RAISE, and Part 2 must
  refuse the seal. Remove the bogus definition, re-run the
  audit — it must PASS (failures = 0) and any award the first
  evaluation missed must now be present as a repaired award.
  Roll the transaction back afterwards (the bogus definition
  must never survive into the rehearsal).
- Re-run the SAME Part 1 (same frozen set, no re-freeze) as a NEW
  run (new run_id). Pass criteria, PER RUN ID (fourth hold
  review, 2026-12-06; per run_id by the sixth, 2026-12-06): the
  rerun's rows in `achievement_backfill_runs` for THAT run_id
  must show `inserted_events = 0` AND `new_awards = 0` in EVERY
  section. `skipped` (already recorded) MAY be nonzero — that is
  the expected idempotency signal, not a failure; do NOT require
  skipped = 0. A new all-zero (inserted/awards) run row under
  the new run_id is the proof, not the absence of rows. The rerun
  must itself FINISH: `finish_backfill_run('<new-run_id>')` must
  succeed and the run_log row must read status 'complete' with 8
  distinct sections (thirteenth hold review, 2026-12-07: the old
  text said 9 — the SQL requires exactly 8 since the
  `spell_cast` section was omitted) — a rerun that cannot
  finish is not a pass (eighth hold review, 2026-12-06).
  The RERUN needs the same writer pause/drain as the first run,
  for its entire write phase: the drain is an OPERATIONAL GATE
  (writers paused, in-flight transactions drained), not a
  property of the runner, and the `pg_stat_activity` snapshot
  is the CHECK that the drain happened, not a