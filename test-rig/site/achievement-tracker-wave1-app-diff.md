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
      // SIXTEENTH HOLD REVIEW (2026-12-07): compare against
      // goodScorecardUser, NOT currentUser.id. The listener and
      // the app's own sign-in code BOTH write currentUser, so if
      // the app assigns first, prevId already equals the new id
      // and clearRenderedScorecard() never runs. goodScorecardUser
      // is written ONLY by the render path (refreshProfileScorecard
      // sets it to the account that rendered; clearRenderedScorecard
      // resets it), so it is the honest record of whose scorecard
      // is actually on screen. prevId is kept only for the
      // fresh-load trigger below.
      var prevId = currentUser ? currentUser.id : null;
      var prevRenderedUser = goodScorecardUser;
      authGen++;
      profileLoadGen++; // invalidate pending profile loads, same moment
      if (session && session.user) currentUser = session.user;
      else if (event === "SIGNED_OUT") currentUser = null;
      if (event === "SIGNED_OUT"
          || (session && session.user && session.user.id !== prevRenderedUser)) {
        clearRenderedScorecard();
        // SIXTEENTH HOLD REVIEW (2026-12-07): a fresh load after
        // a console sign-in as B. showProfilePanel() only runs on
        // navigation, so nothing used to trigger a load after a
        // console sign-in — the cleared scorecard stayed blank
        // until the user navigated away and back. If the profile
        // panel is open (activeProfilePanel === "profile") and an
        // account had been rendered or signed in before, load
        // fresh under the new session now. viewedProfileId was
        // cleared by clearRenderedScorecard(), so the load targets
        // the new account's own profile. On a first-ever sign-in
        // (prevRenderedUser and prevId both null) there is no
        // stale render to replace, so no load is forced here —
        // navigation loads as normal.
        if (session && session.user
            && (prevRenderedUser !== null || prevId !== null)
            && typeof activeProfilePanel !== "undefined"
            && activeProfilePanel === "profile") {
          loadProfileRecord();
        }
      }
    }
  });
}
// Call once, in initDb() right after createClient:
//   initAuthGenListener();
// initDb() already returns early if db exists, so the listener is
// registered exactly once even if initDb() is re-entered.
// CONSOLE HANDLE (sixteenth hold review, 2026-12-07): app.js is
// wrapped in an IIFE, so its `var db` is NOT global — verified
// in live app.js (line 10, classic script at index.html:1899,
// no window.db anywhere). Every Step 4 console test that calls
// `db.auth.*` / `db.rpc(...)` would throw ReferenceError.
// initDb() therefore also sets `window.db = db;` right after
// createClient (the anon client already embedded in the page;
// no secret is exposed — it is the same client the app uses).
// Step 4 snippets use `window.db` and assert it exists first:
//   if (typeof window.db !== "object") throw new Error("window.db missing");

// Last target + auth generation + account that rendered
// successfully. A failed OPTIONAL refresh (post-recheck refetch)
// must not clobber it — see the error branch below (fourth hold
// review, 2026-12-06; keyed to the auth generation by the fifth,
// 2026-12-06, so a different session never inherits "rendered").
var goodScorecardTarget = null;
var goodScorecardAuth = null;
var goodScorecardUser = null;

// Clear an already-rendered scorecard (seventh hold review,
// 2026-12-06; SCOPE CORRECTED by the thirteenth hold review,
// 2026-12-07). Called by the auth listener on an account change:
// the old account's rendered badges must not stay visible under
// the new account's session. The seventh-hold version cleared
// only the data, the good-render markers, and the four scorecard
// boxes — but refreshProfileScorecard() also writes the profile
// NAME and BIO and calls renderProfileInvite(), and the viewed
// profile selection (viewedProfileId) still pointed at the old
// account's profile. Clearing four boxes left the old name, bio,
// invite controls, and viewed selection on screen under the new
// session. This version clears ALL of it: data, markers, boxes,
// name/bio text, the invite box, and the viewed-profile
// selection (reset to null, i.e. own profile — the fresh load
// under the new session re-renders). It does NOT write the error
// placeholder: a cleared scorecard is a neutral empty state,
// not a failed load.
function clearRenderedScorecard() {
  scorecardData = null;
  goodScorecardTarget = null;
  goodScorecardAuth = null;
  goodScorecardUser = null;
  viewedProfileId = null;
  ["achievements", "completed", "levels", "characters"].forEach(function (n) {
    var box = $("scorecard-" + n);
    if (box) box.innerHTML = "";
  });
  var nameEl = $("home-profile-name");
  if (nameEl) nameEl.textContent = "Your profile";
  var otherName = $("profile-other-name");
  if (otherName) otherName.textContent = "";
  var otherBio = $("profile-other-bio");
  if (otherBio) otherBio.textContent = "";
  var inviteBox = $("profile-other-invite");
  if (inviteBox) inviteBox.innerHTML = "";
}

// Scorecard-only fetch + render. No achievement calls in here, so
// calling it again after a recheck cannot loop back into the check.
// STALE GUARD (third hold review, 2026-12-06; session check added
// by the fourth, 2026-12-06; REAL auth generation by the fifth,
// 2026-12-06): before rendering AND before writing the error
// placeholder, it checks that this call's generation is still
// current, that the AUTH GENERATION is still the one that started
// this load (auth, captured in loadProfileRecord), that the account
// is still the one that started it (myId), AND that target is still
// the profile being viewed. The checks must live HERE, inside the
// helper: a caller-side check after `await` in loadProfileRecord
// is too late, because this helper is the thing that writes — a
// load started as A that resolves after B signs in, or after A
// gets a replacement session, must write nothing, even if the
// generation was never bumped.
async function refreshProfileScorecard(target, gen, auth, myId) {
  var res;
  try {
    res = await db.rpc("get_profile_scorecard", { p_user_id: target });
  } catch (e) { res = { error: e }; }
  // SIXTEENTH HOLD REVIEW (2026-12-07): this helper returns a
  // boolean — false means the load was DROPPED as stale (a newer
  // load started, or the session/account changed), true means it
  // rendered, wrote the error placeholder, or preserved an
  // already-good render. loadProfileRecord() uses the false
  // return to retry the INITIAL load once when the account is
  // unchanged (below): a TOKEN_REFRESHED / SIGNED_IN bump must
  // not leave a blank scorecard with nothing to reload it.
  if (gen !== profileLoadGen) return false; // stale: a newer load started
  if (auth !== authGen) return false; // stale: session replaced (sign-out, switch, refresh)
  // Session boundary: the user who started this load is no longer
  // signed in (signed out, or another account signed in). Never
  // write another session's profile data — or its error box — into
  // this DOM. This check runs before ANY write below.
  if (!currentUser || currentUser.id !== myId) return false;
  if (target !== (viewedProfileId || currentUser.id)) return false; // viewing someone else now
  if (res.error || !res.data) {
    // Preserve the first successful render (fourth hold review,
    // 2026-12-06; keyed to auth generation by the fifth): if this
    // target already rendered for THIS session and account, a
    // failed OPTIONAL refresh keeps the good scorecard on screen
    // and writes nothing. The error placeholder is only for an
    // INITIAL load failure, when there is nothing good to
    // preserve — and it is neutral, not a claim about a database
    // update that may or may not have happened.
    if (goodScorecardTarget === target && goodScorecardAuth === auth && goodScorecardUser === myId) return true;
    ["achievements", "completed", "levels", "characters"].forEach(function (n) {
      var box = $("scorecard-" + n);
      if (box) box.innerHTML = '<p class="empty">Could not load the game record. Try again later.</p>';
    });
    return true;
  }
  scorecardData = res.data;
  goodScorecardTarget = target;
  goodScorecardAuth = auth;
  goodScorecardUser = myId;
  if (viewedProfileId) {
    var nameEl = $("home-profile-name");
    if (nameEl) nameEl.textContent = scorecardData.display_name || "Profile";
    var otherName = $("profile-other-name");
    if (otherName) otherName.textContent = scorecardData.display_name || "Player";
    var otherBio = $("profile-other-bio");
    if (otherBio) otherBio.textContent = scorecardData.bio || "";
  }
  renderProfileInvite();
  renderScorecardAchievements();
  renderScorecardCompleted();
  renderScorecardLevels();
  renderScorecardCharacters();
  return true; // rendered (sixteenth hold review: the success path
  // must return true too, or loadProfileRecord() would treat a
  // good render as dropped and retry it).
}

