count's data. TOKEN_REFRESHED / USER_UPDATED /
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
  // auth-generation + account che