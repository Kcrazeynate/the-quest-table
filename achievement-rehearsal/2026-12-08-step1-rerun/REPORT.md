# Achievement Tracker Wave 1 — Clone Rehearsal Report (2026-12-08 Step 1 rerun)

**Overall verdict: HOLD** — Steps 1, 1b, 2, and 3 all PASS. Step 4 (app smoke) was **NOT RUN**: its prerequisites are unmet (the §1a/§1b app-diff changes are not applied to any app copy, no clone-pointed build exists, and live-browser work is unavailable to this subagent). Production run still needs Nathan's explicit go-ahead after Step 4 completes.

**Scope:** CLONE ONLY (`quest-table-clone`, ref `yenjnwgshqattyxbsnra`). Production was never touched, nothing was deployed, no migration file was edited. Chunk 1 was applied before this run (apply returned `[]`); the backfill file needed no fix (zero `pg_get_functiondef` uses).

**Evidence root:** `~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-step1-rerun/` — `step1/`, `step1b/`, `step2/`, `step3/`, `step4/`. Check logs: `step2/probe-log.jsonl` (419 checks, 64 FAILs — **all 64 annotated SUPERSEDED / PLAN-PREMISE / corrected; zero unannotated FAILs**), `step3/guard-log.jsonl` (74 checks, 2 FAILs — both annotated).

---

## Step 1 — Verifications: PASS

Evidence: `step1/v*.out.json`. All checks passed:

- **Counts (`v01`):** `achievement_definitions` 22 total / 14 active; `achievement_events` 0; `campaign_completion_snapshots` 0; `achievement_tracker_launch` 1 row; `value_source='max_gold_on_hand'` 0 definitions; `reconcile_achievements` 0 functions.
- **Active keys (`v02`):** both_sides_of_the_screen, character_for_every_occasion, first_character, first_review, first_spell, five_star_story, new_tables_new_friends, published_storyteller, questing, seasoned_adventurer, table_regular, the_story_continues, treasure_hunter, welcoming_table.
- **RLS (`v03`):** enabled on `achievement_definitions`, `achievement_events`, `user_achievements`, `achievement_story_activations`, `campaign_invites` (forced: false everywhere).
- **`first_started_at` (`v04`, `v04c`):** all 4 pre-launch campaigns marked, each exactly equal to the §7 coalesce: Couples Campaign `a752cf4c` → completed_at 2026-12-05 03:34:12.612978+00; new test `a3b87b1a` → 2026-12-04 03:04:19.703261+00; The Toll at Hollow Creek `d322193f` → created_at 2026-12-03 15:32:18.913798+00; Dragon of Icespire Peak `be05183e` → 2026-11-23 05:13:00+00. None NULL, none lacking evidence. Launch row (`v09`): id 1, `launched_at` 2026-12-09 02:32:11.179502+00.
- **Validator trigger (`v05`):** `validate_achievement_definition` exists, BEFORE INSERT OR UPDATE on `achievement_definitions`, enabled.
- **Anon SELECT (`v06`):** 42501 permission denied for `achievement_events` — denied, not silently 0 rows (SQL `set local role anon` and PostgREST anon GET both 401/403 with 42501).
- **Effective EXECUTE (`v07`):** `record_achievement_event(uuid,text,uuid,uuid,uuid,jsonb,text,timestamp with time zone,text,boolean)` — exactly ONE overload, authenticated cannot execute; `evaluate_achievements(uuid,boolean)` — one overload, authenticated cannot execute; `achievement_acquire_emitter_lock()` and `achievement_lock_recipients(uuid[])` exist, authenticated cannot execute; `recheck_achievements(integer)` granted to authenticated.
- **Recheck (`v08`):** `recheck_achievements(7)` as signed-in S1 via PostgREST returns `[]` (jsonb array, 200). **Documented discrepancy, not a failure:** the app-diff Step 1 shorthand says "→ true", but the function RETURNS jsonb (newly-awarded `[{key,tier}]` array, per app-diff §1b) and the chunk-1 §6 post-check (line 4333) asserts only the EXECUTE grant. S1 had zero events at that point, so `[]` is correct.
- **Validator scratch rejects (`v12`/`v13`/`v14`/`v14b`, aftermath `v15`/`v15b`):** threshold-only insert raises ("needs tier_steps or tier_step"); UPDATE of `treasure_hunter` to threshold-only raises the same; insert with `value_source='max_gold_on_hand'` plus `value_field='gold_to'` raises ("value_source 'max_gold_on_hand' is retired"); zero scratch rows remain; `treasure_hunter` intact (`tier_step` 500).
- **`campaign_invites.membership_created` exists** (boolean, nullable) (`v10`); **`achievement_story_activations` exists, RLS enabled, no policies** (`v11` — only policies returned were `Definitions read` on definitions and `Own events read` on events).
- **§6 assert (f) installed-body mirror (`v16`/`v17`, verified by line-number scan):** `create_party_campaign` has exactly 1 `update public.characters` (line 105) before the Phase E call `achievement_pre_lock_story_switch_emitters` (line 109); `set_party_active_campaign` has exactly 1 (line 55) before Phase E (line 66).
- **Evaluator award accounting (`v18`, code review of `evaluate_achievements(uuid,boolean)`):** per-definition accumulator `v_def_new` reset each loop iteration, merged into `v_new` only at the end of the guarded block (`v_new := v_new || v_def_new;` just before the exception handler); strict mode raises, non-strict warns and skips; threshold branch reads payload via `achievement_safe_int`, no live balance read. Full evaluator body saved at `step3/evaluate_achievements.txt`.

