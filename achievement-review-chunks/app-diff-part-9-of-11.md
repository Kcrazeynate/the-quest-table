w,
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
    review, twelfth hold review, 2026-12-07; CAMPAIGN-AT-WRITE
    TIME by the fifteenth, 2026-12-07): with the mirror UPDATE
    before Phase E, the switch locks the seated character rows
    BEFORE taking any recipient advisory lock, so the two
    transactions serialize on the character row: whichever
    locks it first proceeds, the other waits — NO deadlock (no
    40P01) either way. Run BOTH orderings forced (stat-write
    first, then switch-first). In EACH run, capture the
    character's `campaign_id` AT THE MOMENT THE STAT WRITE
    OCCURRED (read it from the character row as the stat
    UPDATE commits, before the switch commits) and assert the
    event's payload `campaign_id` equals THAT captured value
    — NOT necessarily the character's final campaign after
    both commits: a stat write that landed while campaign A
    was active must be recorded against A even if the switch
    then moved the character to B. `gold_to` / `level_to`
    match the final character row. A deadlock here, an event
    missing its payload ids, or an event recorded against the
    wrong (post-switch) campaign is a FAIL.
    SEATED STAT-UPDATE VS SWITCH (same review): the case the
    tenth-hold spell fix could not close. Two sessions on the
    SAME party: one performs a direct authenticated UPDATE on
    a seated character's `level` / `gold` (the character editor
    save path — PostgREST `UPDATE characters`, no parent locks,
    exactly as the app does it), the other end-and-switches the
    party (against BOTH switch RPCs in separate runs, BOTH
    orderings forced as above). Assert NO deadlock (no 40P01)
    and NO lock-timeout failure, and after BOTH commit assert
    the gold/level event was recorded with `campaign_id` /
    `party_id` in the PAYLOAD (the FK columns are NULL by §5g),
    the payload `campaign_id` equal to the campaign at the
    moment the stat write occurred, and `gold_to` / `level_to`
    matching the final character row. A deadlock here, or an
    event missing its payload ids, is a FAIL.
12. **Recheck only:** disable the quest trigger, complete a
    quest, re-enable it, call `recheck_achievements` → still
    missing (recheck cannot invent the event — it is event replay
    only). There is NO reconcile step any more; the missing award
    stays missing until the event is reconstructed by authoritative
    evidence. Do NOT test a "disable trigger then recover" path —
    that test was deleted with `reconcile_achievements()`.

Delete all fixture rows afterwards (scratch user, party,
campaign, quest, characters, their events and awards) so the
clone stays clean for the next rehearsal.

### Step 3 — Backfill dry-run, then run, on the clone
- Run Part 0a (FREEZE) of
  `migrations/achievement-backfill-wave1.sql` AS ONE SCRIPT,
  BEGIN through COMMIT (the REPEATABLE READ wrapper is part of
  it — third hold review, 2026-12-06). Record the freeze time and
  per-section candidate counts. Run it again: expect the "already
  frozen" NOTICE and zero changes (same set, hash verified
  against the seal — sixth hold review, 2026-12-06). Verify the
  seal row exists: `select count(*) from
  public.achievement_backfill_freeze;` → `1` — even if the freeze
  found zero candidates — and that it carries `candidates_hash`
  and `candidate_count`, and that the candidate table still
  hashes to the sealed value (`select
  public.achievement_backfill_candidates_hash();`), and that
  `achievement_backfill_freeze_sections` has 8 rows whose digests
  match (Part 0's per-section seal check, eighth hold review,
  2026-12-06).
- WRITER PAUSE / DRAIN (sixth hold review, 2026-12-06;
  EXTENDED THROUGH PART 1c by the fifteenth, 2026-12-07):
  before Part 1, pause live writers and run the Part 1
  header's `pg_stat_activity` check — proceed only with zero
  in-flight achievement writers. The pause stays in force
  through the Part 1c live-event strict audit: the audit also
  writes awards, so it is an award-writing path too, and the
  gate covers EVERY award-writing path, not just source-table
  mutations — the audit runs under the same pause/drain, and
  writers resume only after the audit passes. If pause/drain
  cannot be established, do NOT run the backfill concurrently
  with live play. The `pg_stat_activity` query is the CHECK
  that the drain happened, after writers have been paused —
  it is not the pause itself, and it cannot PREVENT a new
  writer starting (fourteenth hold review, 2026-12-07): the
  pause is the operator's gate; the query only observes it.
- ONE SEQUENCE (thirteenth hold review, 2026-12-07 — the old
  text described Part 1 running before the Part 0 dry-run
  review, then running Part 1 again; there is exactly one
  order now): (1) FREEZE — Part 0a, as above. (2) PREVIEW AND
  REVIEW — run Part 0 (the diagnostics below the freeze: eligible
  counts FROM the frozen set + skipped counts per section) and
  review them BEFORE any write; a wrong preview stops the run
  here, it does not get fixed by running Part 1 twice. (3)
  PAUSE AND DRAIN — the writer pause/drain gate above, for the
  whole Part 1 write phase. (4) FIRST RUN — Part 1 as ONE RUN:
  `select public.begin_backfill_run(gen_random_uuid());` (copy
  the returned run_id — the SAME id goes into every section call
  and into finish), then each section as its OWN transaction
  (separate SELECTs, never wrapped in BEGIN ... COMMIT), e.g.
  `select public.run_backfill_section('<run_id>', 'character_created');`,
  then `select public.finish_backfill_run('<run_id>');` — 8 sections,
  no `story_started` call (that section is omitted, sixth hold
  review, 2026-12-06). If a section fails, close the run as
  failed and re-run as a NEW run_id. (5) VERIFIED REPORT — run
  Part 2 and compare its report against the run's own rows (see
  below). (6) RERUN — a NEW run_id against the SAME seal (no
  re-freeze), same pause/drain, same verification; see the
  rerun criteria below. No step is repeated to paper over a
  failed one: a failed run is marked failed and replaced by a
  new run_id.
- PART 1c — LIVE-EVENT STRICT AUDIT (fourteenth hold review,
  2026-12-07; COMMITTED RESULT by the fifteenth, 2026-12-07):
  after the first run, UNDER THE SAME writer pause/drain,
  run `select public.audit_live_events_strict();` as its own
  transaction. It re-evaluates every pre-existing live-origin
  event in strict mode and repairs missed awards. A failure
  does NOT raise — the fourteenth-hold version inserted a
  'failed' row and then raised, which rolled the row AND
  every repair back, so a probe expecting both a raised
  error and a persisted 'failed' row could never pass. The
  audit now reports through the COMMITTED audit row
  (status 'failed', with the first_failure text) and the
  returned failures count; repairs for events that passed
  before the failure are kept. Part 2 refuses the seal until
  the LATEST audit row for the seal hash is 'passed' — an
  older pass does not survive a later failed repeat audit.
  A complete backfill run proves NEWLY INSERTED events were
  evaluated successfully; pre-existing keys were NOT
  re-e