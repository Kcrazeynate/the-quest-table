 not a start). Then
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
11. **Concurrency — FORCED ORDERINGS VIA DIRECT SQL SESSION
    (sixteenth hold review, 2026-12-07):** PostgREST commits
    every RPC as one statement, so the forced orderings below
    ("start the winner, let it take the party lock, start the
    loser so it blocks, then commit the winner and release the
    loser") CANNOT be run as written through PostgREST — and
    Probe 11 is the only evidence for the lock-order claims, so
    this must be fixed, not hand-waved. Run each forced ordering
    in a direct SQL session (psql to the clone) as the scratch
    user: `set role authenticated;` then set
    `request.jwt.claims` to the scratch user's JWT claims
    (`set request.jwt.claims = '{"sub": "<scratch user id>",
    "role": "authenticated", "aud": "authenticated"}';`), then
    open two transactions in two sessions, call the RPCs with
    `select public.<rpc>(...)` inside them, and commit in the
    forced order. This is the ONE permitted exception to the
    no-privileged-SQL rule (Step 2 header): the calls run the
    SAME RPC bodies under the SAME authenticated role — the
    transport is psql, the code path is unchanged — and no
    privileged write bypasses RLS. Record the COMMIT ORDER
    (which transaction committed first) in each run, not just
    the start order. Fire two quest completions for the same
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
    FORCE EACH ORDERING SEPARATELY (fifteenth hold review,
    2026-12-07): accepting whichever transaction happened to
    win proves only one outcome. Run the case TWICE, once per
    ordering, with the loser held behind the winner's lock
    (start the winner's transaction, let it take the party
    lock, start the loser so it blocks, then commit the
    winner and release the loser): (1) QUEST WINS — commit
    the quest first, then the switch; (2) SWITCH WINS —
    commit the switch first, then the quest. Assert each
    run's event set against THAT run's forced winner's
    expected set. Record which transaction committed first
    (commit order, not wall-clock start order) in each run.
    NOTE: app sessions carry no 5s `lock_timeout` (the
    migration's `SET LOCAL` applies only to the migration
    transaction), so the blocked transaction waits until the
    winner commits and then proceeds.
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
    ONE `campaign_completed` event set for A. Run BOTH
    orderings forced, as in the quest case above (fifteenth
    hold review, 2026-12-07). Also assert the STORED values,
    not just the event count (fourteenth hold review,
    2026-12-07): CAPTURE the winning completion's
    `campaigns.completed_at` BEFORE releasing the losing
    operation — read it from the winner's committed row while
    the loser is still held — then assert the stored value
    still equals that captured timestamp after the loser
    commits. The losing repeat completion must NOT move it
    (`set_campaign_complete` now preserves it with
    `coalesce(completed_at, now())`), and the snapshot row's
    `completed_at` equals the same timestamp. Suppressing a
    second event is not the same as preserving the original
    completion time. This is the probe the ninth-hold
    final-quest rehearsal never covered: manual completion is
    the one completion path whose party-first order used to
    come only from the trigger, after the campaign row was
    already held.
    SPELL VS SWITCH (eleventh hold review, 2026-12-07): run a
    cast against an end-and-switch on the SAME party, for EACH
    cast path separately — slot (`spend_spell_slot`), cantrip
    (`log_cantrip_cast`), ritual (`log_ritual_cast`) — and
    against BOTH switch RPCs in separate runs. EXPECTATION,
    DERIVED FROM THE SEAT RECHECK (do not assume rejection):
    the spell RPCs