ANCE CREATES NO MEMBERSHIP — NO PARTY (fourth hold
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
    copy TWO different shared stories to the same campaign
    (diagnostic: two copy rows, one campaign), then activate it
    → NO author event for EITHER author and NO
    `a_story_worth_playing` award — the source is ambiguous and
    the trigger must not pick one with LIMIT 1. The roster
    events for `the_story_continues` still emit normally.
11. **Concurrency:** fire two quest completions for the same
    user at once (two sessions, overlapping transactions); after
    BOTH commit, assert the event rows and tier counts are exactly
    right IMMEDIATELY — before any recheck runs. Also fire a quest
    completion that auto-completes its campaign and assert the
    nested `campaign_completed` events land in the same commit
    with no deadlock and no lost tier. OVERLAPPING RECIPIENTS
    (third hold review, 2026-12-06): fire two quest completions in
    DIFFERENT campaigns that share a member, concurrently — the
    shared member's advisory lock is taken in the same
    (ascending `user_id`) order by both, so neither deadlocks and
    both members' tiers are exact. RECIPROCAL RATINGS: have two
    users rate EACH OTHER's stories 5 stars at the same time (two
    sessions, overlapping transactions) → no deadlock (the
    rater + author pair is emitted in ascending `user_id` order in
    both transactions), both `review_submitted` events, both
    `rating_received` events, both `five_star_story` awards —
    asserted immediately after commit, before any recheck.
    END-AND-SWITCH (sixth hold review, 2026-12-06; pre-lock by
    the seventh, 2026-12-06): two parties that share a member
    (and, in one run, share a member whose story the new campaign
    copies — the activation row records the author, audit only)
    end their current campaigns and start new ones CONCURRENTLY
    (two sessions, overlapping transactions,
    `create_party_campaign` with `p_old_action = 'end'`). Assert
    no deadlock / no lock-timeout failure, and after BOTH commit
    assert the events and tiers are exactly right immediately —
    before any recheck: each predecessor's `campaign_completed`
    events, each new campaign's `story_started` roster events,
    and NO author event anywhere (`a_story_worth_playing` is
    deferred — seventh hold review, 2026-12-06 — so there is no
    author event to count, even where the association is
    recorded in the audit row). This is the transaction the
    PRE-LOCK exists for: the start RPC locks party, old campaign,
    and new campaign rows + the full recipient union BEFORE the
    completion emitter fires, so completion and activation cannot
    take recipients in different orders — the emitter lock alone
    could not order the source-row locks. The pre-lock itself is
    verified by the §5c/§5d re-diff and the §6 post-check (the
    call must be present in both RPC bodies), not by a timing
    probe: a timing probe cannot distinguish 'locked in the right
    order' from 'locked late but uncontended'.
    QUEST AUTO-COMPLETION VS END-AND-SWITCH (eighth hold review,
    2026-12-06): the two-switches case above does not exercise
    the quest chain. Two sessions sharing a member: one completes
    the FINAL quest of its campaign (auto-completing it — the
    quest trigger locks the campaign row, then the quest + nested
    completion emitters fire), while the other end-and-switches
    its party (`create_party_campaign` with `p_old_action =
    'end'`). Assert no deadlock / no lock-timeout failure, and
    after BOTH commit assert the events and tiers are exactly
    right immediately — before any recheck: the quest's
    `quest_done` events, the auto-completed campaign's
    `campaign_completed` events, the switch's predecessor
    `campaign_completed` events, and the new campaign's
    `story_started` roster events, with NO author event anywhere.
    SAME-PARTY CONTENTION (ninth hold review, 2026-12-06): the
    case above uses DIFFERENT parties sharing a member — it does
    not exercise the FK KEY SHARE deadlock the ninth hold found.
    Run it again with the quest and the switch on the SAME party
    (one campaign A, its final quest unfinished, a saved campaign
    B ready to switch to), against BOTH switch RPCs in separate
    runs: once with `create_party_campaign` (new campaign C) and
    once with `set_party_active_campaign` (switch to saved B).
    Two sessions, overlapping transactions: one completes A's
    final quest (auto-completing A), the other end-and-switches
    the party. Assert NO deadlock and NO lock-timeout failure,
    and after BOTH commit assert the events and tiers are exactly
    right immediately — before any recheck — for WHICHEVER
    action won: (a) QUEST WINS (its commit lands first): the
    quest's `quest_done` events + A's `campaign_completed`
    events (snapshot + roles from completion time), then the
    switch proceeds — A is already completed, so its end block
    is skipped — and B/C starts with `story_started` roster
    events and the predecessor snapshot from A's completion.
    (b) SWITCH WINS: A's `campaign_completed` events from the
    switch's end block + B/C's `story_started` roster events,
    then the quest's `quest_done` events, and NO second
    `campaign_completed` set for A (the completion trigger
    returns early — `completed_at` is already set). In EITHER
    order there is exactly ONE `campaign_completed` event set
    for A and exactly one `quest_done` set for the quest — a
    duplicate completion set, or a missing one, is a FAIL.
    DERIVATION (tenth hold review, 2026-12-07 — do not assume
    both transactions commit and emit; derive it from the
    deployed `set_quest_status()` body captured in Step 0b):
    `set_quest_status` locks party `FOR UPDATE`, then campaign
    `FOR UPDATE`, then the quest row, checks DM only
    (`is_campaign_dm` — no active-campaign and no
    completed-campaign check), and updates the status
    unguarded by completion state; the quest trigger fires on
    a status change to Done regardless of `completed_at`;
    `maybe_auto_complete_campaign`'s UPDATE sets
    `completed_at` only `where completed_at is null`, so it is
    a no-op here, and the completion trigger returns early on
    the already-set value. That is why the losing quest
    transaction still commits and still emits `quest_done`
    after the switch wins. If the captured
    `set_quest_status` body has gained a completion guard
    since this draft, re-derive the expectation from that
    body before running this probe — a quest that now raises
    on a completed campaign is a changed expectation, not a
    probe failure, and the draft must be updated to match.
    FORCE EACH ORDERING SEPARATELY (fifteenth hold revie