## Step 1b — Invite-flag gate: PASS

Evidence: `step1b/b*.out.json` + probe log.

- CHECK constraint `campaign_invites_membership_created_state` exists (`b01`).
- Policies on `campaign_invites` (`b02`): only one SELECT policy, "Own invites read" (`from_user_id = auth.uid() OR to_user_id = auth.uid()`); no INSERT/UPDATE/DELETE, no FOR ALL. RLS enabled (`b03`).
- Flag-write probes as S4 (invitee) via PostgREST on pending invite INV4 (`bf7f686b-2339-4122-a3c9-1f4413339da0`, S1→S4 to campaign A): direct UPDATE `membership_created=true` → 200 with `[]` (RLS-filtered 0 rows, no error — explicitly a pass per plan), row unchanged; direct UPDATE `status='accepted'` → same, row unchanged; direct INSERT with `membership_created=true` → 403 42501, no row created (count stayed 1). Row stayed pending + NULL; zero `invite_accepted` events.

## Step 2 — Probes 1–12: PASS (with documented deviations)

Fixtures: scratch users S1–S10 (clone only, password `CloneTest123!`, emails `scratchN-ach@example.com`), fresh parties/campaigns/quests/characters, real signed-in PostgREST sessions; probe 11 via direct SQL sessions with `set role authenticated` + `request.jwt.claims` (the one permitted exception). Full per-check record in `step2/probe-log.jsonl`.