async function loadProfileRecord() {
  if (!currentUser) return;
  var target = viewedProfileId || currentUser.id;
  var myId = currentUser.id;
  var gen = ++profileLoadGen;
  var auth = authGen; // REAL auth generation (fifth hold review,
  // 2026-12-06): NOT the user id — a replacement session for the
  // same account bumps authGen via onAuthStateChange, so an old
  // session's response can no longer pass. Passed to the helper,
  // which checks it inside, after its await, before any write.
  // RENDER FIRST (third hold review, 2026-12-06): the scorecard
  // fetch + render does not wait on check/recheck. Recovery runs
  // after the render, in the background — a slow or failing
  // achievement call must never delay or block the profile.
  // RETRY ONCE ON A DROPPED INITIAL LOAD (sixteenth hold review,
  // 2026-12-07): any SIGNED_IN or TOKEN_REFRESHED bump (some
  // supabase-js versions re-fire SIGNED_IN on tab refocus) kills
  // an in-flight initial load — the guard above drops it, and
  // nothing used to reload, so the user saw a blank scorecard.
  // Keep the guard, but if the helper reports the load dropped
  // (false) AND the account is unchanged (same user id — a
  // refresh or a re-fire, not a switch), retry the initial load
  // ONCE with a fresh generation. An account change never
  // retries: the new account's load comes from the listener's
  // fresh-load trigger (initAuthGenListener) or navigation.
  var rendered = await refreshProfileScorecard(target, gen, auth, myId);
  if (!rendered && currentUser && currentUser.id === myId) {
    gen = ++profileLoadGen;
    auth = authGen;
    rendered = await refreshProfileScorecard(target, gen, auth, myId);
  }
  if (gen !== profileLoadGen || auth !== authGen || !currentUser || currentUser.id !== myId) return;
  // Returned RPC error vs thrown exception are different things:
  // db.rpc resolves with { error } on a PostgREST error and throws
  // only on a transport failure. Both mean "no new awards" here,
  // and neither blocks anything — the scorecard already rendered.
  var chk;
  try { chk = await db.rpc("check_achievements"); } catch (e) { chk = { error: e }; }
  if (gen !== profileLoadGen || auth !== authGen || !currentUser || currentUser.id !== myId) return;
  // Recheck AFTER the first fetch: it can award from recent events
  // the first fetch predates.
  var re = null;
  try { re = await db.rpc("recheck_achievements"); } catch (e) { re = { error: e }; }
  // ONE coalesced, guarded, own-profile-only refresh (fourth hold
  // review, 2026-12-06): re-read the scorecard AT MOST ONCE per
  // profile load, and ONLY when EITHER call actually returned a
  // new award AND the profile on screen is the caller's own AND
  // the generation, auth generation, and account are still this
  // load's. The legacy
  // check's return is a reliable signal — check_achievements
  // returns the same newly-awarded [{key, tier}] array as recheck
  // (verified in profile-friends.sql) — so a legacy badge earned
  // on this load refreshes in the same visit instead of waiting
  // for the next one; the old code ignored chk entirely. A recheck
  // award is honoured even if check_achievements above returned
  // an error, and vice versa — the two calls are independent, and
  // nothing chains the refresh onto a second call's success. The
  // refresh goes through refreshProfileScorecard, which never calls
  // an achievement RPC, so it cannot recurse; the generation +
  // auth-generation + account checks inside it drop the refresh if
  // the user navigated away, switched accounts, or got a
  // replacement session while the calls ran.
  var chkAwarded = !chk.error && Array.isArray(chk.data) && chk.data.length > 0;
  var reAwarded = !re.error && Array.isArray(re.data) && re.data.length > 0;
  if ((chkAwarded || reAwarded)
      && currentUser && target === currentUser.id
      && gen === profileLoadGen && auth === authGen && currentUser.id === myId) {
    await refreshProfileScorecard(target, gen, auth, myId);
  }
}
```

#### Campaign events — truly fire-and-forget, no refresh

`noteAchievements()` fires both RPCs without awaiting either, so it
returns immediately and no hook point blocks on the achievement
calls (third hold review, 2026-12-06). The 7 existing call sites
keep their `await noteAchievements()` — awaiting a non-promise
resolves at once, so no call site changes. No scorecard is visible
on the campaign screens, so there is nothing to refresh here — the
refresh lives only in the profile path above. The two RPCs run
concurrently; they are independent (the old-7 state scan vs
recent-event replay) and both are idempotent, so ordering between
them does not matter. No call site depends on the check having
completed before proceeding (verified: the sites await it and then
move on to navigation / notification reloads, none of which reads
awards), so fire-and-forget loses nothing.

Dispatch is verified by CONSUMPTION, not by `.catch` on the
builder — CORRECTED (fourteenth hold review, 2026-12-07): the
eleventh-hold requirement that `db.rpc()` itself expose
`.catch()` is REMOVED. The implementation relies on
`Promise.resolve()` consuming a thenable, so whether the
builder's own return has `.catch` is irrelevant — and §6k1
already tests exactly that behaviour (a `.then()`-only stub
whose `.then` records consumption, plus a synchronous-throw
stub). Requiring `typeof db.rpc(...).catch === "function"`
contradicted the implementation it was meant to verify. The
try/catch belt still covers a SYNCHRONOUS throw from
`db.rpc()` itself (client misconfigured), which no `.catch`
could ever see.

```js
// Fire-and-forget: returns immediately; both RPCs run in the
// background and their results are ignored. A returned { error }
// and a thrown exception are both just "no awards" — the .catch
// swallows transport failures so nothing rejects unhandled.
// FOURTEENTH HOLD REVIEW (2026-12-07): the eleventh-hold
// requirement that db.rpc() itself expose .catch() is REMOVED
// — the implementation relies on Promise.resolve() consuming
// the thenable, and §6k1 tests that behaviour directly (a
// .then()-only stub + a synchronous-throw stub). Whether the
// builder's return has .catch is irrelevant now.
// The try/catch belt is for a synchronous throw from
// db.rpc() itself, which .catch could never see.
// Twelfth hold review (2026-12-07): each RPC gets its OWN
// helper with its OWN try/catch and its OWN .catch() guard, so
// a first builder that lacks .catch() (or throws synchronously)
// cannot swallow the second call. The two dispatches are
// independent: either may fail without suppressing the other.
// THIRTEENTH hold review (2026-12-07): the twelfth-hold form
// still did nothing with a return that has .then() but lacks
// .catch() — and if such a return starts the request only when
// consumed, the RPC would NEVER EXECUTE. Promise.resolve()
// assimilates the thenable (consuming it, so the request
// starts) and returns a real promise, whose .catch() always
// exists; the try/catch still contains a synchronous throw
// from makeRpc() itself.
function fireAchievementRpc(makeRpc) {
  try {
    Promise.resolve(makeRpc()).catch(function () {});
  } catch (e) {}
}
function noteAchievements() {
  if (!configured || !currentUser) return;
  fireAchievementRpc(function () { return db.rpc("check_achievements"); });
  fireAchievementRpc(function () { return db.rpc("recheck_achievements"); });
}
```

`signOut()` invalidation (fourth hold review, 2026-12-06; auth
generation by the fifth, 2026-12-06): bump the generation before
signing out, so any profile load still in flight is stale by the
time it resolves. The reload that follows kills in-flight loads
anyway; this is a belt. The auth-generation check inside
`refreshProfileScorecard` is the load-bearing guard for a sign-in
that replaces `currentUser` without a reload — and `authGen`
itself is bumped by the `onAuthStateChange` listener on
`SIGNED_OUT`, NOT by hand in `signOut()`: the listener is the
single owner of the generation, so a sign-out that never reaches
the listener (or a session replaced by a token refresh) still
invalidates pending loads.

```js
async function signOut() {
  profileLoadGen++; // invalidate pending profile loads (belt; reload follows)
  try { await db.auth.signOut(); } catch (e) {}
  // ... rest unchanged, including location.reload()
}
```

`check_achievements` itself is NOT modified in wave 1; the old 7
badges keep their exact current behaviour.

### 1c. Deliberately NOT in wave 1

- **"Achievement earned!" toast.** The evaluator returns newly earned
  `[{key, tier}]`, but triggers do not return values to the app, so
  there is nothing to toast from yet. Badges earned on the profile
  path appear on the SAME visit, via the coalesced refresh (§1,
  checklist 6j) — the "next profile load" line this bullet used
  to carry contradicted §1b and 6j and is corrected here
  (sixteenth hold review, 2026-12-07). Only the campaign-event
  path stays next-visit: a badge earned mid-campaign, where no
  scorecard is visible, appears on the next profile load. A toast
  needs a "recent awards" read — a small follow-up, not a
  wave-1 blocker.
- **Boss checkbox, `rolls.natural` save, combat-outcome call.** Wave 2.
- **Moving the old 7 into `achievement_definitions`.** Optional later
  pass; do not churn working code to prove a point.

## 2. Reviewer checklist (things to verify before clone-testing)

1. **Partial unique index + ON CONFLICT.** `achievement_events` uses
   a partial unique index (`where idempotency_key is not null`) and
   `record_achievement_event` names the predicate in its
   `ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL`
   clause. Without the predicate Postgres rejects the statement.
2. **Evaluator has no per-badge branches.** Dispatch is on
   `rule_type` (+ `state_rule` for the four named state checks).
   `state_rule` values are a closed enum; a new one is a deliberate
   evaluator extension, not a per-badge `if`.
3. **Treasure Hunter reads the event payload, never live state.**
   The `threshold` branch reads `gold_to` from the gold event's
   payload (the balance at the moment it changed) — there is NO live
   `max(characters.gold)` read anywhere in the evaluator, and
   `value_source = 'max_gold_on_hand'` is retired (validator +
   post-check reject it). Tiers are every multiple of 500 up to
   `tier_cap` 10,000. Awards never revoke on spending. Recheck is
   strictly event-only: a balance that reached 500 GP with no gold
   event earns nothing on recheck (third hold review, 2026-12-06).
4. **Trigger lock safety — corrected twice.** The old "triggers take
   no locks" claim was WRONG and is withdrawn:
   `record_achievement_event()` takes a per-user advisory lock
   (`pg_advisory_xact_lock` on `'achievement:<user_id>'`) for EVERY
   recipient, so a multi-recipient emitter DOES take locks. The
   deadlock rule is the ORDER, for the WHOLE TRANSACTION, not per
   emitter: every advisory lock in a transaction is taken in
   ascending `user_id` order (`ORDER BY user_id` in
   `trg_achievement_quest_done`,
   `trg_achievement_campaign_completed`, and
   `trg_achievement_story_started`, plus the story-rating trigger's
   rater + author pair, sorted by `user_id` — third hold review,
   2026-12-06). SIXTH HOLD REVIEW (2026-12-06): per-emitter
   sorting alone is NOT enough for a transaction that runs TWO
   emitters — end-and-switch (`create_party_campaign` /
   `set_party_active_campaign` with `p_old_action = 'end'`) completes
   the predecessor and then activates the new campaign in one
   transaction, and the activation recipients are not known when
   the completion emitter locks. Every multi-recipient emitter
   therefore takes a single transaction-scoped EMITTER LOCK
   (`achievement:emitter`) FIRST, via
   `achievement_lock_recipients()`, which takes the emitter lock
   and then the emitter's FULL recipient list, sorted, before
   recording anything — so the full recipient order is
   established before the first live emitter acquires its locks.
   Single-recipient emitters never take the emitter lock. The story_started trigger emits the roster ONLY, in ONE
   ascending pass (seventh hold review, 2026-12-06 — the author
   event is deferred, so the roster is the whole recipient list;
   the fifth-hold "one pass over roster ∪ {author}" is retired
   with it). The copy trigger is gone, so there is no
   copy-second path. EIGHTH HOLD REVIEW (2026-12-06): the
   pre-lock is TWO PHASES — phase R (source rows only) and phase
   E (emitter lock + recipients). `create_party_campaign` locks
   the old campaign row, INSERTs the new campaign (which locks
   its row), then takes phase E, and only then does the
   completed_at UPDATE fire the completion emitter — no emitter
   or recipient lock is taken before the new campaign row exists
   and is locked. `set_party_active_campaign` verifies the
   destination belongs to the locked party BEFORE locking it
   (check, lock, re-check under lock). Quest completion nests campaign completion: the
   quest trigger locks its campaign row FOR UPDATE first (eighth
   hold review, 2026-12-06 — campaign row before any achievement
   lock, the same order as the story switch), then locks the
   quest's members (sorted), then
   `maybe_auto_complete_campaign` sets `completed_at` and the
   campaign-completed trigger re-locks the SAME members in the SAME
   order, in the SAME transaction — advisory xact locks are
   re-entrant within a transaction, so the nested completion cannot
   deadlock against the quest that caused it. CORRECTION (third hold
   review, 2026-12-06): the "achievement work never locks a source
   row" claim was also wrong. The story_started trigger's
   `first_started_at` UPDATE locks the newly active campaign's row —
   the tracker's ONLY source-row lock, a single row that always
   follows that campaign's OWN party row lock (Phase B party-first
   order; one party per campaign), so it cannot deadlock against
   another party's chain.
5. **Trigger firing order on quests.** `achievements_quest_done`
   (alphabetically before `quests_auto_complete_campaign`) fires
   first; the auto-complete trigger then sets `completed_at`, which
   fires `achievements_campaign_completed`. Order does not affect
   correctness either way.
6. **`story_started` timing (verified in source).**
   `create_party_campaign` inserts `campaign_members` BEFORE
   updating `parties.active_campaign_id`, but
   `set_party_active_campaign` updates the party FIRST and inserts
   members after. The `story_started` snapshot therefore reads the
   new roster from `party_members` (correct on both paths) and the
   predecessor roster from `campaign_members` — it never reads the
   new campaign's `campaign_members` at trigger time. If either RPC
   is ever reordered, the snapshot still holds because it does not
   depend on that insert.
6b. **Snapshot payloads + resume rule.** `campaign_completed` carries
   `role` (from `campaign_members.role`) and `member_count` at
   completion time, and the trigger also writes the roster + roles
   into `campaign_completion_snapshots`. `story_started` carries
   `predecessor_members`, `predecessor_roles`, `new_members`, and
   `overlap` — the predecessor roster comes from the snapshot row,
   never from live `campaign_members`, and the predecessor is the
   campaign active immediately before the switch
   (`old.active_campaign_id`). A switch back to a campaign whose
   `first_started_at` is already set is a RESUME: no
   `story_started` event at all, even with overlap ≥ 2. The
   evaluator reads only the payload for `both_sides` /
   `table_regular` / `story_continues`. A later roster change
   cannot rewrite history. AMBIGUOUS PRE-LAUNCH (third hold review,
   2026-12-06): a campaign created before
   `achievement_tracker_launch.launched_at` with `first_started_at`
   still NULL gets its start recorded with NO predecessor —
   `the_story_continues` cannot fire from it. Only a post-launch
   campaign, whose first activation the trigger witnesses, gets a
   predecessor. SEVENTH HOLD REVIEW (2026-12-06): roster events
   carry `author_id` NULL — the roster event is for
   `the_story_continues` only and can never earn
   `a_story_worth_playing`, which is deferred and inactive in wave
   1. There is NO author event anywhere (the sixth-hold canonical
   key `story-copy:<source>:<campaign>` is retired, see 6p).
   The payload's `starter_id` is the INITIATING account
   (`auth.uid()` at activation time), recorded in
   `achievement_story_activations` — never the campaign owner.
6c. **Five-star.** `rating_received` fires only on a first
   qualifying 5 (insert, or update 4 → 5). The played/non-author
   check is the write path's (`rate_story` + `can_rate_story`),
   not a second check in the trigger. The insert trigger emits the
   rater + author pair in ascending `user_id` order (lock order,
   third hold review, 2026-12-06).
6d. **Validator + runtime guard.** `validate_achievement_definitions()`
   rejects a threshold-only definition (a bare `threshold` with no
   `tier_steps` / `tier_step` can never award), a `count_distinct`
   without `distinct_field`, an `event_flag` without `flag_field`,
   and any definition without `event_type`. A row trigger on
   `achievement_definitions` validates the NEW row on every later
   insert/update (third hold review, 2026-12-06 — the old trigger
   re-validated the stored registry, which never contained NEW).
   `validate_achievement_definition_row(p_def)` holds the per-row
   checks; `validate_achievement_definitions()` loops the registry
   through it. A `threshold` definition needs a payload
   `value_field`; `value_source 'max_gold_on_hand'` is retired and
   rejected. The evaluator has a runtime guard on top:
   payload integers go through `achievement_safe_int()` (NULL on a
   malformed value, never a raise), flag checks compare text
   (`= 'true'`, not a `::boolean` cast), and each definition
   evaluates inside its own exception guard — one bad definition
   or payload warns and is skipped instead of aborting the
   gameplay transaction.
6f. **Recorder return + backfill counts.** `record_achievement_event()`
   returns `{"inserted": bool, "awards": [...]}` — the backfill
   counts its inserted events from that return, not from
   before/after key probes (third hold review, 2026-12-06).
6g. **Launch marker + backfill staging.** `achievement_tracker_launch`
   has one row (id 1); the post-check raises if it is missing.
   Backfill staging (`achievement_backfill_candidates`,
   `achievement_backfill_runs`, `achievement_backfill_freeze`) is
   operator-only (RLS, no policies, grants revoked). The freeze
   seals even when it finds zero candidates (seal row), and PART 0a
   runs inside one REPEATABLE READ transaction — run it as the whole
   BEGIN ... COMMIT block. Invite backfill requires
   `membership_created` IS TRUE (fourth hold review, 2026-12-06 —
   the third hold's `joined_at >= responded_at` is retired);
   story-copy backfill requires the campaign's `first_started_at`
   set AND the starter a member of it AND the campaign created
   after launch (`created_at >= launched_at`). SUPERSEDED by the
   sixth hold review, 2026-12-06: the `story_started` backfill
   section is deleted entirely — no copy gate, however strong,
   makes a copy a candidate.
6h. **Session guard lives inside the helper (fourth hold review,
   2026-12-06; REAL auth generation by the fifth, 2026-12-06).**
   `refreshProfileScorecard(target, gen, auth, myId)` checks the
   captured AUTH GENERATION after its await and BEFORE any DOM
   write or `scorecardData` assignment — including before the
   error placeholder. `auth` is NOT the user id: it is the
   `authGen` counter, bumped by the single `onAuthStateChange`
   listener on SIGNED_IN / SIGNED_OUT / TOKEN_REFRESHED /
   USER_UPDATED / PASSWORD_RECOVERY, so a replacement session
   for the SAME account invalidates a pending load. No token
   string is stored, compared, or logged. A caller-side check in
   `loadProfileRecord` alone is not enough. `signOut()` bumps
   `profileLoadGen`; `authGen` is bumped by the listener only.
6i. **Preserve the first successful render (fourth hold review,
   2026-12-06; keyed to the auth generation by the fifth,
   2026-12-06).** A failed OPTIONAL refresh keeps the rendered
   scorecard; the error placeholder appears only on an initial
   load failure, and it is neutral ("Could not load the game
   record. Try again later."), not a claim about a database
   update. The "already rendered" key is target + auth
   generation + account, so a different session never inherits
   another session's rendered scorecard.
6j. **Legacy badges are same-visit (fourth hold review,
   2026-12-06).** The refresh is driven by EITHER
   `check_achievements` or `recheck_achievements` returning a new
   award, coalesced into ONE guarded own-profile refresh —
   `chk` is no longer ignored. `check_achievements` returns the
   newly-awarded array (verified in `profile-friends.sql`), so
   its signal is reliable. `loadProfileRecord` has exactly one
   call site (`showProfilePanel`, unawaited); no call-site change.
6k1. **`noteAchievements()` dispatches BOTH RPCs independently
   AND both requests actually EXECUTE (twelfth hold review,
   2026-12-07; EXECUTION proof by the thirteenth, 2026-12-07).**
   Step 4 smoke, runtime evidence — not wording: counting two
   `db.rpc()` calls is NOT enough — a builder return that is
   never consumed may never start its request. In the
   clone-pointed app console (via `window.db` — sixteenth hold
   review, 2026-12-07: bare `db` is IIFE-scoped, not global):
   (a) wrap `window.db.rpc` with a counter,
   call `noteAchievements()`, assert BOTH
   `check_achievements` and `recheck_achievements` were
   dispatched; (b) stub `window.db.rpc` to return a `.then()`-ONLY
   object (has `.then`, NO `.catch`) whose `.then` records
   when it is consumed — assert BOTH stubs are consumed, i.e.
   both requests actually EXECUTE, and no unhandled rejection
   escapes; (c) stub `db.rpc` to THROW SYNCHRONOUSLY for the
   first name only — assert the second RPC STILL dispatches
   and executes; (d) force one to reject (rejected promise for
   one name only) and assert the other STILL dispatches.
   Either call failing or throwing synchronously must not
   suppress the other — there is no `.catch()` requirement on
   the builder's return any more (fifteenth hold review,
   2026-12-07; the implementation relies on
   `Promise.resolve()` consumption, tested by §6k1). The
   `Promise.resolve(makeRpc()).catch(...)` helper (one
   try/catch per call) is what makes this true; the smoke
   proves it.
6k. **`noteAchievements()` dispatch is verified by consumption
   (fourth hold review, 2026-12-06; CORRECTED eleventh, then
   fourteenth hold review, 2026-12-07).** The fourth-hold
   evidence (`.then().catch()`) proved nothing about
   `db.rpc()`'s own return, and the eleventh-hold correction
   (requiring `typeof db.rpc(...).catch === "function"`) is
   REMOVED by the fourteenth hold review: the implementation
   relies on `Promise.resolve()` consuming a thenable, so
   whether the builder's return has `.catch` is irrelevant.
   The real test is §6k1 — a `.then()`-only stub whose `.then`
   records consumption, plus a synchronous-throw stub. The
   try/catch belt covers a synchronous throw from `db.rpc()`.
6l. **Dismissed gold + distinct keys + starting level (fourth
   hold review, 2026-12-06).** No gold event fires for a dismissed
   character (creation branch and increase branch both gated);
   the eligibility event on un-dismissal is the awardable one,
   keyed by balance + transaction id. Gold and level keys carry
   `txid_current()`, so a repeated 100 → 500 → 100 → 500 is two
   events, not a duplicate. Creation at level 5+ emits a
   `level_changed` event (`level-start:<id>`) and awards
   Seasoned Adventurer at creation.
6m. **Invite proof + story author gates (fourth hold review,
   2026-12-06; invite boundary strengthened by the sixth,
   2026-12-06).** `campaign_invites.membership_created` exists;
   the §6 post-check asserts the live `respond_campaign_invite`
   body sets it from the insert result — exact strings, not a
   column-name match (`membership_created =
   (v_party_inserted > 0)` on accept, `= false` on decline,
   `GET DIAGNOSTICS` after the party_members INSERT) — plus that
   exactly two functions mention the flag at all, that
   `send_campaign_invite` never sets it, and that no INSERT /
   UPDATE / DELETE policy exists on `campaign_invites` (a table
   grant is not the effective privilege under RLS). A CHECK
   constraint backstops it: TRUE only on an accepted invite,
   NULL while pending, so a stale TRUE can never be carried into
   a later acceptance. The §5b copy was RE-DIFFED against the
   deployed body in `profile-friends.sql` on 2026-12-06 (sixth
   hold review): the bodies match apart from the three CHANGE
   additions — re-diff again before running if
   `profile-friends.sql` has moved since. The invite trigger
   reads the flag, never timestamps. The author-side
   `story_started` event is emitted only for a genuine
   post-launch activation, at whichever of (copy, activation)
   happens second, under the canonical `story-copy:` key (see
   6p). SUPERSEDED by the seventh hold review, 2026-12-06:
   there is NO author-side event at all — the badge is deferred,
   the copy trigger is removed, and the `story-copy:` key is
   retired. Ambiguous activations carry `author_id` NULL; the
   payload's `starter_id` is the INITIATING account recorded in
   `achievement_story_activations`, not the campaign owner and
   not the catalog starter id.
6n. **Evaluator awards + backfill runner (fourth hold review,
   2026-12-06).** The evaluator merges each definition's awards
   only if its guarded block completes — a rolled-back award
   cannot appear in the recorder's return. `run_backfill_section`
   refuses without the freeze seal row and processes rows in
   `ORDER BY user_id, source_created_at` (recipient lock order),
   not source timestamp order.
6o. **Fifth hold review fixes (2026-12-06).** (a) The session
   guard uses a real auth generation (`authGen`, bumped by the
   single `onAuthStateChange` listener on session-replacing
   events), not the user id — see 6h. (b) The story_started
   trigger emits roster events ONLY in ONE ascending pass, and
   the start RPCs pre-lock party + old + new campaign rows
   before any emitter fires — see checklist item 4 (seventh
   hold review, 2026-12-06; the fifth-hold off-roster author
   pass is retired with the deferred author event; two-phase
   pre-lock by the eighth hold review, 2026-12-06). (c) The
   "no RPC body is rewritten" claim is REMOVED: chunk 1
   rewrites exactly three RPCs, `respond_campaign_invite`
   (§5b) plus `create_party_campaign` +
   `set_party_active_campaign` (§5c/§5d); see §1. SUPERSEDED
   by the tenth hold review, 2026-12-07: chunk 1 now rewrites
   SEVEN RPCs — `set_campaign_complete` (§5e) and the three
   spell RPCs (§5f) join §5b/§5c/§5d; see 6s. (d) Step 4's
   refresh wording is "when EITHER RPC returned a new award",
   with legacy-only / replay-only / both / neither /
   one-success-one-error cases.
6p. **Sixth hold review fixes (2026-12-06).** (a) Emitter lock:
   every multi-recipient emitter takes `achievement:emitter`
   first, then its full recipient list sorted, before its first
   event — the end-and-switch transaction (completion, then
   activation in one RPC) is what per-emitter sorting alone
   could not order. (b) Server-recorded story association:
   `achievement_story_activations` (source story + campaign +
   initiating account `auth.uid()`), written by the activation
   trigger; the source is resolved by an exactly-one-copy count,
   never an unordered LIMIT 1; the backfill `story_started`
   section is deleted. (c) One gold event per character update:
   the stats trigger is a single decision with one final-row
   eligibility check; an undismiss + gold increase in one update
   emits one eligibility event, and an npc-slot exit while still
   dismissed emits none. (d) Backfill audit: the seal stores
   `candidates_hash` + `candidate_count`; Part 1 is one run
   (`begin_backfill_run` / `finish_backfill_run`, one `run_id`,
   `complete` only when every section has a row); Part 2 reports
   per `run_id`; the freeze timestamp is read from the seal;
   live skip diagnostics are labelled live and never compared
   against frozen counts; no cumulative-totals subtraction.
   (e) Canonical author key: `story-copy:<source>:<campaign>`
   whether the author is on or off the roster; roster events
   carry `author_id` NULL. SUPERSEDED by the seventh hold review,
   2026-12-06: there is NO author event at all in wave 1 — the
   `story-copy:` key is retired and the copy trigger is removed.
   (f) Clone plan: same-account fresh
   sign-in tested separately from token refresh, responses
   delayed at both the initial fetch and the optional refetch,
   UI verified after the auth transition (see Step 4).
6q. **Open judgment call (sixth hold review, 2026-12-06).**
   Pre-locking the union (predecessor members + new roster +
   author) inside `create_party_campaign` /
   `set_party_active_campaign` before the end step is the
   cleaner long-term form of the transaction-wide lock order,
   but it requires rewriting both RPCs, so it is NOT done in
   this chunk; the emitter lock is what makes their
   end-and-switch transaction safe for now. CLOSED by the
   seventh hold review, 2026-12-06: both RPCs ARE rewritten in
   this chunk (§5c/§5d) with the pre-lock; two-phase by the
   eighth hold review, 2026-12-06.
6r. **Ninth hold review fixes (2026-12-06).** (a) FK locks are
   row locks: every INSERT into `achievement_events`,
   `campaign_completion_snapshots`, or
   `achievement_story_activations` referencing a party or
   campaign takes a KEY SHARE lock on that row, which conflicts
   with the switch RPCs' FOR UPDATE. The quest/completion
   chains now pre-lock party, then campaign, FOR NO KEY UPDATE
   via `achievement_pre_lock_campaign_chain()` — it conflicts
   with FOR UPDATE (order established) and is compatible with
   KEY SHARE (the FK inserts never wait on it) — before any
   advisory lock; `spell_cast` and `story_published` pre-lock
   the same way in their triggers. The recorder takes no row
   locks centrally (it is called after `lock_recipients` in
   multi-recipient emitters). Chains whose FK locks are already
   taken by the source-row write before any advisory lock
   (character, table join, campaign rating) need no extra call.
   (b) Step 0b is now only what can pass on a clean refreshed
   clone: deployed captures/diffs + the policy gate (no write
   policy, no `FOR ALL` policy, RLS enabled). The CHECK
   constraint and the flag write probes moved to new Step 1b,
   after chunk 1. The §6 post-check now also requires RLS
   enabled on `campaign_invites` and rejects `FOR ALL`
   policies. (c) Part 2 runs as ONE REPEATABLE READ transaction
   (verification + reporting, one snapshot) and its seal check
   requires the exact eight expected section names. (d)
   `finish_backfill_run()` raises on an unknown or non-running
   run id instead of printing a success notice after updating
   zero rows. (e) Tamper probes are split: whole-set tamper
   (whole-set hash guard) vs section-seal-only tamper (the
   consumed-section guard, candidates + whole-set seal intact).
   (f) Delayed-refetch smoke expectations are split by auth
   transition: token refresh preserves the good render,
   switch/sign-out clears it via `clearRenderedScorecard()`.
   (g) The present-tense 'earns from live activations only'
   for the deferred badge is removed everywhere.
6t. **Eleventh hold review fixes (2026-12-07).** (a) Character
   stat updates need no parent lock at all (§5g): the recorder
   inserts campaign_id / party_id as NULL in the FK columns and
   merges the ids into the payload (payload keys win, nulls
   omitted), so the stats trigger's event insert cannot wait on
   a parent row on any writer path — including direct browser
   UPDATEs (character editor save), which take no locks before
   the character row and cannot be fixed by rewriting RPCs.
   Writer inventory traced against deployed Phase B bodies and
   `app.js`: `apply_character_change` / `undo_character_change`
   are already party-first (party `FOR UPDATE`, then character)
   and are deliberately NOT rewritten; bring/move/leave/kick
   take the FK KEY SHARE in the UPDATE itself; INSERT paths
   take it at the insert. Audit preserved in payload; the
   evaluator never reads the columns; §6 asserts the recorder
   shape. (b) Probe 11 gains spell-vs-switch cases (slot,
   cantrip, ritual × both switch RPCs) with seat-recheck-derived
   expectations (same-table switch does NOT reject a cast), a
   cast-vs-table-move rejection case, and a seated
   stat-update-vs-switch case. (c) Step 0b keeps its hard-gate
   status with an explicit exit checklist. (d) Step 4's
   `.catch()` check is now the §6k1 consumption test
   (`Promise.resolve()` on a `.then()`-only stub + a
   synchronous-throw stub) — the eleventh-hold `typeof
   db.rpc(...).catch` requirement is removed by the
   fourteenth hold review, it contradicted the implementation.
   (e) Backfill pause/drain is a requirement for the
   entire Part 1 write phase; coexistence-with-live-writers
   comments removed.
6u. **Twelfth hold review fixes (2026-12-07).** (a) Switch
   RPCs lock characters before Phase E: the campaign_id mirror
   UPDATE moves to between Phase R and Phase E in both switch
   RPCs (§5c (3b)), closing the stat-update cycle §5g left
   open; §6 assert (f) and a new Step 0b gate item check the
   deployed bodies for any character UPDATE after Phase E.
   (b) `first_spell` backfill omitted: the spell_cast section
   is deleted — the cast log has no cast-time actor, so it
   cannot prove the recipient; the seal now expects EIGHT
   sections. (c) `noteAchievements()` dispatches each RPC
   through its own `fireAchievementRpc()` helper, and Step 4
   smoke proves both dispatch even when one rejects. (d)
   Cast-vs-move probe is order-specific (rejection only when
   the move wins between the cast's seat read and its locked
   recheck). (e) The emitter-lock deadlock claim is marked
   SUPERSEDED in the backfill file; writer pause/drain for
   the whole Part 1 write phase stays a requirement.
6w. **Fourteenth hold review fixes (2026-12-07).** (a)
   PASTED-VS-RAW RECONCILIATION: the fourteenth review was of
   pasted text, and three of its syntax claims do NOT match the
   raw files (verified 2026-12-07 by grep against the raw
   sources — paste corruption, not file defects, so no raw
   change): the §6 registry check is `count(*), count(*)
   filter (where active)` (22 definitions, 14 active) — no
   bare `count()` anywhere in chunk 1; the two `length(...)`
   expressions DO have their subtraction operators; the app
   diff's JS blocks use `!==` throughout (`gen !==
   profileLoadGen`, never `gen ! profileLoadGen`); and the
   backfill award accumulator DOES have its `+` before
   `coalesce(...)`. The one real §6 defect was the
   comment-sensitive author-event check (below). (b) §6
   author-event check is now behavioural: the trigger emits
   exactly one `record_achievement_event` call, keyed
   `story-start:`, with `author_id` NULL — the old
   `position('story-copy:'...)` check searched a literal that
   also appears in other functions' comments. (c) Repeat
   manual completion now PRESERVES `completed_at`
   (`coalesce(completed_at, now())` in `set_campaign_complete`,
   §6 assert (h)); the switch-wins probe asserts the stored
   timestamp and the snapshot, not just the event count. (d)
   Backfill invite party attribution is OMITTED: the candidate
   used the campaign's party at freeze time, which is not
   acceptance-time evidence (`campaign_invites` has no party
   column; `campaigns.party_id` was changed once by the Phase
   A backfill and no constraint forbids a privileged change).
   The candidate's party_id is NULL and the payload carries no
   party_id key; `welcoming_table` never reads it. (e) Strict
   mode's completion claim is NARROWED and a Part 1c live-event
   strict audit (`audit_live_events_strict()`) is the separate
   path for pre-existing events, with a Part 2 gate requiring
   a passing audit for the seal; a new acceptance function
   (`verify_backfill_acceptance(first, rerun, audit)` — three
   arguments by the fifteenth hold review, 2026-12-07; the
   fourteenth-hold form took only the two run ids) is the
   named-run check Part 2's seal verification is not. (f) The
   `db.rpc()` itself must expose `.catch()` requirement is
   REMOVED — the implementation relies on `Promise.resolve()`
   consumption, tested by §6k1. (g) Timeout wording corrected:
   `lock_timeout` gives 55P03; a `statement_timeout` expiry is
   57014. The duplicate strict-evaluation probe bullet is
   consolidated into one, plus a pre-existing fail-soft event
   audit case. Lock order: the capture-and-diff gate (Step 0b,
   including downstream triggers and guards) and the separate
   writer pause/drain for the whole Part 1 write phase are
   retained; the `pg_stat_activity` query is the check after
   the pause, not the pause itself. Activation audit: the sole
   copy row in `achievement_story_activations` is an audit
   observation, not proof the initiator selected that source —
   that is why no author event is emitted from either path.
6x. **Fifteenth hold review fixes (2026-12-07).** (a)
   Part 1c audit reports through a COMMITTED row, not a raise:
   `audit_live_events_strict()` inserts the 'passed'/'failed'
   row and RETURNS its counts — it never raises on a failed
   event — so repairs for events that passed before the
   failure are kept, and the audit log DDL now enables RLS
   and revokes all browser-role privileges (operator-only,
   verified by a DO assert in the backfill file). Part 2
   requires the LATEST audit row for the seal hash to be
   'passed'; an older pass does not survive a failed repeat
   audit, and the report prints that audit's id, scope,
   evaluated count, and repair count. The audit walks live
   events in recipient order (`user_id, created_at, id`) and
   runs under the same writer pause/drain as Part 1 — the
   pause covers every award-writing path, not just
   source-table mutations; `pg_stat_activity` is the drain
   check, not the pause. The audit is a point-in-time check
   of live-origin events only. (b) Acceptance is a
   three-argument named-run check:
   `verify_backfill_acceptance(first, rerun, audit)` — both
   runs pinned to the current seal, rerun started after the
   first completed, exactly the eight expected sections each,
   per-section inserted+skipped = sealed count, rerun
   inserted ZERO and awarded ZERO everywhere; the negative
   case (zero inserts, nonzero awards) is now a rejection.
   Part 2 calls it in the same REPEATABLE READ snapshot as
   the report. (c) §6 lock asserts tightened: the spell-RPC
   party-lock check now requires the party-lock text to
   exist (position() returns 0 for a missing lock, and 0 is
   not greater than the campaign-lock position), and the
   completion-trigger check verifies the chain helper before
   BOTH the snapshot insert and the first recipient lock.
   The capture-and-diff gate stays: substring checks do not
   prove executable control flow or downstream lock order.
   (d) Step 0b's expected diff for `set_campaign_complete`
   lists the `coalesce(completed_at, now())` preservation
   as an expected delta when the captured body re-stamps.
   (e) Same-party races force EACH ordering separately
   (quest-vs-switch, manual-vs-switch, stat-update-vs-
   switch); the stat-update probe asserts the event's
   campaign against the campaign at stat-write time, and
   the manual probe captures the winner's `completed_at`
   before releasing the loser. The stale sentence treating
   a lock timeout as an undetected deadlock is removed;
   the diagnostic rule (55P03 = failed probe, diagnose and
   re-run) stands. (f) Step 4's last `.catch()` requirement
   is replaced by the §6k1 thenable-consumption and
   independent-dispatch check. (g) The audit repair case
   uses a fault in a VALID, QUALIFYING definition that
   fails during live evaluation, removed without removing
   the definition, asserting the exact award absent before
   the audit and present after — plus a repeat-audit case
   where an older pass must not satisfy the gate after a
   failed repeat audit. Recovery runs are not idempotency
   reruns, and inserted counts alone need not equal sealed
   counts when some candidates already had recorded keys.
6v. **Thirteenth hold review fixes (2026-12-07).** (a)
   `fireAchievementRpc()` now consumes each result with
   `Promise.resolve(makeRpc()).catch(...)` inside its own try:
   a `.then()`-only return can no longer silently skip its RPC,
   and a synchronous throw still cannot suppress the second
   call; Step 4 smoke proves both requests EXECUTE (then-only
   stub + sync-throw stub), not just that `db.rpc()` was called
   twice. (b) Step 0b no longer asks deployed bodies to prove a
   post-migration property: mirror-before-Phase-E is checked in
   the PROPOSED replacements at Step 0b and in the INSTALLED
   bodies after apply (§6 assert (f), Step 1); the move guards
   and downstream triggers are inspected as part of the diff
   comparison. (c) Step 3 is one sequence (freeze → preview and
   review → pause and drain → first run → verified report →
   new run ID against the same seal → verified rerun report);
   the two-open-runs test is replaced by a stale/unknown-ID
   rejection test, and the rerun criterion is 8 sections, not
   9. (d) Backfill evaluation is strict (`p_strict = true`):
   an evaluation failure raises and aborts the section, so a
   clean completion proves evaluation succeeded; live gameplay
   keeps fail-soft. A controlled failure test distinguishes
   "no award due" from "evaluation failed". (e)
   `clearRenderedScorecard()` now clears name, bio, invite
   controls, and the viewed-profile selection too, and Step 4
   smoke checks them; the marker assertion is reconciled
   (a rejected response must not CHANGE the markers, not
   equal the current generation). (f) Probes tightened:
   identity-specific duplicate expectations, isolated
   first-award fixtures, lock timeout (55P03) as a failed probe
   to diagnose, never proof of deadlock. (g) Design backfill
   table: First Spell now "No — earns from launch day".
6s. **Tenth hold review fixes (2026-12-07).** (a) Manual
   completion is party-first: chunk 1 rewrites
   `set_campaign_complete` verbatim from
   `phase4-parties.sql` (§5e) plus a party `FOR UPDATE`
   before the `completed_at` UPDATE; the auto-complete path
   was already party-first (`set_quest_status` locks party,
   then campaign, then quest) and the switch end flow was
   already phase-R locked — both are now asserted in §6
   instead of assumed. A direct privileged/SQL-editor
   `completed_at` UPDATE is not a supported app path. (b)
   Spell RPCs lock the campaign before the character: chunk
   1 rewrites `spend_spell_slot` + `log_cantrip_cast` +
   `log_ritual_cast` verbatim from
   `table-model-phase-b.sql` (§5f) plus a campaign `FOR
   UPDATE` between the party lock and the character lock;
   the trigger's chain-helper call is a re-entrant no-op on
   those paths and a backstop for other writers. (c) The
   chain helper rechecks the campaign's party
   unconditionally (null -> party included) and fails closed
   on a missing campaign row; §6 asserts both. (d) Step 0b
   now captures and diffs all SEVEN rewritten RPC bodies,
   and also captures `set_quest_status` +
   `maybe_auto_complete_campaign` read-only (derivation
   source for the switch-wins expectation, not rewritten).
   (e) Probe 11 gains a manual-completion vs
   end-and-switch contention probe, and the same-party
   switch-wins expectation is derived from the deployed
   `set_quest_status()` guards. (f) The Step 4 delayed-refetch
   'previous render remains visible' line is qualified
   token-refresh-only. (g) Backfill operator notes keep
   event totals and award totals distinct: `origin =
   'live'` counts live events, not live awards.
6e. **Overloads.** `record_achievement_event()` has defaults, so it
   is callable with fewer than 9 arguments, and an earlier draft
   may have left a shorter overload behind. The migration revokes
   EXECUTE on EVERY overload (a `pg_proc` loop, not one signature)
   and the post-check asserts no overload is executable by
   `authenticated`. Same for `evaluate_achievements()`.
   `reconcile_achievements()` must not exist at all — the post-check
   raises if any function by that name is found.
7. **Legacy paths NOT covered** (flagged, not fixed in wave 1):
   - `join_campaign()` in `app.js` / `join_campaign` RPC inserts
     `campaign_members` directly without a `party_members` row, so
     no `table_joined` event fires. Grep shows no live app call site
     (pre-table-model bootstrap code); confirm dead before relying on it.
   - `createCampaign()` in `app.js` inserts into `campaigns`
     directly (pre-table-model). Under Phase B guards this should
     already fail; if it ever succeeds, no `story_started` event
     fires because `parties.active_campaign_id` is never set.
8. **Assumptions, resolved 2026-12-06:**
   - **A1** `character_for_every_occasion` = 3 distinct classes
     (backfill expectation: Nathan earns it with 4 classes).
   - **A2** Treasure tier cap 10,000 GP (20 tiers), stated in the
     popup text.
   - **A3/A4** Live `story_continues` / `table_regular` / `both_sides`
     use snapshots captured at the action, not current membership:
     the completion snapshot is written at completion time and the
     start snapshot at start time; a resume emits no event. Backfill
     writes NO completion snapshots and NO `campaign_completed` /
     `quest_done` events at all (second hold review, 2026-12-06):
     current members, current roles, and current member counts
     cannot prove completion-time facts. `the_story_continues` is
     not backfilled at all.

## 3. Clone test plan (revised 2026-12-06 after the second hold review)

### Step 0 — Refresh the clone from production FIRST

The clone (`quest-table-clone`, ref `yenjnwgshqattyxbsnra`) is a
pre-Phase-B snapshot (2026-12-05 ~18:34 PT). It CANNOT test Phase B
RPCs, guards, trigger ordering, or API permissions. Re-copy prod
to the clone with the Phase B clone-copy procedure
(`~/workspace/dnd-hub/clone/clone-copy.sql`) before anything below.
If the re-copy is skipped, the whole rehearsal is invalid — say so
in the report instead of reporting a pass.

Run via the clone Management API helper
(`~/workspace/custom-connectors/custom.supabase-clone/`), never by
hand in the clone SQL editor with prod credentials. Do NOT run any
of this against production until Nathan + reviewer approve.

### Step 0b — Capture-and-diff gate (BEFORE chunk 1 is applied)

Eighth hold review (2026-12-06): the capture-and-diff is a GATE,
not a check buried under 'Apply chunk 1'. NOTHING in Step 1 runs
until this gate passes — the deployed bodies must be captured from
the REFRESHED clone (Step 0) and diffed BEFORE chunk 1 replaces
them, or there is nothing left to diff against.

- Capture the DEPLOYED body of each rewritten RPC from the clone:
  `select pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure);`
  → save as `deployed-respond_campaign_invite.sql`;
  `select pg_get_functiondef('public.create_party_campaign(uuid, text, text, text, uuid)'::regprocedure);`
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
only and proves nothing about the supported path. ONE PERMITTED
EXCEPTION (sixteenth hold review, 2026-12-07): Probe 11's forced
orderings need held-open transactions, which PostgREST cannot
do (it commits every RPC as one statement). Those orderings run
in a direct SQL session with `set role authenticated` and
`request.jwt.claims` set to the scratch user — the same code
path (the same RPC bodies, the same triggers, the same RLS
role), only the transport is psql instead of PostgREST. That
exception covers Probe 11's forced orderings ONLY; every other
probe still goes through real sessions, and privileged SQL
elsewhere stays diagnostics-only.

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
9. **Invite, positive + negatives (lettering corrected,
   sixteenth hold review, 2026-12-07 — the positive case used
   to be lettered (d) while the negatives ran (a)–(c)):**
   (a) POSITIVE (fourth hold review, 2026-12-06): send an invite
   to a non-member, have them accept via
   `respond_campaign_invite` → the party_members row IS
   inserted, `campaign_invites.membership_created` is TRUE
   (assert the flag by diagnostic read), ONE `invite_accepted`
   event, and `welcoming_table` for the inviter.
   (b) an accepted invite whose membership insert did not happen must emit NO
   `invite_accepted` event (membership guard in the trigger).
   (c) Invitee ALREADY belongs to the table: send an invite to a
   current party member, have them accept → NO `invite_accepted`
   event and NO `welcoming_table` award for the inviter (the
   acceptance created no membership — the trigger requires
   `membership_created` TRUE; assert the flag is FALSE).
   (d) JOIN-BY-CODE THEN ACCEPT (third hold review, 2026-12-06):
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
    NO author — fourth hold review, 2026-12-06 — so
    `the_story_continues` cannot fire, and
    `a_story_worth_playing` is deferred outright — seventh hold
    review, 2026-12-06 — and earns from no activation at all),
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
- CANDIDATE FILTERS, CONFIRMED IN RAW SQL (sixteenth hold
  review, 2026-12-07 — the reviewer could not see the Part 0a
  builders): the `level_snapshot` and `gold_snapshot` builders
  both filter `left(coalesce(c.player, ''), 4) <> 'npc_'` AND
  `coalesce(c.dismissed, false) = false` (backfill file, Part 0a
  candidate inserts), and the Part 0 skip diagnostics count the
  same exclusions. An `npc_*` companion or a dismissed
  character never becomes a level/gold candidate, at any level
  or balance.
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
  RECORD THE PAUSE (sixteenth hold review, 2026-12-07): the
  pause is a HARD GATE in the report, not a note. When writers
  are paused, insert the attestation row (Part 1 header gives
  the SQL: `started_at = now()`, `ended_at` NULL, scope
  'wave1-backfill'); after the Part 1c audit passes, set
  `ended_at = now()`. `verify_backfill_acceptance()` raises
  without an attestation covering [first run started_at,
  audit audited_at], and Part 2 prints the row — a lapse
  with no record can no longer pass every check.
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
  re-evaluated by the run — the audit is the separate path
  that proves them. The audit is a point-in-time check of
  live-origin events, not proof about future events or about
  skipped keys of other origins.
  - FAULT THAT DEMONSTRATES REPAIR (fifteenth hold review,
    2026-12-07): removing a bogus definition only proves the
    audit now passes — it does not give the audit a legitimate
    missing award to repair. Use a fault in a VALID,
    QUALIFYING definition instead: pick a definition whose
    award a live event qualifies for, make its evaluator
    branch fail in a controlled way DURING live evaluation
    (e.g. a temporary guard that throws for that definition
    only), confirm the live event was recorded and the award
    is ABSENT, then remove the fault WITHOUT removing the
    definition, and run the audit. Assert the exact award is
    absent before the audit and present after it. Run the
    fault injection and the audit in SEPARATE transactions — one
    transaction per step, no savepoint alternative (sixteenth
    hold review, 2026-12-07: the draft said "separate
    transactions (or use a savepoint)" in one place and "one
    rolled-back transaction" in the pre-existing case — pick
    one. Separate transactions it is, with an explicit cleanup
    step below, because a COMMITTED fault needs one) — so the
    expected failure does not roll back the setup. Also run
    the repeat-audit gate case: pass the audit once, inject a
    NEW fault, fail the repeat audit, and assert Part 2
    REFUSES the seal on the older pass alone — the older pass
    must not satisfy the gate after a failed repeat audit.
- ACCEPTANCE (fourteenth hold review, 2026-12-07; THREE
  ARGUMENTS by the fifteenth, 2026-12-07): after the rerun,
  call
  `select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>', '<audit_id>');`
  with the audit id of the LATEST passing audit for the seal.
  It RAISES unless: both runs are 'complete' AND pinned to
  the CURRENT seal; the rerun started after the first run
  completed; each run has EXACTLY the eight expected
  sections (no extras — independently re-established here,
  not inherited from finish_); per-section inserted+skipped
  equals the sealed candidate count; and the rerun inserted
  ZERO and awarded ZERO in every section (the fourteenth-
  hold verifier never read new_awards — zero inserts with
  nonzero awards passed, and that is the NEGATIVE case:
  run it once with zero inserts but a nonzero award count
  and assert the verifier REJECTS it). A rerun that inserted
  or awarded anything was a RECOVERY run — report it as one,
  with the failed run it recovered from, not as the
  idempotency rerun. The named audit must be 'passed' AND
  the latest audit row for the seal — AND (sixteenth hold
  review, 2026-12-07) it must have run AFTER the first run
  completed (`audited_at > first run completed_at`), the live
  events that exist now must still equal the audit's stored
  scope (same live-event count, same newest (created_at, id)),
  and a writer-pause attestation row must cover [first run
  started_at, audit audited_at]. Part 2's DO block verifies
  the SEAL only; this function is the named-run acceptance,
  called in the same snapshot as the report.
