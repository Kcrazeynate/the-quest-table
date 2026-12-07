 key; `welcoming_table` never reads it. (e) Strict
   mode's completion claim is NARROWED and a Part 1c live-event
   strict audit (`audit_live_events_strict()`) is the separate
   path for pre-existing events, with a Part 2 gate requiring
   a passing audit for the seal; a new acceptance function
   (`verify_backfill_acceptance(first, rerun)`) is the
   named-run check Part 2's seal verification is not. (f) The
   `db.rpc()` itself must expose `.catch()` requirement is
   REMOVED — the implementation relies on `Promise.resolve()`
   consumption, tested by §6k1. (g) Timeout wording corrected:
   `lock_timeout` gives 55P03; a `statement_timeout` expiry is
   57014. The duplicate strict-evaluation probe bullet is
   consolidated into one, plus a pre-existing fail-soft event
   audit case. Lock order: the capture-and-diff gate (Step 0b,
   including downstream triggers and guards) and the separate
   writer pause/drain for the whole Part 1 write phase are
   retained; the `pg_stat_activity` query is the check after
   the pause, not the pause itself. Activation audit: the sole
   copy row in `achievement_story_activations` is an audit
   observation, not proof the initiator selected that source —
   that is why no author event is emitted from either path.
6v. **Thirteenth hold review fixes (2026-12-07).** (a)
   `fireAchievementRpc()` now consumes each result with
   `Promise.resolve(makeRpc()).catch(...)` inside its own try:
   a `.then()`-only return can no longer silently skip its RPC,
   and a synchronous throw still cannot suppress the second
   call; Step 4 smoke proves both requests EXECUTE (then-only
   stub + sync-throw stub), not just that `db.rpc()` was called
   twice. (b) Step 0b no longer asks deployed bodies to prove a
   post-migration property: mirror-before-Phase-E is checked in
   the PROPOSED replacements at Step 0b and in the INSTALLED
   bodies after apply (§6 assert (f), Step 1); the move guards
   and downstream triggers are inspected as part of the diff
   comparison. (c) Step 3 is one sequence (freeze → preview and
   review → pause and drain → first run → verified report →
   new run ID against the same seal → verified rerun report);
   the two-open-runs test is replaced by a stale/unknown-ID
   rejection test, and the rerun criterion is 8 sections, not
   9. (d) Backfill evaluation is strict (`p_strict = true`):
   an evaluation failure raises and aborts the section, so a
   clean completion proves evaluation succeeded; live gameplay
   keeps fail-soft. A controlled failure test distinguishes
   "no award due" from "evaluation failed". (e)
   `clearRenderedScorecard()` now clears name, bio, invite
   controls, and the viewed-profile selection too, and Step 4
   smoke checks them; the marker assertion is reconciled
   (a rejected response must not CHANGE the markers, not
   equal the current generation). (f) Probes tightened:
   identity-specific duplicate expectations, isolated
   first-award fixtures, lock timeout (55P03) as a failed probe
   to diagnose, never proof of deadlock. (g) Design backfill
   table: First Spell now "No — earns from launch day".
6s. **Tenth hold review fixes (2026-12-07).** (a) Manual
   completion is party-first: chunk 1 rewrites
   `set_campaign_complete` verbatim from
   `phase4-parties.sql` (§5e) plus a party `FOR UPDATE`
   before the `completed_at` UPDATE; the auto-complete path
   was already party-first (`set_quest_status` locks party,
   then campaign, then quest) and the switch end flow was
   already phase-R locked — both are now asserted in §6
   instead of assumed. A direct privileged/SQL-editor
   `completed_at` UPDATE is not a supported app path. (b)
   Spell RPCs lock the campaign before the character: chunk
   1 rewrites `spend_spell_slot` + `log_cantrip_cast` +
   `log_ritual_cast` verbatim from
   `table-model-phase-b.sql` (§5f) plus a campaign `FOR
   UPDATE` between the party lock and the character lock;
   the trigger's chain-helper call is a re-entrant no-op on
   those paths and a backstop for other writers. (c) The
   chain helper rechecks the campaign's party
   unconditionally (null -> party included) and fails closed
   on a missing campaign row; §6 asserts both. (d) Step 0b
   now captures and diffs all SEVEN rewritten RPC bodies,
   and also captures `set_quest_status` +
   `maybe_auto_complete_campaign` read-only (derivation
   source for the switch-wins expectation, not rewritten).
   (e) Probe 11 gains a manual-completion vs
   end-and-switch contention probe, and the same-party
   switch-wins expectation is derived from the deployed
   `set_quest_status()` guards. (f) The Step 4 delayed-refetch
   'previous render remains visible' line is qualified
   token-refresh-only. (g) Backfill operator notes keep
   event totals and award totals distinct: `origin =
   'live'` counts live events, not live awards.