- **Probes 1–2:** vault character → 1 `character_created` event + `first_character` tier 1 immediately; cantrip → 1 `spell_cast` event + `first_spell` tier 1 immediately. (`bring_vault_character` returns 204 void, not 200 — driver accepts 200/204.)
- **Probe 3:** quest Done → exactly 1 `quest_done` event per campaign member (6 members); campaign auto-completed; 1 `campaign_completed` event per member with `role` and `member_count` 6 in payload; snapshot row exists.
- **Probe 5:** duplicate cantrips → 2 new `spell_cast` events with distinct `change:<id>` keys, still exactly 1 `first_spell` award; re-complete after reopen → zero new `quest_done` events; party-only joiner after completion → zero new events.
- **Probe 4 (gold):** sub-tier increases DO emit a `gold_gained` event; only the tier is gated at 500. C1 sequence: events `0→499`, `499→500`, `500→1200`, `100→10000`, `10000→10500`; NO event for the spend `1200→100`; tiers exactly 500..10000. Two chars at 300 each (fresh S9) → no award (richest character, not the sum). Repeat `100→500→100→500` → two events with distinct keys, one tier-500 award. Dismissed-character cases (4a/4d): dismissed gold changes emit NO event; un-dismiss emits exactly ONE eligibility event; single PATCH `{dismissed:false, gold:600}` → exactly ONE event, `gold_from` 400, `gold_to` 600, `snapshot:true`; NPC-exit (`player` → `scratch3` while dismissed) → NO event until un-dismiss. **4b (recheck strictly event-only):** trigger disabled → PATCH gold 600, zero events; trigger re-enabled; `recheck_achievements` → NO award; live PATCH 600→700 → exactly 1 event, tier 500. **4c:** L5 + 600gp → `level_changed` + `gold_gained` + `seasoned_adventurer` tier 5 + `treasure_hunter` 500; L12 + 600gp → `seasoned_adventurer` tiers 5 AND 10 at creation.
- **Probe 6 (companion safety):** recruiting companion Bram (`player npc_fighter`, `user_id` NULL) → zero events with the companion's `character_id`.
- **Probe 7 (denied actions):** direct INSERTs as S1 into `achievement_events` / `user_achievements` / `character_changes` → 403 42501; anon SELECT `achievement_events` → 401 42501; S1 SELECT shows only own rows (19, all `user_id`=S1); 7-arg `record_achievement_event` and `evaluate_achievements` → 403 42501.
- **Probe 8 (five-star):** story shared → `published_storyteller` tier 1 (bonus observation: sharing awards it); rating 4 → `review_submitted` +1, `rating_received` 0; changed to 5 → exactly 1 `rating_received`, `five_star_story` tier 1.
- **Probe 9 (invites):** 9a accept as non-member → flag TRUE, exactly 1 `invite_accepted` event, `welcoming_table` for inviter; 9d join-by-code then accept → flag FALSE, no event; 9e orphan campaign (no party) accept → flag FALSE, no event; 9f direct UPDATEs/INSERT by invitee → row unchanged, no event; accept → flag TRUE; decline → flag FALSE.
- **Probe 10 (story continues):** 10a end-and-start → `story_started` predecessor payload, overlap 4, `the_story_continues` tier 1 for all 4 members; 10b resume → NO new `story_started` (designed behaviour); 10c predecessor mutation → payload includes leaver S8, excludes joiner S5, overlap 3; 10d pre-launch ambiguous campaign → `story_started` with predecessor NULL, overlap 0, resume emits nothing; 10e/10f/10g activation-then-copy / no-source → activation row source/author NULL, roster events only.
- **Probe 11 (forced orderings):** 11a/11b two quest completions → exactly 2 `quest_done` per member, exactly 1 nested `campaign_completed` set, no deadlock; 11c overlapping recipients → no deadlock; 11d reciprocal 5-star ratings → both `rating_received` +1, both hold `five_star_story`; 11e end-and-switch (two parties) → each predecessor +1 per member, each new campaign +1 per roster member, no author event; 11f quest auto-complete vs end-and-switch → correct split; 11g/11h quest/manual-completion vs switch, both RPCs, both orderings → exactly ONE event set in every run, `completed_at` stable; 11i spell-vs-switch (slot/cantrip/ritual × both switch RPCs) → exactly ONE log row + ONE event per run, payload `campaign_id` matches; 11j cast-vs-move → move-wins raises atomically (`character just moved; reload and try again`, no log row, no event), cast-wins commits first; 11k stat-update vs switch → exactly ONE `gold_gained` event per run with write-time `campaign_id`/`party_id`.
- **Probe 12 (recheck-only):** trigger disabled → quest Done, NO `quest_done` event; trigger re-enabled; `recheck_achievements(7)` → `[]`; still NO event. Recheck cannot invent the event.

### Documented deviations (all in the log; none is a product failure)

1. **9c setup-state limit:** `join_party` adds a code-joiner to the ACTIVE unfinished campaign's `campaign_members`, so a party member who is not a campaign member of the active campaign is not reachable through supported RPCs alone. Redo verified the guard itself (diagnostically removed S3's `campaign_members(A)` row, then real send + accept → flag FALSE, no event, S3 re-added). The setup-state limitation is a deviation from the plan's literal fixture path.
2. **4 / 4b driver-measurement redos:** first runs used non-DM PATCHes (rejected by the `characters_block_stat_change` guard — only the DM can change stats/gold) and the wrong trigger name (`trg_achievement_character_stats` is the FUNCTION; the trigger is `achievements_character_stats`); the first 4b recheck PASS was vacuous (gold never reached 600). All re-proven in redos; original FAILs annotated SUPERSEDED.
3. **10g/10i copy-path failure + 10i premise limit:** first runs failed because `copy_shared_story` requires `is_campaign_owner`, which reads `campaign_members` for a `role='owner'` row — diagnostic-inserted campaigns I2/J2 lacked it. Redo with owner rows passed. **10i premise limit (PLAN-PREMISE):** a second copy into one campaign is correctly rejected with 23505 `stories_one_snapshot_per_campaign_idx` (partial unique index on `stories (campaign_id) WHERE source_story_id IS NOT NULL`) — two copy rows for one campaign are unbuildable via RPC AND via direct SQL, so the ambiguity the trigger guards against cannot arise; the no-author-event outcome was still verified with the single copy present.
4. **11g/11h set-path resume correction:** the plan's "B/C's story_started roster events" wording is inconsistent with probe 10b for the `set_party_active_campaign` path — switching to a SAVED campaign is a RESUME and emits NO new `story_started` (+0); only the `create_party_campaign` path emits +1. Verified by reading the `set_party_active_campaign` body. First-run set-path FAILs annotated SUPERSEDED; re-run with the corrected expectation passed all 16 checks.
5. **10e driver-measurement corrections:** `p10e-actrow` used the wrong column name (`starter_id` vs the real `starter_user_id`); `p10e-noauthor` counted S1's 2 legitimate roster events as author events. Both corrected and re-verified; FAILs annotated SUPERSEDED.
6. **11d setup rewrite:** S1 as DM cannot rate (`can_rate_story` excludes the DM); rewritten with two fresh stories and plain-player raters. Original FAILs annotated SUPERSEDED.