- Run Part 2 after Part 1. Compare against the Part 2 snapshot
  checks in the backfill file (Nathan: `first_character`,
  `seasoned_adventurer` tier 5, `character_for_every_occasion`
  (4 classes), `published_storyteller`; NO `treasure_hunter` for
  Nathan — max gold on hand is 414 GP; NO `questing`,
  `both_sides_of_the_screen`, `the_story_continues`, or
  `table_regular` from clone history — those are not backfilled
  any more; NO `a_story_worth_playing` for anyone — the
  `story_started` backfill section is omitted entirely (sixth
  hold review, 2026-12-06: no copy can prove the initiating
  account); NO `welcoming_table` — zero invite rows
  at all). Verify Part 2's numbers come from
  `achievement_backfill_runs` UNDER THE RUN'S run_id (actual
  inserted events and new awards per section, counted from the
  recorder's return), not from cumulative `user_achievements`
  totals (Part 2 no longer reports those at all).
- SEAL GUARD (fourth hold review, 2026-12-06; hash + run guards
  by the sixth; explicit run id + pinned snapshot by the seventh,
  2026-12-06; pinned snapshot + failing Part 2 by the eighth,
  2026-12-06): before Part 1, prove the guards work — call
  `run_backfill_section('<run_id>', '<section>')` for one section
  on a scratch clone state with NO freeze seal row (or in a
  transaction that deletes the seal and rolls back) and expect it
  to RAISE instead of consuming staged rows; call it with a seal
  but NO open run and expect it to RAISE; call it under a STALE
  or UNKNOWN run id and assert it RAISES and writes NOTHING
  under the sole open run (thirteenth hold review, 2026-12-07 —
  this REPLACES the old test that called a section under a
  DIFFERENT OPEN run's id: two open runs can never exist, the
  one-running-run index forbids them, so that test was
  unbuildable. The stale/unknown-ID test proves the same thing
  the old test was for — a section cannot be attributed to the
  wrong run — in a form the index allows: a completed run's id,
  and a random uuid that was never opened, must both raise, and
  `achievement_backfill_runs` must show no row under either id
  and no extra row under the open run); call
  `begin_backfill_run(gen_random_uuid())`
  with a candidate table whose hash no longer matches the seal
  (add then remove a scratch candidate row in a rolled-back
  transaction, or point it at a tampered set) and expect it to
  RAISE; call `begin_backfill_run('<same-id>')` twice with the
  SAME id and expect the second to RAISE (a run id is single-use);
  open a second run while one is 'running' and expect it to
  RAISE (the partial unique index on one 'running' run — and a
  direct INSERT of a second 'running' row into
  `achievement_backfill_run_log` must raise a unique violation
  at the INDEX, not just at the function check); re-seal the
  freeze (new frozen_at) after opening a run, then call a
  section under that run and expect it to RAISE (the pinned
  snapshot no longer matches the seal); call the SAME section
  twice under one run and expect the second to RAISE (unique
  (run_id, section) — and a direct INSERT of a duplicate
  (run_id, section) row into `achievement_backfill_runs` must
  raise a unique violation at the INDEX);   TAMPER, WHOLE SET (eighth hold): change one candidate row's
  payload (in a scratch clone, or in a rolled-back transaction)
  and call the section — expect it to RAISE on the whole-set
  digest mismatch BEFORE consuming anything. This exercises the
  whole-set hash guard; it does NOT demonstrate the
  consumed-section guard, because the whole-set check fires
  first. TAMPER, SECTION SEAL ONLY (ninth hold review,
  2026-12-06): change ONLY the per-section seal row for one
  section (`achievement_backfill_freeze_sections.candidates_hash`
  for e.g. 'gold_snapshot'), leaving the candidates AND the
  whole-set seal intact — then call that section and expect it
  to RAISE on the per-section digest mismatch (the digest
  recomputed from the consumed temp snapshot no longer matches
  the tampered seal). This is the test that proves the
  consumed-section guard works on its own. RUN-FAILED
  SERIALIZATION (eighth hold): in one
  session hold the run row lock (`SELECT ... FOR UPDATE` on the
  run_log row, transaction left open), then call
  run_backfill_section in a second session — it must BLOCK (not
  pass the 'running' check) until the first session commits;
  have the first session mark the run failed and commit, then
  the blocked section call must RAISE (status 'failed'), not
  run; FINISH, DISTINCT SECTIONS (eighth hold): hand-build a run
  with eight DISTINCT section rows where one name is UNEXPECTED
  (e.g. 'story_started') and one expected section is MISSING
  (e.g. no 'gold_snapshot'), then call finish_backfill_run and
  expect it to RAISE (missing expected section). NOTE: the old
  test — 9 rows but only 8 distinct sections — is UNBUILDABLE
  under the unique index on (run_id, section) (a duplicate
  section row cannot be inserted at all), so it is replaced by
  this test; do not try to build the old state. PART 2 FAILS
  (eighth hold): delete the seal row (scratch clone, or
  rolled-back) and run Part 2 — expect the verification DO block
  to RAISE and the report to be suppressed (no report queries
  print); restore the seal and re-run for a clean report.
