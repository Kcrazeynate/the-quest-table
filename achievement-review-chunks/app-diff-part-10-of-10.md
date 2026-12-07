 way to prevent
  new writers — if writers cannot be paused for the rerun
  either, do not run it concurrently with live play. Never sum
  across run_ids,
  and never derive live awards by subtracting section totals
  from cumulative badge totals (Part 2 no longer reports
  cumulative totals at all).

### Step 4 — App smoke (clone-pointed local build, as in Phase B)
- Point a local copy of the app at the clone (Phase B precedent).
- FRESH FIXTURE FOR FIRST-TIME ASSERTIONS (fourth hold review,
  2026-12-06): every first-time badge assertion in this step uses
  a FRESH scratch user, never clone-Nathan. Sign in as the fresh
  scratch user, open the profile: no badges yet. Create a vault
  character: `first_character` appears after reload. Cast a
  cantrip as the seated scratch character: `first_spell` appears
  after reload. (The old step asserted these against
  clone-Nathan, who may already hold them from earlier rehearsal
  runs — a pass there proved nothing.)
- CLONE-NATHAN IS DISPLAY SMOKE ONLY: sign in as clone-Nathan,
  open the profile: earned badges show, unearned stay hidden
  (existing display rule, unchanged). No first-time assertions
  against him.
- Confirm `recheck_achievements` is called without errors in the
  console, that a returned `error` (not just a thrown exception)
  is handled, and that the scorecard re-fetches AT MOST ONCE and
  ONLY when EITHER achievement RPC actually returned a new award
  (`check_achievements` OR `recheck_achievements`) AND the profile
  on screen is the caller's own — through the scorecard-only path
  (`refreshProfileScorecard`), never through a call that re-runs
  `check_achievements()`. With no new award from either call,
  there must be no second fetch. Cover all five cases (fifth hold
  review, 2026-12-06): legacy-only award, replay-only award,
  both, neither, and one-success/one-error — expected fetch count
  is ONE optional fetch for a qualifying own-profile load,
  otherwise NONE. Viewing ANOTHER player's profile must never
  trigger a refetch of their scorecard from the caller's recheck
  award. Confirm no `reconcile_achievements` call exists anywhere
  in the app. Also confirm the coalesced refresh: a LEGACY badge
  newly awarded by `check_achievements` on this load (e.g. a
  fresh scratch user whose first campaign completion lands
  between loads) appears on the SAME visit, after one refetch —
  not only on the next visit.
- STALE PROFILE (third hold review, 2026-12-06): open your own
  profile, then switch to another player's profile while the first
  load is still in flight — the first load must not paint its
  scorecard (or its "Could not load" placeholder) over the second
  profile. The generation token + target check in
  `refreshProfileScorecard` is what stops it.