## Step 3 — Backfill: PASS

Evidence: `step3/` (DDL extracts, freeze, Part 0 previews, guard log, run logs, Part 2 report).

### DDL, freeze, preview

- Backfill functions/tables did not exist on the clone; DDL-only extracts applied cleanly (`step3/backfill-ddl-staging.sql` lines 420–619, `step3/backfill-ddl-functions.sql` lines 1279–2075). All 7 functions and 7 tables verified present.
- **Freeze (Part 0a):** seal id 1, `candidates_hash` `1982f0853c80cb9adae04778f869902e`, `candidate_count` **168**, frozen_at 2026-12-09 **03:15:02.448588+00 UTC** (see re-seal note below). Per-section sealed counts: character_created 32, gold_snapshot 13, invite_accepted 3, level_snapshot 3, rating_received 3, review_submitted 3, story_published 9, table_joined 102. Re-freeze: seal unchanged — zero changes.
- **Preview (Part 0):** skip_dismissed_characters 0; skip_companion_characters 1 (Bram); skip_self_invites 0; skip_self_starts 3; skip_invites_no_membership 3; skip_copies_no_campaign 1; skip_copies_never_started 0; skip_copies_prelaunch_ambiguous 1; skip_copies_starter_not_member 0; not_backfilled_quests_done 27; not_backfilled_campaigns_completed 48; gold_below_500_no_snapshot 19; level_below_5_no_snapshot 29; already_recorded — character_created 25/32, invite_accepted 3/3, rating_received 3/3, review_submitted 3/3, story_published 7/9, table_joined 98/102.
- **Nathan's 7 candidates** (`step3/nathan-cand.out.json`): 4× character_created (Ranger L1 gold 22, Druid L1 gold 15, Monk L5 gold 86, Rogue L2 gold 414), 1× level_snapshot (Monk level_to 5), 1× story_published, 1× table_joined. Max gold 414 → no gold_snapshot candidate, no `treasure_hunter`. Matches the plan's expected awards exactly.

### Seal-guard proofs: ALL PASS (log `step3/guard-log.jsonl`)

No-open-run raises; stale/unknown run id raises; hash tamper raises; duplicate run id raises; second running run raises (including the unique index `achievement_backfill_run_log_one_running`); re-seal after run open raises; same section twice raises 23505; whole-set tamper raises; section-seal-only tamper raises; run-failed serialization raises after the holder marks the run failed; finish with unexpected/missing section raises; Part 2 without seal raises. Sacrificial guard runs (all 'failed', zero sections except the hand-built G11 rows): Ra, Rb, Rf, Rg, Rh, Ri, Rj, Rd-redo.

- **Stale-run cleanup (recorded, not hidden):** the G6 re-seal proof moved the seal's `frozen_at` from 03:13:21.410483+00 to 03:15:02.448588+00, leaving two failed runs (Ra `294015ce-...`, Rb `26448bd0-...`) pinned to the superseded seal; Part 2's run-pinning check covers ALL rows with no status filter, so it refused on them and masked the audit-gate check in the first gate attempt. Ra and Rb were DELETED from `achievement_backfill_run_log` after verifying both had 0 section rows (consumed nothing; guard evidence preserved in `guard-log.jsonl`). Rationale: the re-seal proof necessarily leaves failed runs pinned to a superseded seal, and in production there is no re-seal, so no stale failed runs exist. The other sacrificial failed runs are pinned to the CURRENT seal and do not block Part 2.