- EVALUATION FAILURE, STRICT VS LIVE (thirteenth hold review,
  2026-12-07): a completed run must prove evaluation SUCCEEDED,
  not just that keys were already recorded. Controlled failure
  test, on the scratch clone, in a rolled-back transaction:
  disable the definitions validator trigger
  (`validate_achievement_definition` on
  `achievement_definitions`), insert a definition
  with an unknown `rule_type` (e.g. `rule_type = 'bogus'`), then
  (a) call `evaluate_achievements(<an event id>, true)` — it
  MUST RAISE naming the definition; (b) call it with
  `p_strict = false` (the live default) — it must WARN, award
  nothing for that definition, and still evaluate the OTHER
  definitions for the event; (c) call
  `run_backfill_section` for a section containing an event of
  that type with strict mode on — it MUST RAISE and the section
  must write NO result row (the transaction rolls back whole),
  so `finish_backfill_run` cannot complete that run. Roll the
  transaction back afterwards (the bogus definition must never
  survive into the rehearsal). This is the test that
  distinguishes "no award due" (zero awards, section completes
  clean) from "evaluation failed" (section raises, run cannot
  complete) — the rerun's all-zero criterion alone cannot tell
  them apart.
- EVALUATION FAILURE, PRE-EXISTING FAIL-SOFT EVENT
  (fourteenth hold review, 2026-12-07; COMMITTED RESULT and
  VALID-DEFINITION FAULT by the fifteenth, 2026-12-07 — the
  new-insert rollback case above does NOT cover this): a live
  event can already exist after a fail-soft evaluation warned
  and skipped a definition, and the backfill's duplicate-key
  path returns it without reevaluating. Controlled case, on
  the scratch clone, in SEPARATE transactions with an explicit
  cleanup step (sixteenth hold review, 2026-12-07 — the old
  text said "in a rolled-back transaction", which conflicts
  with the Part 1c repair case's separate transactions; one
  form, this one): use a fault in a VALID, QUALIFYING
  definition (see the Step 3 Part 1c repair case — a bogus
  `rule_type` definition proves the audit fails, but it cannot
  give the audit a legitimate missing award to repair, so it
  does not demonstrate repair). (1) In its own transaction,
  COMMIT the fault (a temporary guard that throws for that
  definition only). (2) In a separate transaction, record a
  live event of that type with `p_strict = false` (it must
  WARN and record the event with NO award for that
  definition). (3) In a separate transaction, run
  `select public.audit_live_events_strict();` — it MUST report
  the failure (failures = 1, status 'failed' in
  `achievement_live_audit_log`) and MUST NOT RAISE: the call
  returns normally and the 'failed' row is COMMITTED (the
  fourteenth-hold text said it raises — that version rolled
  the row and every repair back). Query the log AFTER the
  call returns and assert the row is there; Part 2 must refuse
  the seal on the failed audit. (4) In its own transaction,
  remove the fault WITHOUT removing the definition — the
  CLEANUP step: delete the temporary guard / restore the
  definition branch — and assert the fault is gone (the
  definition evaluates cleanly on a scratch event) before
  proceeding. (5) Re-run the audit — it must PASS
  (failures = 0) and the exact award the first evaluation
  missed must now be present as a repaired award. A committed
  fault with no cleanup step must never survive into the
  rehearsal; the cleanup assertion in step (4) is the proof
  it did not.