6e. **Overloads.** `record_achievement_event()` has defaults, so it
   is callable with fewer than 9 arguments, and an earlier draft
   may have left a shorter overload behind. The migration revokes
   EXECUTE on EVERY overload (a `pg_proc` loop, not one signature)
   and the post-check asserts no overload is executable by
   `authenticated`. Same for `evaluate_achievements()`.
   `reconcile_achievements()` must not exist at all — the post-check
   raises if any function by that name is found.
7. **Legacy paths NOT covered** (flagged, not fixed in wave 1):
   - `join_campaign()` in `app.js` / `join_campaign` RPC inserts
     `campaign_members` directly without a `party_members` row, so
     no `table_joined` event fires. Grep shows no live app call site
     (pre-table-model bootstrap code); confirm dead before relying on it.
   - `createCampaign()` in `app.js` inserts into `campaigns`
     directly (pre-table-model). Under Phase B guards this should
     already fail; if it ever succeeds, no `story_started` event
     fires because `parties.active_campaign_id` is never set.
8. **Assumptions, resolved 2026-12-06:**
   - **A1** `character_for_every_occasion` = 3 distinct classes
     (backfill expectation: Nathan earns it with 4 classes).
   - **A2** Treasure tier cap 10,000 GP (20 tiers), stated in the
     popup text.
   - **A3/A4** Live `story_continues` / `table_regular` / `both_sides`
     use snapshots captured at the action, not current membership:
     the completion snapshot is written at completion time and the
     start snapshot at start time; a resume emits no event. Backfill
     writes NO completion snapshots and NO `campaign_completed` /
     `quest_done` events at all (second hold review, 2026-12-06):
     current members, current roles, and current member counts
     cannot prove completion-time facts. `the_story_continues` is
     not backfilled at all.

## 3. Clone test plan (revised 2026-12-06 after the second hold review)

### Step 0 — Refresh the clone from production FIRST

The clone (`quest-table-clone`, ref `yenjnwgshqattyxbsnra`) is a
pre-Phase-B snapshot (2026-12-05 ~18:34 PT). It CANNOT test Phase B
RPCs, guards, trigger ordering, or API permissions. Re-copy prod
to the clone with the Phase B clone-copy procedure
(`~/workspace/dnd-hub/clone/clone-copy.sql`) before anything below.
If the re-copy is skipped, the whole rehearsal is invalid — say so
in the report instead of reporting a pass.

Run via the clone Management API helper
(`~/workspace/custom-connectors/custom.supabase-clone/`), never by
hand in the clone SQL editor with prod credentials. Do NOT run any
of this against production until Nathan + reviewer approve.

### Step 0b — Capture-and-diff gate (BEFORE chunk 1 is applied)

Eighth hold review (2026-12-06): the capture-and-diff is a GATE,
not a check buried under 'Apply chunk 1'. NOTHING in Step 1 runs
until this gate passes — the deployed bodies must be captured from
the REFRESHED clone (Step 0) and diffed BEFORE chunk 1 replaces
them, or there is nothing left to diff against.

- Capture the DEPLOYED body of each rewritten RPC from the clone:
  `select pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure);`
  → save as `deployed-respond_campaign_invite.sql`;
  `select pg_get_functiondef('public.create_party_campaign(uuid, text, text, text, uuid)'::regprocedure);`
  → save as `deployed-create_party_campaign.sql`;
  `select pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure);`
  → save as `deployed-set_party_active_campaign.sql`;
  `select pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure);`
  → save as `deployed-set_campaign_complete.sql`;
  `select pg_get_functiondef('public.spend_spell_slot(uuid, integer, integer, text)'::regprocedure);`
  → save as `deployed-spend_spell_slot.sql`;
  `select pg_get_functiondef('public.log_cantrip_cast(uuid, text)'::regprocedure);`
  → save as `deployed-log_cantrip_cast.sql`;
  `select pg_get_functiondef('public.log_ritual_cast(uuid, text)'::regprocedure);`
  → save as `deployed-log_ritual_cast.sql`.