### Strict-vs-live evaluation-failure test: PASS with adaptation

**Plan-premise limit:** the literal 'bogus rule_type' is unbuildable — `rule_type`, `state_rule`, and `value_source` are all CHECK-constrained (evidence `step3/checks.out.json`); inserting `rule_type='bogus'` raised 23514 even with the validator trigger disabled. Fault used instead: a VALID `threshold` definition (`bogus_test_def`, event_type `character_created`, `value_field='gold'`, `tier_step=0`) — evaluation throws division by zero. Same strict-vs-live distinction. (a) strict → RAISED naming the definition; (b) non-strict → `OK []` (warned, skipped); (c) `run_backfill_section` in strict mode → RAISED, 0 rows, run still 'running' in-txn. All rolled back; bogus def count 0, validator trigger back to `O`, zero bogus awards.

### Writer pause + attestation (hard gate — see §Report evidence below)

- Drain check before the first run: zero in-flight writers.
- Attestation row `2e8476f5-2d3d-47ec-9b07-4b6411c2f866`, scope `wave1-backfill`, started 2026-12-09 03:17:18.102056+00, **ended 2026-12-09 03:19:58.679155+00** (set only after the final passing audit).

### First run: COMPLETE

- **Run id `d01d3b0a-c55e-40a1-a266-72223bfd2062`**, opened 2026-12-09 03:17:18.672094+00 UTC, finished `complete` 2026-12-09 03:17:28.471112+00 UTC. Evidence `step3/run1/`.
- Per-section (inserted + skipped = sealed count ✓ for all 8):

| Section | Inserted | New awards | Skipped | Sealed |
|---|---|---|---|---|
| character_created | 7 | 4 | 25 | 32 |
| level_snapshot | 3 | 1 | 0 | 3 |
| gold_snapshot | 13 | 0 | 0 | 13 |
| story_published | 2 | 2 | 7 | 9 |
| table_joined | 4 | 0 | 98 | 102 |
| invite_accepted | 0 | 0 | 3 | 3 |
| review_submitted | 0 | 0 | 3 | 3 |
| rating_received | 0 | 0 | 3 | 3 |

Total new awards: **7**.

- **Nathan's awards after the run** (`step3/run1/nathan-awards.out.json`): `first_character` tier 1, `character_for_every_occasion` tier 3, `seasoned_adventurer` tier 5, `published_storyteller` tier 1 — earned 2026-12-09 03:17:22–24 UTC. **Tier 3 for `character_for_every_occasion` is correct:** the definition's `tier_steps=[3]` (count_distinct on `class`); Nathan has 4 distinct classes ≥ 3. NO `treasure_hunter`, NO `questing`/`both_sides`/`the_story_continues`/`table_regular`, NO `a_story_worth_playing`, NO `welcoming_table` — as expected. (Nathan also holds older non-Wave-1 keys from clone history: `campaign_completed`, `campaign_created`, `campaign_dm`, `campaign_hosted`, `friends`, `played_with_friend`, all earned 2026-12-05.)
- Other new awards this run: `3872e26d-...` first_character; `91918c14-...` first_character + published_storyteller (the fake clone users from the refresh).

### Part 1c repair case: PASS (script `/tmp/bf_repair.py`, log probe `p1c-repair`)

- Fault: evaluator replaced (committed) with a guard raising for `first_character` only. S10 created a character live while the fault was active → event `74c4d74d-bd56-4e66-8c75-c21c35646ed7` recorded, award ABSENT (fail-soft).
- Audit returned normally (no raise): `evaluated=539, repaired_awards=0, failures=26`; committed 'failed' row `fe1805d5-754d-4a8b-8784-2543b93f46b0`, first_failure naming `first_character`. **Corrected expectation:** failures=26, not 1 — the fault fails EVERY live `character_created` event in strict mode (verified: 26 live `character_created` events); 539 + 26 = 565.
- Fault removed (installed body byte-identical to saved original); strict evaluation of S1's already-awarded C1 event → `[]`, no raise.
- Repeat audit PASSED (`evaluated=565, repaired_awards=1, failures=0`), audit id `85157d4b-09c1-417b-91c2-fb61cd541aaf`; S10 now holds `first_character` tier 1. Audit ids in `step3/repair-audit-ids.txt`.