- Re-run the SAME Part 1 (same frozen set, no re-freeze) as a NEW
  run (new run_id). Pass criteria, PER RUN ID (fourth hold
  review, 2026-12-06; per run_id by the sixth, 2026-12-06): the
  rerun's rows in `achievement_backfill_runs` for THAT run_id
  must show `inserted_events = 0` AND `new_awards = 0` in EVERY
  section. `skipped` (already recorded) MAY be nonzero — that is
  the expected idempotency signal, not a failure; do NOT require
  skipped = 0. A new all-zero (inserted/awards) run row under
  the new run_id is the proof, not the absence of rows. The rerun
  must itself FINISH: `finish_backfill_run('<new-run_id>')` must
  succeed and the run_log row must read status 'complete' with 8
  distinct sections (thirteenth hold review, 2026-12-07: the old
  text said 9 — the SQL requires exactly 8 since the
  `spell_cast` section was omitted) — a rerun that cannot
  finish is not a pass (eighth hold review, 2026-12-06).
  The RERUN needs the same writer pause/drain as the first run,
  for its entire write phase: the drain is an OPERATIONAL GATE
  (writers paused, in-flight transactions drained), not a
  property of the runner, and the `pg_stat_activity` snapshot
  is the CHECK that the drain happened, not a way to prevent
  new writers — if writers cannot be paused for the rerun
  either, do not run it concurrently with live play. Never sum
  across run_ids,
  and never derive live awards by subtracting section totals
  from cumulative badge totals (Part 2 no longer reports
  cumulative totals at all).

