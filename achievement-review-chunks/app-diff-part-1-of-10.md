# Achievement Tracker — Wave 1 app diff + clone test plan

Status: **DRAFT for Nathan + reviewer review. Nothing built, migrated,
or deployed.** Companion to:
- `achievement-tracker-design.md` (all 9 decisions locked)
- `migrations/achievement-tracker-wave1-chunk1.sql` (the migration)
- `migrations/achievement-backfill-wave1.sql` (backfill, separate file)

## 1. Why the app diff is small

Wave 1 emission is **trigger-based**: the migration adds triggers on
`characters`, `character_changes`, `quests`, `campaigns`, `stories`,
`parties`, `party_members`, `campaign_invites`, `campaign_ratings`,
and `story_ratings`. Those triggers call the security-definer
`record_achievement_event()`, which inserts the event and evaluates
it in the same transaction. SEVEN existing RPC bodies are
rewritten: `respond_campaign_invite` (chunk-1 §5b, fourth hold
review, 2026-12-06) — a verbatim copy of `profile-friends.sql`
plus the `membership_created` flag and the upfront sorted
advisory locks, with a re-diff warning in the migration — and
`create_party_campaign` + `set_party_active_campaign` (chunk-1
§5c/§5d, seventh hold review, 2026-12-06) — verbatim copies of
`table-model-phase-b.sql` plus the two-phase story-switch
pre-lock (eighth hold review, 2026-12-06: phase R source rows,
phase E emitter lock + recipients; create INSERTs the new
campaign before the old campaign's completion block, set verifies
its destination before locking it), with a re-diff warning in the
migration — and `set_campaign_complete` (chunk-1 §5e, tenth hold
review, 2026-12-07) plus the three spell RPCs
`spend_spell_slot` + `log_cantrip_cast` + `log_ritual_cast`
(chunk-1 §5f, tenth hold review, 2026-12-07), verbatim copies
with their lock-order CHANGEs. The capture-and-diff for all
seven is a GATE BEFORE
chunk 1 is applied (Step 0b), not a check under 'Apply chunk 1'.
No OTHER RPC body is rewritten, so there is no other hand-copied
body to drift out of sync. (Tenth hold review, 2026-12-07: the
old "spend_spell_slot untouched" claim is retired — the spell
RPCs ARE rewritten in §5f, because their trigger could not fix
an order the RPCs had already broken; see §1's rewritten list.)

That leaves exactly two app changes:

### 1a. Display wording — `ACHIEVEMENT_DEFS` in `app.js`

The badge grid, popup, and scorecard read are unchanged. Only the
`how` text (and one `unit`) changes so the popup tells the truth
about the locked rules:

| Key | Change |
|---|---|
| `treasure_hunter` | `how`: "Save up 500 gold on one character. Higher tiers land every 500 gold, up to 10,000 gold." Add `unit: "gold"` so tier labels read "500 gold", "1000 gold". State the 10,000 cap in the popup (review fix). |
| `table_regular` | `how`: "Complete 3 stories at the same table." (was "multiple stories") |
| `character_for_every_occasion` | `how`: "Create characters from 3 different classes." (was "several different classes") — see assumption A1 below. |
| `first_review` | `how`: "Rate a story or campaign you played." (was "Rate a campaign you played" — Decision 6: either counts) |
| `the_story_continues` | `how`: "Finish a story, then start the next story at the same table with at least 2 of the same players." |

`a_story_worth_playing` is DEFERRED (seventh hold review,
2026-12-06): its definition is inactive in wave 1 and no event
is emitted for it, so its existing `ACHIEVEMENT_DEFS` line stays
as display-only text — it can never appear in the earned-only
grid. No other `ACHIEVEMENT_DEFS` lines change. `achievementTierLabel`
already handles tiered labels: questing ("5 quests completed"),
seasoned ("Level 10"), and now treasure ("500 gold") via `unit`.

### 1b. Safety-net call — `recheck_achievements()` only

`app.js` calls `db.rpc("check_achievements")` in two places:
`loadProfileRecord()` (profile load, line 3751) and
`noteAchievements()` (campaign events, line 4180). Both gain a
`recheck_achievements()` call — but NOT by blocking on it. There is
NO `reconcile_achievements()` any more — the second hold review
(2026-12-06) deleted it outright, so nothing here chains onto it
and no "recovery" is attempted from source tables.

`recheck_achievements()` re-evaluates the caller's own events from
the last 7 days (bounded, 1–30 days). It is idempotent — awards use
`ON CONFLICT DO NOTHING` — so calling it on every profile load is
safe. It covers a missed insert-time evaluation. It CANNOT recover
an event a disabled trigger never recorded, and nothing else tries
to: a missing event stays missing unless authoritative evidence
reconstructs it (the backfill, with its provable-only rules). It is
strictly event-only: even Treasure Hunter reads the balance from
the event payload (`gold_to`), never the live balance (third hold
review, 2026-12-06).

#### Profile load — render first, stale-guarded, own-profile-only refresh

`loadProfileRecord()` is split: the scorecard fetch + render moves
into a new `refreshProfileScorecard(target, gen, auth, myId)` that NEVER calls
`check_achievements()` or `recheck_achievements()`. That split is
the non-recursion guarantee — the old draft called a
`loadProfileScorecard()` that does not exist in `app.js` (only
`loadProfileRecord()` does, and it re-runs the check, so refreshing
through it would loop back into the achievement calls).

Third hold review (2026-12-06) changes, all in this subsection:
- **Render first.** The scorecard fetch + render runs BEFORE
  `check_achievements` / `recheck_achievements`, not after. Recovery
  never blocks or delays the initial render.
- **Stale-profile guard.** A request-generation token
  (`profileLoadGen`, bumped on every `loadProfileRecord()` call) is
  captured at load start and checked after every await, and
  `refreshProfileScorecard` re-checks it (plus the target) before
  rendering AND before writing the error placeholder. A load that
  finishes after the user navigated to another profile — or signed
  out — renders nothing and blanks nothing.
- **Own-profile-only refresh.** The conditional refetch runs only
  when the profile on screen is the CALLER's own: recheck awards
  the caller, so a new award cannot change someone else's
  scorecard.

Fourth hold review (2026-12-06) changes, all in this subsection:
- **Session-boundary guard (the load-bearing fix).** The third
  hold's generation + target checks are NOT enough on their own:
  a caller-ID check after `await` in `loadProfileRecord` is too
  late, because the helper (`refreshProfileScorecard`) writes
  first. `refreshProfileScorecard(target, gen, authGen, myId)` now
  takes the AUTH GENERATION captured at load start and checks it
  INSIDE the helper, after the `await` and BEFORE any DOM write or
  `scorecardData` assignment — including before the error
  placeholder. A load started as user A that resolves after user
  B signs in writes nothing. `signOut()` bumps `profileLoadGen`
  as a belt (its reload kills in-flight loads anyway); the
  auth-generation check is what actually covers a sign-in that
  replaces `currentUser` without a reload.

Fifth hold review (2026-12-06) changes, all in this subsection:
- **The session id is a REAL auth generation, not the user id.**
  The fourth hold passed `currentUser.id` as `sessionId` — that
  is an ACCOUNT id, not a session: the same account signing in
  again (a replacement session, e.g. after `refreshSession()` or
  a token refresh) keeps the same id, so a response from the OLD
  session still passed. The fix is a counter, `authGen`, owned
  by ONE listener, `db.auth.onAuthStateChange`, registered once
  in `initDb()` right after `createClient` (before any session
  restore runs in `initApp`). It bumps on `SIGNED_IN`,
  `SIGNED_OUT`, `TOKEN_REFRESHED`, `USER_UPDATED`, and
  `PASSWORD_RECOVERY` — every event that replaces the session —
  and on each bump it also bumps `profileLoadGen`, so pending
  profile loads go stale at the same moment. It does NOT bump
  on `INITIAL_SESSION`: that event is the session loads start
  from, captured at load time. The counter is the generation;
  NO token string is ever stored, compared, or logged — the
  access token is never used as an identifier. `loadProfileRecord`
  captures `authGen` at load start and passes it (with the user
  id, kept as a second, account-level check) to
  `refreshProfileScorecard`, which checks BOTH inside the helper
  after its await, and the caller re-checks both after every
  achievement await before continuing. A `TOKEN_REFRESHED` bump
  can also fire on the hourly automatic refresh with no user
  action: that only makes an in-flight load stale and the next
  load re-renders — fail-closed, never a wrong paint.
- **Preserve the first render is keyed to the auth generation
  too.** `goodScorecardAuth` (and `goodScorecardUser`) record
  the generation + account that rendered; a failed optional
  refresh for a DIFFERENT generation never counts as "already
  rendered for this session".
- **Preserve the first successful render.** An OPTIONAL refresh
  (the post-recheck refetch) must never replace a good scorecard
  with an error placeholder: if the scorecard already rendered
  for this target + session and the refetch fails, the helper
  returns silently and the rendered scorecard stays. The error
  placeholder is written ONLY when the INITIAL load fails — and
  it is neutral ("Could not load the game record. Try again
  later."), not a claim about a database update.
- **Legacy badges are same-visit, not next-visit (decided).**
  `check_achievements()` was ignored (`chk` never read), so a
  legacy badge it awarded on this load only appeared on the NEXT
  visit. That is fixed, not documented away: `check_achievements`
  returns the same shape as `recheck_achievements` — a jsonb
  array of newly awarded `[{key, tier}]` (verified in
  `migrations/profile-friends.sql`: it builds `v_new` from
  `ON CONFLICT DO NOTHING ... RETURNING`, exactly like the
  evaluator) — so its return IS a reliable completion signal.
  The two signals are coalesced into ONE guarded own-profile
  refresh after both calls finish, instead of two refetches.
  (The campaign-event path still has no refresh — no scorecard
  is visible there — so a badge earned mid-campaign appears on
  the next profile load. That is the only next-visit case left,
  and it is documented here, not hidden.)
- **Call sites inspected (fourth hold review).** `loadProfileRecord`
  has exactly ONE call site, `showProfilePanel()` (`app.js`
  line 3419), which does NOT await it — the profile path is
  already effectively background from the caller's perspective,
  so there is no call site to change. The `await`s inside
  `loadProfileRecord` only gate the conditional refresh, never
  the render (render-first). Do NOT detach it further: the
  gen/session guards belong to the same invocation's checks.

```js
// One generation counter for profile loads. Every loadProfileRecord()
// call bumps it; every async step afterwards checks it. A render (or
// an error placeholder) from an older generation is stale — the user
// has navigated to another profile or signed out — and is dropped.
// profileLoadGen is ALSO bumped in signOut() (fourth hold review,
// 2026-12-06) as a belt; the reload there kills in-flight loads
// anyway. The auth-generation check below is the load-bearing guard.
var profileLoadGen = 0;

// AUTH GENERATION (fifth hold review, 2026-12-06). NOT the user id:
// the same account re-signing in keeps its id, so an id cannot tell
// an old session's response from a new session's. authGen is a
// counter bumped by ONE onAuthStateChange listener (registered in
// initDb(), right after createClient, before initApp's session
// restore) on every event that replaces the session: SIGNED_IN,
// SIGNED_OUT, TOKEN_REFRESHED, USER_UPDATED, PASSWORD_RECOVERY.
// It does NOT bump on INITIAL_SESSION — that is the session loads
// start from. No token string is ever stored, compared, or logged.
// Each bump also bumps profileLoadGen, so pending profile loads go
// stale at the same moment the session changes.
var authGen = 0;
function initAuthGenListener() {
  if (!db || !db.auth || typeof db.auth.onAuthStateChange !== "function") return;
  db.auth.onAuthStateChange(function (event, session) {
    if (event === "SIGNED_IN" || event === "SIGNED_OUT"
        || event === "TOKEN_REFRESHED" || event === "USER_UPDATED"
        || event === "PASSWORD_RECOVERY") {
      // SEVENTH HOLD REVIEW (2026-12-06): the generation bumps
      // above stop a STALE response from writing, but they do not
      // clear a scorecard that ALREADY rendered. Without this,
      // A's rendered scorecard stays on screen under B's session
      // until B's fresh load replaces it — A's badges visible to
      // B's session. On any account change (sign-out, or sign-in
      // as a different account), clear the rendered scorecard
      // NOW; the fresh load under the new session renders the new
      // account's data. TOKEN_REFRESHED / USER_UPDATED /
      // PASSWORD_RECOVERY keep the same account, so they do NOT
      // clear: the rendered scorecard is still that account's,
      // and clearing it would blank a good render on an hourly
      // refresh.
      var prevId = currentUser ? currentUser.id : null;
      authGen++;
      profileLoadGen++; // invalidate pending profile loads, same moment
      if (session && session.user) currentUser = session.user;
      else if (event === "SIGNED_OUT") currentUser = null;
      if (event === "SIGNED_OUT"
          || (session && session.user && sess