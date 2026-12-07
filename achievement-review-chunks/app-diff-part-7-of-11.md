er-write check that could not run before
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
   GP, then un-dismiss it → a `gold_gained` eligibility event and
   tier 500. Repeated balance transition, explicit (third hold
   review, 2026-12-06; key fix by the fourth, 2026-12-06): 100 → 500 (event, tier 500) → 100 (NO
   event — gold only fires on an increase; spending emits nothing)
   → 500 (a NEW event — the gold key carries the transaction id,
   so the second 100 → 500 has a DISTINCT key from the first —
   but NO new award — tier 500 already held). Assert TWO
   `gold_gained` events with different idempotency keys and ONE
   tier-500 award: two events, one award.
4a. **Dismissed gold (fourth hold review, 2026-12-06):** give a
    DISMISSED scratch character 600 GP (direct sheet update) →
    NO `gold_gained` event and NO `treasure_hunter` award — a
    dismissed character's balance is not an awardable balance.
    Raise it to 800 while still dismissed → still NO event.
    Then un-dismiss it → ONE `gold_gained` eligibility event
    (`gold_to` 800) and tiers 500 (only — 800 < 1000). Also:
    create a DISMISSED character holding 600 GP → NO
    `gold_gained` event at creation (the `character_created`
    event itself still records); un-dismiss it → the eligibility
    event + tier 500.
4d. **Single-update gold (sixth hold review, 2026-12-06):** in
    ONE update, un-dismiss a dismissed character holding 400 GP
    AND raise its gold to 600 → EXACTLY ONE `gold_gained` event
    (the eligibility event, `gold_from` 400, `gold_to` 600) and
    tier 500 — not a gain event plus an eligibility snapshot.
    Then, in one update, move a character OUT of an `npc_*` slot
    while it is STILL dismissed and holding 600 GP → NO
    `gold_gained` event at all (the npc-exit branch applies the
    same final-row eligibility check as creation and increases).
    Un-dismiss that same character (no gold change) → ONE
    eligibility event and tier 500.
4b. **Recheck is strictly event-only (treasure).** Disable the
   character-stats trigger, set a scratch character's gold to 600
   (no event is recorded), re-enable the trigger, call
   `recheck_achievements` → NO `treasure_hunter` award: a current
   balance with no gold event earns nothing. Then raise gold
   through the live path (600 → 700) → one `gold_gained` event and
   tier 500 (the event's `gold_to` is what the evaluator reads).
4c. **Character created at level 5+.** Create a scratch character
   at level 5 holding 600 GP → a `character_created` event AND a
   `gold_gained` event (tier 500 awarded) AND a `level_changed`
   event (key `level-start:<id>`, `level_from` null, `level_to`
   5) — and `seasoned_adventurer` tier 5 IS awarded at creation.
   DECISION (fourth hold review, 2026-12-06): creation at level
   5+ DOES qualify for Seasoned Adventurer. (The third hold
   review had flagged the old behaviour — no starting-level event,
   no badge until a later level change — as a question; this
   decision resolves it: the creation trigger now emits the
   level event.) A character created at level 12 holding 600 GP
   → `seasoned_adventurer` tiers 5 AND 10 at creation.
5. **Duplicate safety — IDENTITY-SPECIFIC (thirteenth hold
   review, 2026-12-07):** the old wording — "re-run any single
   probe action, expect zero new events" — is wrong as a blanket
   rule: a legitimate repeat action is a NEW event, and a
   blanket re-run cannot tell a duplicate from a second
   occurrence. The expectations are per identity: (a) cast the
   SAME spell twice → TWO `spell_cast` events with DIFFERENT
   keys (each cast logs its own `character_changes` row, key
   `change:<id>`) but ONE `first_spell` award — two casts are
   two events, not a duplicate (third hold review, 2026-12-06);
   (b) re-complete the SAME quest with an UNCHANGED roster →
   NO new event at all — same quest + same recipient
   deduplicates (key `quest-done:<quest>:<user>`); (c)
   re-complete it AFTER ADDING a member → exactly ONE new
   event, for the new member only (key
   `quest-done:<quest>:<new-user>`); existing members get none.
   A re-run that produces a second event for the SAME
   quest + recipient, or that collapses two distinct casts
   into one event, is a FAIL either way.
5b. **Duplicate identity:** see probe 5 — the cast/quest
   identity rules above are the duplicate test; there is no
   separate "re-run anything" case.
6. **Companion safety:** recruit a companion via the supported DM
   path in the app (`recruitNpc` → `create_character_at_table`,
   `player` `npc_*`). Expect NO event. Do NOT test this with a
   browser vault insert of `user_id` NULL — that is not a
   supported path and proves nothing about the real flow.
7. **Denied actions (signed-in session):** direct INSERT into
   `achievement_events` → denied (42501). Direct INSERT into
   `user_achievements` → denied (42501 — RLS: SELECT policy only,
   despite the table grant). Direct INSERT into
   `character_changes` → denied (SELECT only). Anon SELECT on
   `achievement_events` → DENIED (42501), not 0 rows. As the
   scratch user, SELECT shows only own rows; another user's rows
   read as 0 rows (policy filter), never as an error. Effective
   EXECUTE: loop `pg_proc` — no overload of
   `record_achievement_event` / `evaluate_achievements` is
   executable by `authenticated` (call the 7-arg shape too, via
   the defaults). `reconcile_achievements` does not exist.
8. **Five-star, negative + upgrade:** rate a story 4 stars via
   `rate_story` → `review_submitted` event, NO `rating_received`
   five-star event. Change the same rating to 5 → one
   `rating_received` event, `five_star_story` for the author.
   (Note: `can_rate_story` reads legacy `campaign_players`, a
   pre-existing quirk — if the probe rating is rejected there,
   flag it as pre-existing, do not weaken the trigger.)
9. **Invite, positive + negatives:** (d) POSITIVE (fourth hold
   review, 2026-12-06): send an invite to a non-member, have
   them accept via `respond_campaign_invite` → the party_members
   row IS inserted, `campaign_invites.membership_created` is TRUE
   (assert the flag by diagnostic read), ONE `invite_accepted`
   event, and `welcoming_table` for the inviter.
   (a) an accepted invite whose membership insert did not happen must emit NO
   `invite_accepted` event (membership guard in the trigger).
   (b) Invitee ALREADY belongs to the table: send an invite to a
   current party member, have them accept → NO `invite_accepted`
   event and NO `welcoming_table` award for the inviter (the
   acceptance created no membership — the trigger requires
   `membership_created` TRUE; assert the flag is FALSE).
   (c) JOIN-BY-CODE THEN ACCEPT (third hold review, 2026-12-06):
   send an invite to a non-member, have them join the table BY
   CODE first, then accept the invite → NO `invite_accepted` event
   and NO `welcoming_table` award for the inviter. The acceptance
   inserted no membership row (`ON CONFLICT DO NOTHING` — the code
   join already made them a member), so there is nothing to credit
   (assert `membership_created` is FALSE, not just the missing
   event).
   (e) ACCEPT