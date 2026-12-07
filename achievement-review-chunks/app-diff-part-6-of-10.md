ng them for "mirror before Phase E" would fail every
  clean clone. A pre-migration body cannot prove a
  post-migration property. What Step 0b checks instead, in two
  halves: (1) IN THE DEPLOYED BODIES, each switch body has
  exactly ONE `update public.characters` (the campaign_id
  mirror) and NO other character write — record its position
  relative to the completion emitter for the diff review below;
  a second character write, or none, is a GATE FAILURE (the
  chunk's premise is wrong and must be reconciled, not patched
  around). (2) IN THE PROPOSED REPLACEMENTS (the chunk-1 text
  for §5c/§5d, not the deployed bodies), the mirror UPDATE sits
  between the phase-R call and the phase-E call in BOTH RPCs —
  verify by reading the chunk text at the gate, with the diff.
  The INSTALLED bodies are verified AFTER apply by §6 assert
  (f) in Step 1 — that is the check that proves the property
  on what actually landed. As part of the diff comparison,
  inspect the MOVE GUARDS and DOWNSTREAM TRIGGERS around the
  moved mirror write: moving it earlier is an intentional
  behaviour-order change (the mirror now fires the stats
  trigger before Phase E, while the stats trigger emits nothing
  for a campaign_id-only change), not just a textual lock
  change — confirm the guards still hold the mirror to a
  campaign_id/updated_at-only change and that no trigger in
  the chain can emit from it.
- GATE-EXIT CHECKLIST (eleventh hold review, 2026-12-07): Step
  0b passes ONLY when all four hold — (1) all NINE capture
  files are saved to the rehearsal report: the seven rewritten
  RPCs (`respond_campaign_invite`, `create_party_campaign`,
  `set_party_active_campaign`, `set_campaign_complete`,
  `spend_spell_slot`, `log_cantrip_cast`, `log_ritual_cast`)
  PLUS the two read-only captures (`set_quest_status`,
  `maybe_auto_complete_campaign`); (2) all SEVEN unified diffs
  are saved to the rehearsal report and match the EXPECTED DIFF
  above, with nothing else; (3) the policy gate passed (no
  INSERT / UPDATE / DELETE policy, no `FOR ALL` policy, RLS
  enabled on `campaign_invites`); (4) the character-write
  check passed BOTH halves — exactly one characters UPDATE
  in each DEPLOYED switch body, and mirror-before-Phase-E
  verified in the PROPOSED replacements (§5c/§5d chunk text).
  A missing file, a missing
  diff, or an unexpected diff line is a GATE FAILURE, not a
  note — nothing in Step 1 runs until the checklist is green.
  The installed-body half of the ordering check is NOT part
  of this gate (it cannot run before apply); it is §6 assert
  (f) in Step 1, and Step 1 does not pass without it.
  The §6 post-checks support this gate; they do not replace
  it, because they cannot see a drifted line elsewhere in any
  body — only the diff can.

### Step 1 — Apply chunk 1 on the refreshed clone
- Run `migrations/achievement-tracker-wave1-chunk1.sql` as one
  transaction. Expect: success + post-check DO block silent
  (it raises only on mismatch, including definition validation
  and the grant assertions) + the §7 NOTICE reporting how many
  pre-launch campaigns were marked as already started.