### Step 4 — App smoke (clone-pointed local build, as in Phase B)
- CONSOLE HANDLE (sixteenth hold review, 2026-12-07): the
  `db.rpc` / `db.auth.*` console snippets below assume `db` is
  reachable — it was NOT: app.js wraps everything in an IIFE,
  so `var db` is function-scoped, not global (verified in live
  app.js). `initDb()` now sets `window.db = db` after
  createClient; assert `typeof window.db === "object"` in the
  console before any snippet that uses it, and write the
  snippets as `window.db.rpc(...)` / `window.db.auth.*`. A
  module-scoped or IIFE-scoped `db` breaks them — the assertion
  is the check, not an assumption.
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
  `window.db.auth.signInWithPassword(...)`, which replaces
  `currentUser` without a reload — the sign-out button reloads,
  so it cannot produce this interleaving on its own); let the
  first load resolve. Assert the first load wrote NOTHING — no
  `scorecardData` change, no DOM paint, no error placeholder —
  for B's session. Then assert the FRESH load under B renders:
  the listener's fresh-load trigger (initAuthGenListener,
  sixteenth hold review) loads B's own profile when the profile
  panel is open — a cleared scorecard that stays blank is a
  FAIL, not a pass. Repeat with the target as your OWN profile
  (A's own profile open, switch to B): the stale load must not
  paint A's scorecard over B's view. The captured AUTH
  GENERATION checked inside `refreshProfileScorecard` is what
  stops it; the generation alone would not.
  - SIGN-OUT MID-LOAD (fifth hold review, 2026-12-06): same
    setup, target held open, sign out while the scorecard RPC is
    in flight (console `window.db.auth.signOut()` WITHOUT the reload
    the button does, so the page stays alive): the load must
    write nothing — no paint, no error placeholder — and
    `goodScorecardAuth` must not record the signed-out load.
  - SAME ACCOUNT, NEW SESSION — TOKEN REFRESH (fifth hold review,
    2026-12-06): the case the user-id check could NOT catch.
    Same setup, target held open, NO new profile load: while the
    scorecard RPC is in flight, replace A's session in place
    (console `window.db.auth.refreshSession()` — fires TOKEN_REFRESHED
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
    RPC is in flight, sign OUT (console `window.db.auth.signOut()`
    WITHOUT the reload the button does, so the page stays alive)
    and then sign back in AS THE SAME ACCOUNT A (console
    `window.db.auth.signInWithPassword(...)` with A's credentials — a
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
    response: in the console, wrap `window.db.rpc` for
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
- RENDER FIRST + FIRE-AND-FORGET (fifteenth hold review,
  2026-12-07): the scorecard renders before the achievement
  calls return — a slow `check_achievements` must not delay
  the profile appearing. `noteAchievements` returns
  immediately: campaign actions do not wait on the achievement
  RPCs. There is NO requirement that `db.rpc()`'s own return
  expose `.catch()` — the fourteenth-hold draft's last bullet
  here required it and contradicted the implementation (§6k1).
  What Step 4 checks instead is THENABLE CONSUMPTION AND
  INDEPENDENT DISPATCH (the §6k1 test, run here in the
  clone-pointed app): (a) stub `window.db.rpc` to return a `.then()`-
  ONLY object (has `.then`, NO `.catch`) whose `.then` records
  when it is consumed — call `noteAchievements()`, assert BOTH
  stubs are consumed, i.e. both requests actually EXECUTE, and
  no unhandled rejection escapes; (b) stub `window.db.rpc` to THROW
  SYNCHRONOUSLY for the first name only — assert the second RPC
  STILL dispatches and executes; (c) force one to reject
  (rejected promise for one name only) and assert the other
  STILL dispatches. A builder return that is never consumed may
  never start its request — counting two `window.db.rpc()` calls is
  NOT enough.

### Step 5 — Report
Report to Nathan: clone refresh result, chunk-1 apply result,
probe results per badge (including every negative test),
backfill freeze time + dry-run counts vs the per-section ACTUALS
from `achievement_backfill_runs` (inserted events and new awards,
not pre-insert checks or cumulative totals), idempotency re-run
result (all-zero run row), and the app smoke result. SIXTEENTH
HOLD REVIEW (2026-12-07): the report is also the pause evidence
— print the writer-pause attestation row (id, started_at,
ended_at) and the audit's scope (id, audited_at, live_event_count,
newest live (created_at, id)) next to the live counts Part 2
printed, plus the three acceptance ids (first run, rerun, audit).
A report without the attestation and the audit scope is
incomplete: the pause is a hard gate, not a note.
Production run needs his explicit go-ahead after that report —
same rule as Phase B.

## 4. Files

- [achievement-tracker-wave1-chunk1.sql](sandbox://workspace/dnd-hub/migrations/achievement-tracker-wave1-chunk1.sql)
- [achievement-backfill-wave1.sql](sandbox://workspace/dnd-hub/migrations/achievement-backfill-wave1.sql)
- [achievement-tracker-design.md](sandbox://workspace/dnd-hub/achievement-tracker-design.md) (updated: Q1 locked, wave counts stated once — 15 designed, 14 active, 1 deferred, 7 in Wave 2; registry 22 definitions, 14 active — a_story_worth_playing deferred, eighth-hold lock-order + backfill-integrity fixes)