### Repeat-audit gate case: PASS after redo (scripts `/tmp/bf_gate.py`, `/tmp/bf_gate2.py`, log probes `p1c-gate`, `p1c-gate-redo`)

- First attempt: new fault (`five_star_story` guard); repeat audit FAILED (failures=3, row `0f68ec31-743b-43db-b4fd-931d9c949ce1`); but Part 2 raised on the stale-run pinning issue (see cleanup above) before reaching the audit gate. First refusal-check entry annotated SUPERSEDED.
- Redo: fault re-injected → repeat audit FAILED → Part 2 verification DO block raised on the audit gate itself ("the latest live-events strict audit for this seal is failed (audit 70293605-9c37-4394-809f-b2759d2b825b, 3 failures, first: run the audit again after fixing the cause) — an older pass does not satisfy the gate") → fault removed → re-audit PASSED (failures=0), latest audit `45b554ed-f7c6-46d9-aad1-51cd6e1e9463`. The audit-gate refusal is now proven directly, not just via the stale-run mask.

### Idempotency rerun: COMPLETE, all zero

- **Rerun id `76239e20-40f9-4bd5-9820-adee21516c51`**, same seal (no re-freeze), same writer pause. Started 2026-12-09 03:19:42.590898+00, finished `complete` 03:19:49.810335+00. Evidence `step3/run2/`.
- Every section: **inserted 0, new awards 0**, skipped = sealed counts (32/13/3/3/3/3/9/102).

### Final audit: PASS