- Verify:
  - `select count(*), count(*) filter (where active) from
    public.achievement_definitions;` → `22 | 14`.
  - `select key from public.achievement_definitions where active
    order by key;` → the 14 wave-1 keys (`a_story_worth_playing`
    is inactive — deferred, seventh hold review, 2026-12-06).
  - RLS enabled on both tables.
  - `select count(*) from public.achievement_events;` → `0`.
  - `select count(*) from public.campaign_completion_snapshots;` → `0`
    (no campaign has completed since the tracker landed).
  - `campaigns.first_started_at` is set for every pre-launch
    campaign the §7 evidence covers (completed, characters
    pointing at it, or currently active); NULL only for campaigns
    with no such evidence.
  - The `validate_achievement_definition` trigger exists on
    `achievement_definitions`.
  - Anon `select` on `achievement_events` → DENIED (42501), not
    silently 0 rows — anon holds no grant at all.
  - Effective EXECUTE on EVERY overload (loop `pg_proc` for
    `record_achievement_event` and `evaluate_achievements`):
    no overload is executable by `authenticated`. Testing only
    the 9-arg signature is not enough — the defaults make shorter
    calls work too. `recheck_achievements(integer)` → true.
  - `reconcile_achievements` does not exist:
    `select count(*) from pg_proc where proname =
    'reconcile_achievements';` → `0`.
  - Validator rejects a threshold-only row: in a scratch
    transaction, `insert into achievement_definitions` with
    `rule_type='threshold'`, `threshold=500`, no `tier_steps` /
    `tier_step` → raises; roll back. (Proves the row trigger
    works, not just migration-time validation.)
  - Validator validates the NEW row (third hold review, 2026-12-06):
    in a scratch transaction, UPDATE an existing valid definition
    to threshold-only (drop its `tier_steps` / `tier_step`) →
    raises; roll back. The old whole-registry trigger would have
    passed this, because the stored row was still the OLD (valid)
    one. Also `insert` a `threshold` definition with
    `value_source = 'max_gold_on_hand'` → raises (retired).
  - `achievement_tracker_launch` has exactly one row (id 1); no
    definition uses `value_source = 'max_gold_on_hand'`:
    `select count(*) from public.achievement_definitions where
    value_source = 'max_gold_on_hand';` → `0`.
  - `campaign_invites.membership_created` exists (fourth hold
    review, 2026-12-06) and the §6 post-check passed, which
    asserts the live `respond_campaign_invite` body sets it —
    the gate in Step 0b already re-diffed §5b; if the post-check
    raises here, the deployed body moved after the gate.
  - GATE PASSED IN STEP 0b (eighth hold review, 2026-12-06;
    seven RPCs by the tenth, 2026-12-07): the
    capture-and-diff for all seven rewritten RPCs ran BEFORE this
    step, on the refreshed clone, with the deployed bodies and the
    unified diffs saved to the rehearsal report. Do NOT apply
    chunk 1 if the gate failed — reconcile the drift first, then
    re-run the gate. The §6 post-check asserts the exact writes
    (`membership_created = (v_party_inserted > 0)`, `= false`
    on decline, `GET DIAGNOSTICS`) and the pre-lock calls, but it
    cannot see a drifted line elsewhere in any body — only the
    diff can. The policy gate (no INSERT / UPDATE / DELETE policy
    on `campaign_invites`, no `FOR ALL` policy, RLS enabled) also
    ran in Step 0b. The CHECK constraint
    `campaign_invites_membership_created_state` and the flag
    write probes did NOT run in Step 0b — they run in Step 1b,
    immediately after this step (ninth hold review, 2026-12-06:
    the migration itself adds the column and constraint, and the
    event the probes check for does not exist before chunk 1).
  - `achievement_story_activations` exists with RLS enabled and
    no policies; `achievement_acquire_emitter_lock()` and
    `achievement_lock_recipients(uuid[])` exist and are revoked
    from `authenticated`.
  - INSTALLED-BODY MIRROR CHECK (thirteenth hold review,
    2026-12-07): §6 assert (f) passed on the INSTALLED switch
    bodies — each has exactly one `update public.characters`
    and it comes before the Phase E call. This is the half of
    the Step 0b character-write check that could not run before
    apply; Step 1 does not pass without it.
  - Evaluator award accounting (fourth hold review, 2026-12-06):
    verify by reading `evaluate_achievements` that each
    definition's awards go to a per-definition accumulator
    (`v_def_new`) merged into the return ONLY after its guarded
    block completes — no live probe can easily force a mid-block
    raise (the guarded paths use `ON CONFLICT DO NOTHING` and
    null-safe reads), so this is a code-review check plus
    defense-in-depth, not a behavioural probe. The behavioural
    check is probe 5b: returned awards must always match the
    rows actually in `user_achievements`.

### Step 1b — Invite flag gate (AFTER chunk 1, BEFORE Step 2)

Ninth hold review (2026-12-06): this gate moved here from Step
0b — it cannot run before chunk 1, and it must pass before any
probe runs. NOTHING in Step 2 runs until it passes.

- `campaign_invites.membership_created` exists (the column was
  added by chunk 1 §1).
- CHECK constraint `campaign_invites_membership_created_state`
  exists on `campaign_invites` (added by chunk 1 §1): TRUE only
  on an accepted invite, NULL while pending.
- RLS is enabled on `campaign_invites`, no INSERT / UPDATE /
  DELETE policy, no `FOR ALL` policy (re-asserted here — the §6
  post-check asserts the same three things at migration time).