- STALE SESSION / DELAYED RESPONSE (fourth hold review,
  2026-12-06; REAL auth generation by the fifth, 2026-12-06):
  keep the SAME target profile open and switch ACCOUNTS mid-load.
  In the clone-pointed app, open another player's profile (target
  = that player) as user A; while the scorecard RPC is in flight,
  sign in as user B in the same page (console:
  `db.auth.signInWithPassword(...)`, which replaces `currentUser`
  without a reload — the sign-out button reloads, so it cannot
  produce this interleaving on its own); let the first load
  resolve. Assert the first load wrote NOTHING — no
  `scorecardData` change, no DOM paint, no error placeholder —
  for B's session. Repeat with the target as your OWN profile
  (A's own profile open, switch to B): the stale load must not
  paint A's scorecard over B's view. The captured AUTH
  GENERATION checked inside `refreshProfileScorecard` is what
  stops it; the generation alone would not.
  - SIGN-OUT MID-LOAD (fifth hold review, 2026-12-06): same
    setup, target held open, sign out while the scorecard RPC is
    in flight (console `db.auth.signOut()` WITHOUT the reload
    the button does, so the page stays alive): the load must
    write nothing — no paint, no error placeholder — and
    `goodScorecardAuth` must not record the signed-out load.
  - SAME ACCOUNT, NEW SESSION — TOKEN REFRESH (fifth hold review,
    2026-12-06): the case the user-id check could NOT catch.
    Same setup, target held open, NO new profile load: while the
    scorecard RPC is in flight, replace A's session in place
    (console `db.auth.refreshSession()` — fires TOKEN_REFRESHED
    and bumps `authGen`; the user id is unchanged). Assert the
    first load wrote NOTHING for the new session. Then load the
    profile fresh under the new session and confirm it renders
    normally — the bump must invalidate the stale load, not the
    next one.
  - SAME ACCOUNT, FRESH SIGN-IN — SEPARATE FROM TOKEN REFRESH
    (sixth hold review, 2026-12-06): do NOT fold this into the
    refresh case above — a refresh replaces the token in place,
    a fresh sign-in replaces the whole session after a sign-out,
    and they must each be exercised on their own. Same setup,
    target held open, NO new profile load: while the scorecard
    RPC is in flight, sign OUT (console `db.auth.signOut()`
    WITHOUT the reload the button does, so the page stays alive)
    and then sign back in AS THE SAME ACCOUNT A (console
    `db.auth.signInWithPassword(...)` with A's credentials — a
    fresh session, the same user id). Assert the first load
    wrote NOTHING for the new session, and that the fresh load
    that follows under the new session renders normally. A pass
    here proves the guard keys on the auth generation, not on
    the account: the user id never changed, yet the old
    session's response was rejected.
  - DELAY AT BOTH FETCHES (sixth hold review, 2026-12-06;
    EXPECTATIONS SPLIT BY TRANSITION, ninth hold review,
    2026-12-06): the cases above delay the INITIAL
    `get_profile_scorecard` fetch. Repeat each of them delaying
    the OPTIONAL REFETCH instead: let the initial load render,
    arrange a recheck award (a fresh scratch user whose first
    campaign completion lands between loads, so EITHER
    achievement RPC returns a new award), and delay the
    refetch's scorecard RPC while it is in flight — then change
    the session. The stale refetch must write NOTHING for the
    new session in EVERY case — but what happens to the ALREADY
    RENDERED scorecard depends on the transition, and the two
    expectations below are DIFFERENT cases, not a contradiction:
    (a) TOKEN REFRESH (same account): the good render must STAY
    — the old scorecard stays on screen, with no error
    placeholder replacing it. A stale rejection that blanks a
    good render on a same-account refresh is a fail, even if it
    paints nothing wrong. (b) ACCOUNT SWITCH or SIGN-OUT: the
    old account's already-rendered scorecard must be CLEARED by
    the auth listener's `clearRenderedScorecard()` — the screen
    shows NO trace of A's badges/characters under B's session
    (see (d) below). The stale refetch still writes nothing;
    the clearing is done by the listener, not by the rejected
    refetch. (c) SAME-ACCOUNT FRESH SIGN-IN (sign out, sign back
    in as A): the old render is cleared on the sign-out leg (as
    in (b)), and the fresh load that follows under the new
    session renders A's data normally.
    MARKER ASSERTION, RECONCILED (thirteenth hold review,
    2026-12-07): the draft intentionally preserves the prior
    good render on a token refresh, so the stored render
    generation (`goodScorecardAuth`) may legitimately be OLDER
    than the current `authGen` after a refresh — the test must
    NOT assert the markers always equal the current
    generation. Assert instead that the REJECTED response did
    not CHANGE the markers: record `goodScorecardTarget` /
    `goodScorecardAuth` / `goodScorecardUser` before the stale
    response resolves, and assert they are byte-identical
    afterwards, and that the DOM the markers describe is
    untouched. A marker that moved, or a DOM that changed,
    after a rejected response is a FAIL; a marker older than
    the current generation, with the DOM untouched, is the
    expected refresh behaviour.
  - VERIFY THE UI AFTER THE TRANSITION (sixth hold review,
    2026-12-06): after every case above, do not stop at
    'the stale load wrote nothing'. Check the screen the user
    is actually looking at: (a) after a stale INITIAL load is
    rejected, the fresh load under the new session renders the
    new session's profile (the rejection must not drop the
    initial load that follows — no blank scorecard, no stuck
    'Could not load' placeholder from the old session); (b)
    after a stale REFETCH is rejected, the previously rendered
    scorecard is still visible and unchanged (`scorecardData`
    still the old session's good render, DOM untouched) — BUT
    ONLY IN THE TOKEN-REFRESH CASE (tenth hold review,
    2026-12-07: the unqualified line contradicted the split
    expectations above). Under an account switch or sign-out
    the listener clears it — see (d) — so "still visible"
    there is a FAIL, not a pass; (c)
    `goodScorecardAuth` / `goodScorecardUser` record only loads
    that rendered under the CURRENT auth generation and account
    — a rejected load never records them; (d) OLD SCORECARD
    CLEARED ON SWITCH (seventh hold review, 2026-12-06; scope
    clarified by the ninth, 2026-12-06; EXTENDED by the
    thirteenth, 2026-12-07): after an account switch
    or sign-out, the OLD account's already-rendered scorecard
    must NOT remain visible under the new account — rejecting a
    stale RESPONSE writes nothing, but it does not by itself
    clear a scorecard that already rendered. Assert the screen
    shows NO trace of A's badges/characters after switching to
    B (or signing out): the scorecard boxes are empty/neutral
    until B's fresh load renders B's data — AND the check goes
    BEYOND badges/characters: A's profile NAME
    (`home-profile-name` back to "Your profile", other-name
    and other-bio empty), A's INVITE controls
    (`profile-other-invite` empty — no campaign dropdown or
    Invite button for A's campaigns under B), and the
    viewed-profile SELECTION (`viewedProfileId` null, so the
    page is not still showing A's profile as the viewed
    profile). The auth listener's `clearRenderedScorecard()`
    is what does this; a pass that only checks 'the stale load
    wrote nothing' while A's badges stay on screen is a FAIL,
    and so is a pass where the boxes are empty but A's name,
    bio, or invite controls are still showing. After a TOKEN
    REFRESH (same account), the good render must STAY —
    clearing on refresh would blank a good scorecard on an
    hourly token rotation, and is a separate fail. This is NOT in conflict with the
    delayed-refetch rule above ('the old scorecard stays'): that
    rule is the TOKEN REFRESH case; the switch/sign-out case
    clears by design, and the fresh-sign-in case clears on the
    sign-out leg and re-renders on the sign-in leg. How to delay a
    response: in the console, wrap `db.rpc` for
    `get_profile_scorecard` with a 3-second delay BEFORE
    starting the load (restore the wrapper afterwards); the
    delay must apply to the exact fetch under test (initial or
    refetch), not to every RPC at once.
- PRESERVE FIRST RENDER (fourth hold review, 2026-12-06; split
  by the fifth, 2026-12-06, so the two branches are tested
  separately): (a) REFRESH FAILURE WITH A VALID SESSION: with a
  good scorecard on screen for your own profile and the session
  still valid, force the refetch to fail WITHOUT touching the
  session (block the scorecard RPC in devtools — do NOT revoke
  the session, which would exercise the stale-session guard
  instead of this branch) after a recheck award — the rendered
  scorecard must STAY, with no error placeholder replacing it.
  (b) INITIAL FAILURE, NO GOOD SCORECARD: reload with the
  scorecard RPC blocked from the start: the INITIAL load failure
  DOES show the neutral "Could not load the game record. Try
  again later." placeholder.
- RENDER FIRST + FIRE-AND-FORGET: the scorecard renders before the
  achievement calls return — a slow `check_achievements` must not
  delay the profile appearing. `noteAchievements` returns
  immediately: campaign actions do not wait on the achievement
  RPCs. In the console, confirm `db.rpc("check_achievements")`
  and `db.rpc("recheck_achievements")` both return objects with
  a `.catch` function (supabase-js@2 thenable) — the
  fire-and-forget `.catch()` dispatch the draft relies on.

### Step 5 — Report
Report to Nathan: clone refresh result, chunk-1 apply result,
probe results per badge (including every negative test),
backfill freeze time + dry-run counts vs the per-section ACTUALS
from `achievement_backfill_runs` (inserted events and new awards,
not pre-insert checks or cumulative totals), idempotency re-run
result (all-zero run row), and the app smoke result.
Production run needs his explicit go-ahead after that report —
same rule as Phase B.

## 4. Files

- [achievement-tracker-wave1-chunk1.sql](sandbox://workspace/dnd-hub/migrations/achievement-tracker-wave1-chunk1.sql)
- [achievement-backfill-wave1.sql](sandbox://workspace/dnd-hub/migrations/achievement-backfill-wave1.sql)
- [achievement-tracker-design.md](sandbox://workspace/dnd-hub/achievement-tracker-design.md) (updated: Q1 locked, wave counts corrected 14/7, a_story_worth_playing deferred, eighth-hold lock-order + backfill-integrity fixes)
