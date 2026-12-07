e_party_campaign(uuid, text, text, text, uuid)'::regprocedure);`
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
    2026-12-07; coalesce delta by the fifteenth, 2026-12-07):
    exactly the declare-block additions
    (`v_party` / `v_locked_party`) + the party-first lock
    block (plain party read, party `FOR UPDATE`, party re-read
    under the lock, fail closed on a move) before the
    `completed_at` UPDATE + the repeat-completion preservation
    (`coalesce(completed_at, now())`, fourteenth hold review,
    2026-12-07) IF the captured deployed body re-stamps
    `completed_at` with plain `now()` — that preservation is
    an intentional change, not drift, and the hard gate must
    list it as an expected delta or it will reject the fix.
    If the captured body already preserves, expect no
    coalesce line. The `$$` → `$function$` delimiter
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
  grepping them for "mirror before Phase E" would fail every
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
    the Step 0b charact