- **Audit id `f5c56ea3-b90b-4883-87ae-630bad29c01d`**, audited_at 2026-12-09 03:19:54.360477+00 (after first run completed 03:17:28). `evaluated=565, repaired_awards=0, failures=0`, status `passed`. Live-event scope at audit: count 565, newest live event `74c4d74d-bd56-4e66-8c75-c21c35646ed7` at 2026-12-09 03:18:14.233228+00 (S10's repair-case event). Live counts now: 565 events, newest unchanged. Evidence `step3/final-audit*.out.json`.

### Acceptance: PASS (both cases)

- **Negative case first:** in a rolled-back transaction, the rerun's `character_created` row was set to `new_awards=1` with zero inserts; `verify_backfill_acceptance` RAISED: "acceptance: rerun section character_created inserted 0 + new awards 1 + skipped 32 (expected inserted 0 + awards 0 + skipped 32 = sealed count). This rerun did work — it was a RECOVERY run, not an idempotency rerun". Tamper rolled back (new_awards back to 0). Evidence `step3/accept-neg*.out.json`.
- **Positive case:** `verify_backfill_acceptance('d01d3b0a-c55e-40a1-a266-72223bfd2062', '76239e20-40f9-4bd5-9820-adee21516c51', 'f5c56ea3-b90b-4883-87ae-630bad29c01d')` returned void, no raise. Evidence `step3/accept-pos.out.json`.

### Part 2 report: PASS

- Whole Part 2 script (file lines 2173–2430) run as ONE REPEATABLE READ transaction with the three real ids substituted (each placeholder appeared twice — in the placeholder check and in the call; all 6 occurrences replaced). The verification DO block passed, including acceptance inside the same snapshot. Evidence `step3/part2-run.sql`, `step3/part2.out.json`, `step3/part2/r0–r7.{sql,out.json}`.
- Seal matches table (hash `1982f085…`, count 168, `seal_matches_table: true`); audit `f5c56ea3` passed with scope as above; attestation covers the span; all runs pinned to the current seal (hash/count/frozen_at all match).
- Backfill-origin events: character_created 7, gold_gained 13, level_changed 3, story_published 2, table_joined 4. Live totals: campaign_completed 120, character_created 26, gold_gained 21, invite_accepted 3, level_changed 2, quest_done 58, rating_received 3, review_submitted 3, spell_cast 13, story_published 7, story_started 210, table_joined 99 (8 users live, 9 for story_started/table_joined).

## Step 4 — App smoke: NOT RUN (blocked)

**No failing check — the step could not start.** Three prerequisites are unmet, verified statically this session (evidence `step4/static-checks.json`):

1. **The §1a/§1b app-diff changes are not applied to any app copy.** Local `~/workspace/dnd-hub/app.js`: no `recheck_achievements`, no `window.db =`, no `refreshProfileScorecard`, no `clearRenderedScorecard`, no `goodScorecardAuth`. `noteAchievements()` (line 4424) is still only `await db.rpc("check_achievements")` in a try/catch. `initDb()` (line 4706–4714) does not set `window.db = db`, so the plan's console-handle assertion `typeof window.db === "object"` would FAIL. Applying the diff is an app code change that needs Nathan's explicit go-ahead under standing rules; this rehearsal task authorizes clone-DB work only.
2. **No clone-pointed build exists.** `config.js` points at production (`https://lstaouwvgalwceswnwvi.supabase.co`), not the clone (`yenjnwgshqattyxbsnra`).
3. **Live-browser work is unavailable to this subagent.** Step 4's cases (console snippets, delayed RPCs, account switches mid-load, DOM assertions) all require a live browser session.

**One static check that does pass:** no `reconcile_achievements` call exists anywhere in the app.

**Exact conditions for the parent to arrange Step 4:** (a) Nathan approves applying the app-diff §1a/§1b changes to a local app copy (wording, `recheck_achievements()` calls, `window.db` exposure, `refreshProfileScorecard` guards, `clearRenderedScorecard()` on the auth listener); (b) that copy is pointed at the clone (config URL `https://yenjnwgshqattyxbsnra.supabase.co`, anon key from the clone) and served locally; (c) a browser-capable agent runs the plan's Step 4 cases — fresh scratch user first-time badges, clone-Nathan display-only, the five recheck/refetch cases (legacy-only / replay-only / both / neither / one-success-one-error), stale profile, stale session (account switch, sign-out mid-load, token refresh, same-account fresh sign-in, each separately), delayed refetch at both fetches with split expectations (token refresh preserves the good render; switch/sign-out clears via `clearRenderedScorecard()`), preserve-first-render (both branches), render-first + fire-and-forget, and the §6k1 thenable-consumption + independent dispatch tests. A recheck award in the clone-pointed app is expected behaviour.

## Cleanup: NOT DONE (pending)

Fixture rows were **not** deleted. The scratch users S1–S10, their parties/campaigns/quests/characters, and their events/awards remain on the clone, because Step 4 is still outstanding and the parent may reuse them (tokens in `/tmp/scratch_tokens.json`, `/tmp/scratch10_token.txt`; fixture IDs in `/tmp/probe_state.json`). The backfill's staging tables, seal, run logs, and audit logs are the rehearsal's audit trail and must NOT be deleted as part of fixture cleanup; only the scratch-user fixture rows and their events/awards should go, after Step 4.

## Pause evidence (sixteenth hold review — the report is the pause evidence)

- **Attestation:** id `2e8476f5-2d3d-47ec-9b07-4b6411c2f866`, scope `wave1-backfill`, started_at 2026-12-09 03:17:18.102056+00, ended_at 2026-12-09 03:19:58.679155+00, note "writers paused before Part 1". Covers [first run started_at 03:17:18.672094+00, final audit audited_at 03:19:54.360477+00]. Evidence `step3/attest.out.json`, `step3/attest-end.out.json`, `step3/part2/r2.out.json`.
- **Audit scope:** id `f5c56ea3-b90b-4883-87ae-630bad29c01d`, audited_at 2026-12-09 03:19:54.360477+00, `live_event_count` 565, newest live event `74c4d74d-bd56-4e66-8c75-c21c35646ed7` at 2026-12-09 03:18:14.233228+00. Live counts now: 565 events, newest unchanged.
- **Acceptance ids:** first run `d01d3b0a-c55e-40a1-a266-72223bfd2062`, rerun `76239e20-40f9-4bd5-9820-adee21516c51`, audit `f5c56ea3-b90b-4883-87ae-630bad29c01d`.

## Files changed

- No migration files edited. No app files edited. No production touched.
- New evidence under `~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-step1-rerun/` only (this report, `step3/run2/`, `step3/final-audit*.out.json`, `step3/attest-end.out.json`, `step3/accept-neg*.out.json`, `step3/accept-pos.out.json`, `step3/part2-run.sql`, `step3/part2.out.json`, `step3/part2/r0–r7.*`, `step4/static-checks.json`).
- Failed audit rows on record (do NOT use for acceptance): `fe1805d5-754d-4a8b-8784-2543b93f46b0` (repair case), `0f68ec31-743b-43db-b4fd-931d9c949ce1` (gate case, first attempt), `70293605-9c37-4394-809f-b2759d2b825b` (gate redo, fault present).
