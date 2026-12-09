# Achievement Tracker Wave 1 — PRODUCTION Run Report (2026-12-08)

Nathan's go-ahead: 2026-12-08 ~23:43 PT ("Go"), after clone rehearsal Steps 0–4 all PASS.
Production: lstaouwvgalwceswnwvi. SQL ran via a production Management-API helper
(prod_mgmt.py in this dir, custom.supabase-cli token, file-based like the clone helper).
Evidence: step1/, step1b/, step3/, final/ in this dir.

## Step 1 — chunk 1: PASS
- Pre-state: 0 wave-1 tables, 4 campaigns, 12 existing awards, 0 invites, 6 characters.
- Apply returned []; post-state proves it (an in-file §6 post-check failure would have rolled back, as on the clone's first attempt).
- v01: 22 definitions / 14 active; events 0; snapshots 0; launch 1 row (2026-12-09 07:44:15 UTC); value_source='max_gold_on_hand' 0; reconcile_achievements 0 functions.
- v02: active keys exactly the clone's 14.
- v03: RLS enabled (not forced) on achievement_definitions, achievement_events, user_achievements, achievement_story_activations, campaign_invites.
- v04: first_started_at for all 4 campaigns, values identical to the clone's (Couples 2026-12-05 03:34:12.612978+00, new test 2026-12-04 03:04:19.703261+00, Toll = created_at, Dragon 2026-11-23 05:13:00+00).
- v05: validate_achievement_definition trigger present, BEFORE INSERT OR UPDATE, enabled.
- v06: anon SELECT achievement_events -> 42501 permission denied.
- v07: exactly one overload each; authenticated EXECUTE only on recheck_achievements; record_achievement_event / evaluate_achievements / emitter-lock / lock-recipients not executable by authenticated or anon.
- v10/v11: campaign_invites.membership_created boolean nullable; only policies are "Definitions read" (definitions) and "Own events read" (events), both SELECT.
- Validator scratch rejects (wrapped, zero residue): threshold-only insert rejected, treasure_hunter threshold-only update rejected, retired max_gold_on_hand insert rejected; 0 scratch rows; treasure_hunter tier_step still 500.
- §6 assert (f): create_party_campaign has exactly 1 `update public.characters` (line 105) before the Phase E call (109); set_party_active_campaign exactly 1 (55) before Phase E (66) — identical to clone.

## Step 1b — invite-flag gate: PASS
- CHECK campaign_invites_membership_created_state present; campaign_invites policies: only "Own invites read" SELECT; RLS enabled; no write / FOR ALL policies.
- Flag-write probes NOT run on production: they need a pending-invite fixture and production has 0 invites; not creating fixture data in production. Clone Step 1b probes passed and the production policy/constraint state is identical.

## Step 2 — probes: SKIPPED on production (by design)
Disposable-fixture probes would pollute real data. Clone Step 2 passed all 419 checks. No production fixtures were created.

## Step 3 — backfill: PASS
- DDL extracts (the clone-proven files) applied: 5 backfill tables, 6 functions.
- Freeze: seal id 1, frozen_at 2026-12-09 07:45:35.417235+00, hash af1573110910cf4022fa0a17c51269b8, candidate_count 14 (character_created 6, level_snapshot 1, story_published 2, table_joined 5; gold/invite/review/rating sections 0 — max gold 414 < 500, 0 invites).
- Part 0 preview: seal + per-section hashes/counts all match; skips: self_starts 2, copies_no_campaign 1, copies_prelaunch_ambiguous 1, not_backfilled_quests_done 5, not_backfilled_campaigns_completed 1, gold_below_500 6, level_below_5 5, already_recorded none.
- Drain check before Part 1: zero in-flight writers. Attestation f101686d-4ebe-45a3-99cf-1f0f957640de, started 07:46:10.577529+00, ended 07:46:57.263634+00, covers [run 1 start, final audit].
- Run 1 (4c3f5ed1-87b7-459c-98e4-1f0909d72f70) COMPLETE: inserted 14 events (= sealed 14), 7 new awards (character_created 6 ins / 4 awards, level_snapshot 1/1, story_published 2/2, table_joined 5/0, others 0/0).
- Nathan's awards after run 1 — exactly as expected: first_character t1, character_for_every_occasion t3, seasoned_adventurer t5, published_storyteller t1 (all 2026-12-09 07:46 UTC). NO treasure_hunter, NO questing / both_sides_of_the_screen / the_story_continues / table_regular, NO a_story_worth_playing, NO welcoming_table. Angela +first_character t1; Rick +first_character t1, +published_storyteller t1. Total awards now 19 (was 12).
- Audit 1 (e76a9a83-06d1-43bb-8007-421a2040c900): passed, evaluated 0 live events (all 14 events are backfill-origin), repaired 0, failures 0.
- Idempotency rerun (f246ce87-d34b-43de-b0ec-411b2e34833f) COMPLETE: every section inserted 0, new awards 0, skipped = sealed counts (6/0/0/1/0/0/2/5).
- Final audit (6cc2385f-8746-4e04-b6ec-422dfd5e931d): passed, failures 0.
- Acceptance: negative case raised correctly (tampered rerun row in a rolled-back txn — "This rerun did work — it was a RECOVERY run"); positive verify_backfill_acceptance(run1, rerun, final audit) returned void.
- Part 2 report ran as ONE REPEATABLE READ transaction with the real ids (each id exactly twice in the script, no placeholders left): verification DO block passed; backfill-origin events character_created 6 (3 users), level_changed 1, story_published 2 (2 users), table_joined 5 (3 users) = 14.
- No fault-injection tests (repair/gate cases) were run on production — those were clone-only by design.

## App deploy — v354: PASS
- app-diff §1a/§1b applied to production app.js by transplanting exactly the 10 achievement hunks from the Step 4-proven clone copy onto the current v353 file (v350–v353 changes untouched — verified: the patched file differs from the clone copy ONLY in the v350–v353 regions, and from v353 ONLY in the 10 achievement hunks). node --check OK.
- Deploy note: the first upload_hub.py run was killed by a runtime restart mid-run, AFTER app.js / index.html / version-log.md had landed in the repo (git blob shas verified identical to local for all three). Pages build 1447051470 then served v354 at 2026-12-09 08:03:29 UTC.
- Live verification: index serves app.js?v=354 / styles.css?v=223; live app.js md5 234b50be5f7e7184db8ca26688988c26 = local, 1,054,641 bytes; markers in live app.js: recheck_achievements 2, refreshProfileScorecard 7, clearRenderedScorecard 5, window.db = db 2, goodScorecardAuth 4, reconcile_achievements 0.
- version-log.md has the v354 entry at top (live copy verified).

## Final verification: PASS
- Definitions 22 / 14 active; events 14 (all backfill origin; live events start accruing from app use after launch); total awards 19; snapshots 0.
- Nathan's scorecard via get_profile_scorecard (as authenticated Nathan, rolled-back txn): display_name Kcrazeynate, achievements list = exactly his 10 earned badges (6 legacy + first_character t1, character_for_every_occasion t3, seasoned_adventurer t5, published_storyteller t1). No unearned keys in the payload — earned-only, unearned hidden.
- Still owed: Nathan's phone check — open his profile on the live site and confirm the four new badges show.

## Overall: PASS — Wave 1 is live on production.