- Diff each deployed body against the chunk-1 replacement (§5b /
  §5c / §5d / §5e / §5f) with the CHANGE lines stripped, and save the unified
  diffs to the rehearsal report. The file is the evidence, not a
  claim that a diff was run.
- ALSO CAPTURE (read-only, NOT rewritten — tenth hold review,
  2026-12-07): the deployed bodies of `set_quest_status(uuid,
  text)` and `maybe_auto_complete_campaign()`, saved as
  `deployed-set_quest_status.sql` and
  `deployed-maybe_auto_complete_campaign.sql`. These are the
  derivation source for the probe-11 switch-wins expectation
  (the quest still commits and emits `quest_done` after the
  campaign already completed — see probe 11 (b)): if either
  body has gained a completion/active guard since this draft,
  re-derive the expectation from the captured body before
  running probe 11, do not trust the draft's expectation.
- EXPECTED DIFF — anything else is drift in the source file that
  the chunk has not carried, and the chunk must be reconciled
  before it runs:
  - `respond_campaign_invite`: exactly the three CHANGE additions
    (flag + GET DIAGNOSTICS, emitter lock + sorted pair locks,
    counter reset) — re-diffed 2026-12-06, re-diff again if
    `profile-friends.sql` has moved since.
  - `create_party_campaign`: the two-phase pre-lock calls + the
    INSERT block moved above the old campaign's completed_at
    block (eighth hold review, 2026-12-06) + the campaign_id
    mirror UPDATE moved to between the phase-R re-lock and the
    phase-E call (twelfth hold review, 2026-12-07).
  - `set_party_active_campaign`: the destination check (before
    the row lock) + phase-R + re-check + phase-E calls, with the
    inline destination read/check block replaced by the check
    helper (eighth hold review, 2026-12-06) + the campaign_id
    mirror UPDATE moved to between the re-check and the phase-E
    call (twelfth hold review, 2026-12-07).
  - `set_campaign_complete` (§5e, tenth hold review,
    2026-12-07): exactly the declare-block additions
    (`v_party` / `v_locked_party`) + the party-first lock
    block (plain party read, party `FOR UPDATE`, party re-read
    under the lock, fail closed on a move) before the
    `completed_at` UPDATE. The `$$` → `$function$` delimiter
    change is not a body change and is ignored by the diff.
  - `spend_spell_slot`, `log_cantrip_cast`, `log_ritual_cast`
    (§5f, tenth hold review, 2026-12-07): exactly the
    campaign `FOR UPDATE` block (guarded on `v_campaign` not
    null) between the party lock and the character lock, in
    each of the three. The deployed bodies already lock party
    before character — if the captured body does NOT, the
    draft's premise is wrong and the chunk must be reconciled
    before it runs, not patched around.
- POLICY GATE (same gate, same moment): `pg_policies` on
  `campaign_invites` has NO INSERT / UPDATE / DELETE policy
  (SELECT only), AND no `FOR ALL` policy —
  `select count(*) from pg_policies where tablename =
  'campaign_invites' and cmd = 'ALL';` → `0`. A single
  `FOR ALL USING (true)` row would satisfy 'no INSERT/UPDATE/
  DELETE policy' while permitting every write. Also verify RLS
  is ENABLED on `campaign_invites` (the §6 post-check requires
  it too, ninth hold review, 2026-12-06): with RLS off, no
  policy predicate means anything.
- MOVED AFTER CHUNK 1 (ninth hold review, 2026-12-06): the
  CHECK constraint `campaign_invites_membership_created_state`
  and the flag-specific signed-in write probes do NOT belong in
  this gate — the migration itself adds the column and the
  constraint, and the `invite_accepted` event the negative
  assertion checks for does not exist before chunk 1. A direct
  write rejected because the column is missing is NOT evidence
  that the write boundary works. Both move to Step 1b, run
  immediately after chunk 1 applies. What stays in Step 0b is
  only what can pass on a clean refreshed clone: the deployed
  captures/diffs for all seven rewritten RPCs, and the policy
  gate above (no write policy, no `FOR ALL` policy, RLS
  enabled).
- If the gate fails, STOP: do not apply chunk 1. Reconcile the
  drift in the chunk first, then re-run the gate.
- CHARACTER-WRITE CHECK (twelfth hold review, 2026-12-07;
  CORRECTED by the thirteenth, 2026-12-07): the twelfth-hold
  form of this check was UNRUNNABLE on a clean refreshed clone
  — the DEPLOYED switch bodies contain no
  `achievement_pre_lock_story_switch_emitters` call at all, so
  greppi