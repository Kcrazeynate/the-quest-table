ion.user.id !== prevId)) {
        clearRenderedScorecard();
      }
    }
  });
}
// Call once, in initDb() right after createClient:
//   initAuthGenListener();
// initDb() already returns early if db exists, so the listener is
// registered exactly once even if initDb() is re-entered.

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
  if (gen !== profileLoadGen) return; // stale: a newer load started
  if (auth !== authGen) return; // stale: session replaced (sign-out, switch, refresh)
  // Session boundary: the user who started this load is no longer
  // signed in (signed out, or another account signed in). Never
  // write another session's profile data — or its error box — into
  // this DOM. This check runs before ANY write below.
  if (!currentUser || currentUser.id !== myId) return;
  if (target !== (viewedProfileId || currentUser.id)) return; // viewing someone else now
  if (res.error || !res.data) {
    // Preserve the first successful render (fourth hold review,
    // 2026-12-06; keyed to auth generation by the fifth): if this
    // target already rendered for THIS session and account, a
    // failed OPTIONAL refresh keeps the good scorecard on screen
    // and writes nothing. The error placeholder is only for an
    // INITIAL load failure, when there is nothing good to
    // preserve — and it is neutral, not a claim about a database
    // update that may or may not have happened.
    if (goodScorecardTarget === target && goodScorecardAuth === auth && goodScorecardUser === myId) return;
    ["achievements", "completed", "levels", "characters"].forEach(function (n) {
      var box = $("scorecard-" + n);
      if (box) box.innerHTML = '<p class="empty">Could not load the game record. Try again later.</p>';
    });
    return;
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
  await refreshProfileScorecard(target, gen, auth, myId);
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
  there is nothing to toast fro