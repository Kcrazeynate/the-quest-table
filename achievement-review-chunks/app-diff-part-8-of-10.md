 campaign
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
    Record which transaction committed first (commit order, not
    wall-clock start order) and assert the event set matches
    THAT winner's expected set. NOTE: app sessions carry no 5s
    `lock_timeout` (the migration's `SET LOCAL` applies only to
    the migration transaction), so the blocked transaction waits
    until the winner commits and then proceeds — a lock timeout
    here would mean the wait never resolved, i.e. a deadlock
    Postgres did not detect, not a too-short timeout.
    LOCK TIMEOUT IS A FAILED PROBE (thirteenth hold review,
    2026-12-07; timeout code corrected fourteenth hold review,
    2026-12-07): a lock timeout (55P03) is NEVER proof of a
    deadlock and NEVER a pass — deadlock is 40P01, and only
    40P01 (or a clean run with no 40P01 and no 55P03) speaks to
    deadlock-freedom. A 55P03 means the contention probe did
    not complete: diagnose it (which lock, which holder, why
    the wait never resolved) and re-run the probe; do not
    record it as "deadlock found" and do not record it as a
    pass. Probe sessions set a `lock_timeout` (e.g. 30s) so a
    wait that never resolves fails fast as 55P03 instead of
    hanging the rehearsal — the timeout is a diagnostic
    tripwire, not the thing being tested. NOTE: a
    `statement_timeout` expiry is 57014 (query_canceled), NOT
    55P03 — the thirteenth-hold text named the wrong timeout;
    use `lock_timeout` for the 55P03 tripwire. This rule
    applies to EVERY contention probe in probe 11, not just
    this one.
    MANUAL COMPLETION VS END-AND-SWITCH (tenth hold review,
    2026-12-07): run the same-party case again with the quest
    replaced by a MANUAL completion — one session completes
    campaign A via `set_campaign_complete` (the §5e path, NOT
    via a quest), the other end-and-switches the party
    (against BOTH switch RPCs in separate runs, as above).
    Assert NO deadlock and NO lock-timeout failure, and after
    BOTH commit assert the event sets match the winner:
    (a) MANUAL WINS: A's `campaign_completed` events +
    snapshot from the manual completion, then the switch
    proceeds — A is already completed, so its end block is
    skipped — and B/C starts with `story_started` roster
    events and the predecessor snapshot from A's completion.
    (b) SWITCH WINS: A's `campaign_completed` events from the
    switch's end block + B/C's `story_started` roster events,
    and the manual completion then finds `completed_at`
    already set — its UPDATE is a no-op on the value and the
    completion trigger returns early, so NO second
    `campaign_completed` set. In EITHER order there is exactly
    ONE `campaign_completed` event set for A. Also assert the
    STORED values, not just the event count (fourteenth hold
    review, 2026-12-07): `campaigns.completed_at` for A still
    equals the WINNING completion's timestamp — the losing
    repeat completion must NOT move it (`set_campaign_complete`
    now preserves it with `coalesce(completed_at, now())`) —
    and the snapshot row's `completed_at` equals the same
    timestamp. Suppressing a second event is not the same as
    preserving the original completion time. This is the
    probe the ninth-hold final-quest rehearsal never covered:
    manual completion is the one completion path whose
    party-first order used to come only from the trigger,
    after the campaign row was already held.
    SPELL VS SWITCH (eleventh hold review, 2026-12-07): run a
    cast against an end-and-switch on the SAME party, for EACH
    cast path separately — slot (`spend_spell_slot`), cantrip
    (`log_cantrip_cast`), ritual (`log_ritual_cast`) — and
    against BOTH switch RPCs in separate runs. EXPECTATION,
    DERIVED FROM THE SEAT RECHECK (do not assume rejection):
    the spell RPCs' seat recheck is PARTY-only (`v_char.party_id
    is distinct from v_party`), and the cast reads the active
    campaign under the party lock it already holds — so a
    same-table story switch does NOT reject a cast. Assert NO
    deadlock and NO lock-timeout failure, and after BOTH commit
    assert exactly ONE `character_changes` row (kind slot /
    cantrip / ritual) and exactly ONE `spell_cast` event for
    that cast, with the event's payload `campaign_id` EQUAL to
    the log row's `campaign_id` — whichever campaign was active
    when the cast acquired the party lock (old or new) — and no
    duplicate event. A missing cast or a second event is a FAIL.
    CAST VS TABLE MOVE (same review, ORDER-SPECIFIC by the
    twelfth hold review, 2026-12-07): the rejection case the
    seat recheck DOES cover — but ONLY when the move wins AFTER
    the cast has read the old seat and BEFORE its locked
    recheck. If the cast gets its lock first, it can
    legitimately commit before the move, and that is NOT a
    failure. Drive the race in the ordered form (hold the move
    behind the cast's seat read, release it before the
    recheck): assert the rejection is ATOMIC — NO
    `character_changes` row, NO `spell_cast` event, and NO
    award from the rejected cast. A log row or event surviving
    a rejected cast is a FAIL. Do NOT require an uncontrolled
    race to reject every time — the winner is commit order,
    and a cast-first commit is a PASS with exactly one log row
    and one event.
    SEATED STAT-UPDATE VS SWITCH — OUTCOME WITH THE FIX (same
    review, twelfth hold review, 2026-12-07): with the mirror
    UPDATE before Phase E, the switch locks the seated
    character rows BEFORE taking any recipient advisory lock,
    so the two transactions serialize on the character row:
    whichever locks it first proceeds, the other waits — NO
    deadlock (no 40P01) either way, and after BOTH commit the
    gold/level event is recorded with `campaign_id` /
    `party_id` in the PAYLOAD and `gold_to` / `level_to`
    matching the final character row. A deadlock here, or an
    event missing its payload ids, is a FAIL.
    SEATED STAT-UPDATE VS SWITCH (same review): the case the
    tenth-hold spell fix could not close. Two sessions on the
    SAME party: one performs a direct authenticated UPDATE on
    a seated character's `level` / `gold` (the character editor
    save path — PostgREST `UPDATE characters`, no parent locks,
    exactly as the app does it), the other end-and-switches the
    party (against BOTH switch RPCs in separate runs). Assert
    NO deadlock (no 40P01) and NO lock-timeout failure, and
    after BOTH commit assert the gold/level event was recorded
    with `campaign_id` / `party_id` in the PAYLOAD (the FK
    columns are NULL by §5g) and `gold_to` / `level_to`
    matching the final character row. A deadlock here, or an
    event missing its payload ids, is a FAIL.
12. **Recheck only:** disable the quest trigger, complete a
    quest, re-enable it, call `recheck_achievements` → still
    missing (reche