- FLAG WRITE PROBES (moved from Step 0b): as the scratch user
  via PostgREST (the user's own JWT, not privileged SQL),
  attempt a direct UPDATE of a pending invite setting
  `membership_created = true`, a direct UPDATE setting
  `status = 'accepted'`, and a direct INSERT of an invite row
  with `membership_created = true`. Each attempt must leave the
  row UNCHANGED and emit NO `invite_accepted` event. An explicit
  permission error (42501) is sufficient but NOT required: an
  RLS-filtered write that affects 0 rows with no error is also a
  pass, PROVIDED the row is unchanged and no event fired —
  assert the row and the event log, not the error. (Full probe
  in Step 2 probe 9f re-asserts these in the fixture flow.)
- If this gate fails, STOP: do not probe. The flag boundary is
  not established — inspect the §5b RPC and the policies before
  proceeding.

### Step 2 — Probe with disposable fixtures through real sessions
Do NOT probe with existing players or quests: restoring a quest's
status or deleting a scratch character does not restore prior
event/award state, and a quest probe can complete its campaign.
Build disposable fixtures instead: a fresh scratch user (new
auth user in the clone), a fresh party + campaign + quest owned
by that user, and scratch characters. Run the actions through
real signed-in sessions (clone-pointed app or PostgREST with the
user's JWT), not privileged SQL — privileged SQL is diagnostics
only and proves nothing about the supported path.

FIRST-BADGE RULE: assertions about `first_character`,
`first_spell`, and any other first-time badge use a FRESH scratch
user with no prior badges — never clone-Nathan, who may already
hold them from earlier rehearsal runs.

ASSERT-BEFORE-RECHECK RULE: for every probe below, assert the
events and tiers IMMEDIATELY after the action's transaction
commits, by direct read of `achievement_events` /
`user_achievements` — BEFORE any `recheck_achievements()` runs.
An award that only appears after a recheck is a missed insert-time
evaluation, not a pass.

SUPPRESS THE AUTOMATIC RECHECK DURING INSERT-TIME PROBES (fourth
hold review, 2026-12-06): the app calls `noteAchievements()` —
`check_achievements` + `recheck_achievements`, now fire-and-forget
— after campaign actions, and a profile load runs both too. A
background recheck landing between the action's commit and the
assert read would award from the event and mask a missed
insert-time evaluation. So for every insert-time assertion, drive
the action via PostgREST / a direct RPC call with the scratch
user's JWT — NOT through the app UI — and run NO profile load and
NO `noteAchievements`-triggering app action between the commit and
the assert read. The app UI path (including its automatic recheck)
is exercised separately, in the Step 4 smoke test, where a recheck
award is expected behaviour rather than a masked miss.

1. **first_character:** create a vault character as the FRESH
   scratch user. Expect one `character_created` event and
   `user_achievements` `('first_character', 1)` — asserted
   immediately after commit, before any recheck.
2. **spell_cast:** SEAT that vault character at the table first
   (the seat flow — Phase B spell RPCs require a seated character;
   a vault-only character cannot cast). Then cast a cantrip via
   the spell RPC (`log_cantrip_cast`, PostgREST with the scratch
   user's JWT — not the app UI button, per the suppression rule
   above). Expect a `spell_cast` event and `first_spell` tier 1.
   (Tenth hold review, 2026-12-07: the spell RPCs lock party,
   then campaign, then character — §5f — so a cast racing a
   story switch takes its parent locks before the character
   row; the probe's no-deadlock expectation in probe 11 rests
   on that order, not on the trigger alone.)
3. **quest_done:** complete the scratch quest via the quest RPC
   (`set_quest_status`, PostgREST with the scratch user's JWT —
   not the app UI button, per the suppression rule above).
   Expect one `quest_done` event per campaign member and
   `questing` tier 1 for each member (asserted immediately after
   commit). Reopen and re-complete it: expect NO new events (same
   idempotency key) and no double count.
4. **gold / treasure (boundary — all asserted immediately after
   each change, before any recheck):** set the scratch character's
   gold to 499 → no tier. 500 → tier 500. 1200 → tier 1000 as
   well. Spend down to 100 → NO new tiers and NO revocation of
   500/1000. Set gold to 10000 → tiers through 10000; set to
   10500 → no tier above 10000. Two characters holding 300 each
   → NO award (richest character, not the sum). A funded
   character becoming eligible: give a dismissed character 600
   GP, then un-dismiss it → a `gold_gain