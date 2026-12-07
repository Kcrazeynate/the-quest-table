valuated by the run — the audit is the separate path
  that proves them. The audit is a point-in-time check of
  live-origin events, not proof about future events or about
  skipped keys of other origins.
  - FAULT THAT DEMONSTRATES REPAIR (fifteenth hold review,
    2026-12-07): removing a bogus definition only proves the
    audit now passes — it does not give the audit a legitimate
    missing award to repair. Use a fault in a VALID,
    QUALIFYING definition instead: pick a definition whose
    award a live event qualifies for, make its evaluator
    branch fail in a controlled way DURING live evaluation
    (e.g. a temporary guard that throws for that definition
    only), confirm the live event was recorded and the award
    is ABSENT, then remove the fault WITHOUT removing the
    definition, and run the audit. Assert the exact award is
    absent before the audit and present after it. Run the
    fault injection and the audit in SEPARATE transactions
    (or use a savepoint for the expected error) so the
    expected failure does not roll back the setup. Also run
    the repeat-audit gate case: pass the audit once, inject a
    NEW fault, fail the repeat audit, and assert Part 2
    REFUSES the seal on the older pass alone — the older pass
    must not satisfy the gate after a failed repeat audit.
- ACCEPTANCE (fourteenth hold review, 2026-12-07; THREE
  ARGUMENTS by the fifteenth, 2026-12-07): after the rerun,
  call
  `select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>', '<audit_id>');`
  with the audit id of the LATEST passing audit for the seal.
  It RAISES unless: both runs are 'complete' AND pinned to
  the CURRENT seal; the rerun started after the first run
  completed; each run has EXACTLY the eight expected
  sections (no extras — independently re-established here,
  not inherited from finish_); per-section inserted+skipped
  equals the sealed candidate count; and the rerun inserted
  ZERO and awarded ZERO in every section (the fourteenth-
  hold verifier never read new_awards — zero inserts with
  nonzero awards passed, and that is the NEGATIVE case:
  run it once with zero inserts but a nonzero award count
  and assert the verifier REJECTS it). A rerun that inserted
  or awarded anything was a RECOVERY run — report it as one,
  with the failed run it recovered from, not as the
  idempotency rerun. The named audit must be 'passed' AND
  the latest audit row for the seal. Part 2's DO block
  verifies the SEAL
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
  (fourteenth hold review, 2026-12-07; COMMITTED RESULT and
  VALID-DEFINITION FAULT by the fifteenth, 2026-12-07 — the
  new-insert rollback case above does NOT cover this): a live
  event can already exist after a fail-soft evaluation warned
  and skipped a definition, and the backfill's duplicate-key
  path returns it without reevaluating. Controlled case, on
  the scratch clone, in a rolled-back transaction: use a fault
  in a VALID, QUALIFYING definition (see the Step 3 Part 1c
  repair case — a bogus `rule_type` definition proves the
  audit fails, but it cannot give the audit a legitimate
  missing award to repair, so it does not demonstrate repair).
  Make the definition's evaluator branch fail in a controlled
  way during live evaluation, record a live event of that type
  with `p_strict = false` (it must WARN and record the event
  with NO award for that definition), then run
  `select public.audit_live_events_strict();` — it MUST report
  the failure (failures = 1, status 'failed' in
  `achievement_live_audit_log`) and MUST NOT RAISE: the call
  returns normally and the 'failed' row is COMMITTED (the
  fourteenth-hold text said it raises — that version rolled
  the row and every repair back). Query the log AFTER the
  call returns and assert the row is there; Part 2 must refuse
  the seal on the failed audit. Remove the fault WITHOUT
  removing the definition, re-run the audit — it must PASS
  (failures = 0) and the exact award the first evaluation
  missed must now be present as a repaired award. Roll the
  transaction back afterwards (the fault must never survive
  into the rehearsal).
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
  is the CHECK that the drain happened, not a way to prevent
  new writers — if writers cannot be paused for the rerun
  either, do not run it concurrently with live play. Never sum
  across run_ids,
  and never derive live awards by subtracting section totals
  from cumulative badge totals (Part 2 no longer reports
  cumulative totals at all).

### Step 4 — App smoke (clone-pointed local build, as in Phase B)
- Point a local copy of the app at the clone (Phase B precedent).
- FRESH FIXTURE FOR FIRST-TIME ASSERTIONS (fourth hold review,
  2026-12-06): every first-time badge assertion in this step uses
  a FRESH scratch user, never clone-Nathan. Sign in as the fresh
  scratch user, open the profile: no badges yet. Create a vault
  character: `first_character` appears after reload. Cast a
  cantrip as the seated scratch character: `first_spell` appears
  after reload. (The old step asserted these against
  clone-Nathan, who may already hold them from earlier rehearsal
  runs — a pass there proved nothing.)
- CLONE-NATHAN IS DISPLAY SMOKE ONLY: sign in as clone-Nathan,
  open the profile: earned badges show, unearn