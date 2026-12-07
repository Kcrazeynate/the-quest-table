ed` eligibility event and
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
   (e) ACCEPTANCE CREATES NO MEMBERSHIP — NO PARTY (fourth hold
   review, 2026-12-06): invite someone to a campaign whose
   `party_id` is NULL (diagnostic fixture: a campaign with no
   party), have them accept → the RPC succeeds and the invite
   reads `accepted`, but no party_members row can be inserted,
   `membership_created` is FALSE, and NO `invite_accepted` event
   and NO `welcoming_table` award follow. An acceptance that
   creates no membership earns nothing, whatever its status says.
   (f) FLAG WRITE BOUNDARY (sixth hold review, 2026-12-06;
   FIRST RUN IN STEP 1b, ninth hold review, 2026-12-06): the
   flag-specific direct-write attempts below were first run in
   Step 1b, immediately after chunk 1 applied — they need the
   `membership_created` column, the CHECK constraint, and the
   `invite_accepted` event, none of which exists on a clean
   refreshed clone. This probe re-asserts them in the full
   fixture flow; a Step 0b attempt would prove only that the
   column was missing. As
   the scratch user via PostgREST (the user's own JWT, not
   privileged SQL), attempt a direct UPDATE of a pending invite
   setting `membership_created = true` → DENIED by RLS (no
   UPDATE policy), whatever the table grant says. Attempt a
   direct UPDATE setting `status = 'accepted'` → DENIED the
   same way. Attempt a direct INSERT of an invite row with
   `membership_created = true` → DENIED. Then send an invite
   through `send_campaign_invite` and read the row: its
   `membership_created` is NULL (a new invite never starts
   TRUE). Accept it through `respond_campaign_invite` and read
   the row again: the flag is TRUE only because THAT acceptance
   inserted the membership. Decline a second invite the same
   way: the flag is FALSE, not carried over from the first.
   EFFECTIVE PRIVILEGES (eighth hold review, 2026-12-06): after
   EACH denied attempt above, assert the invite row is UNCHANGED
   (`status` still 'pending', `membership_created` still NULL)
   and NO `invite_accepted` event exists for it. An explicit
   permission error (42501) is sufficient but NOT required: an
   RLS-filtered write that affects 0 rows with no error is also
   a pass, PROVIDED the row is unchanged and no event fired —
   assert the row and the event log, not the error. A write
   that silently changes the row, or fires the trigger, is a
   FAIL even if it returned no error.
10. **Story Continues, four cases:** (a) genuine start: finish
    story A (all quests Done → auto-complete), then start story B
    at the same table with the same party (player + DM) → the
    `story_started` event carries the predecessor snapshot and
    `the_story_continues` awards (overlap ≥ 2, DM included).
    (b) RESUME (negative): save story B unfinished, start story
    C, COMPLETE story C, then switch BACK to B → NO new
    `story_started` event and NO award — even though the
    predecessor at switch-back time (C) is completed with
    overlap ≥ 2. A resume is not "the next story", whatever
    finished before it. (Third hold review, 2026-12-06: the old
    probe left C unfinished, so the completed-predecessor resume
    was never exercised.)
    (c) PREDECESSOR MUTATION (negative): finish
    A, have a member LEAVE the table, then start B → the award
    still uses A's completion-time roster from the snapshot, not
    the smaller live roster; and a member who JOINED between A's
    completion and B's start does not count toward overlap.
    (d) PRE-LAUNCH AMBIGUOUS (negative, third hold review,
    2026-12-06): take a pre-launch saved campaign and clear its
    `first_started_at` with diagnostic SQL (simulating §7 finding
    no evidence for it), finish story A at the same table, then
    activate the unmarked campaign → a `story_started` event IS
    emitted (the start is recorded, but with NO predecessor and
    NO author — fourth hold review, 2026-12-06, so it earns
    `the_story_continues` cannot fire (and
    `a_story_worth_playing` is deferred outright — seventh hold
    review, 2026-12-06 — and earns from no activation at all))
    and NO `the_story_continues` award fires. The campaign is now marked,
    so switching away and back again is a resume (no event).
    (e) AUTHOR DEFERRED — ACTIVATION THEN COPY (seventh hold
    review, 2026-12-06; audit-row assertion corrected by the
    eighth, 2026-12-06): the app's real shared-story order is
    activation FIRST, then the copy arrives. Activate a fresh
    campaign at a table (no copy yet), then copy a shared story
    to it afterwards → the author's `story_started` events are
    ROSTER events only (`author_id` NULL); NO author event and
    NO `a_story_worth_playing` award, in either order. Read
    `achievement_story_activations` right after activation: the
    row is written with the recorded starter (`auth.uid()` at
    activation, NOT the campaign owner) and `source_story_id` /
    `author_id` NULL (no copy existed yet). Then RE-READ the row
    after the copy arrives and assert it is UNCHANGED —
    `source_story_id` / `author_id` still NULL, no author event,
    no award. The copy trigger is REMOVED, so NOTHING fills the
    audit row in when the copy arrives late: a row that gains a
    source/author after activation is a FAIL (the seventh-hold
    text used to say "the source/author filled in" — that
    described the removed copy trigger, not the current code).
    (f) AUTHOR DEFERRED — NO SOURCE (seventh hold review,
    2026-12-06): activate a campaign with NO story selected at
    all (a blank/original story, no copy row) → roster events
    only, NO author event, NO award; the activation row has
    `source_story_id` / `author_id` NULL. This is the normal
    case for most activations and must not error or award.
    (g) AUTHOR DEFERRED — COPY WITHOUT ACTIVATION (seventh hold
    review, 2026-12-06): copy a shared story to a fresh campaign
    that is NEVER activated → NO `story_started` event for
    anyone and NO award (a copy alone is not a start). Then
    activate that campaign → roster events only, NO author
    event, NO award. Also assert the copy trigger is GONE:
    `select count(*) from pg_trigger where tgname =
    'achievements_story_copied';` → `0`, and the definition is
    inactive: `select active from public.achievement_definitions
    where key = 'a_story_worth_playing';` → `false`.
        (i) AUTHOR, AMBIGUOUS COPIES (sixth hold review, 2026-12-06):
    copy TWO different shared stories to the same