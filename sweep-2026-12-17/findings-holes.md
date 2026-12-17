# Sweep 2026-12-17 — Lens 1: HOLES (defects / regressions)

**Scope:** Report only, no code changes. Code pass over live v490 tree at
`~/workspace/dnd-hub/` (`app.js` 32,500 lines, `index.html`, `styles.css`,
`dice3d.js`, `levelup-logic.js`, `class-data.js`; Edge Function source
`fix-rehearsal/2026-12-16-ai-dm-phase3/function/gemini-ai-index.ts`, live v11),
checked against `fix-batch.md`, `version-log.md`, and
`map-review-2026-12-16/REPORT.md`. The map review's 18 findings are **not**
re-reported here — the map overhaul owns them. Every finding below was
verified in the code in front of me and cites it; line numbers are app.js
unless stated otherwise.

Ranked worst first. Severity = user impact. Size = rough fix size S/M/L.

---

## 1. The update notice can never be satisfied after a styles-only release — Reload loops forever

- **Severity:** Medium-high — every user on the current build is affected;
  the notice's own Reload button does not clear it.
- **Size:** S
- **Evidence:** The update checker (app.js ~32393–32495, the trailing IIFE)
  compares two numbers that styles-only releases deliberately drive apart:
  - `runningVersion()` parses only the `app.js?v=NNN` script stamp.
  - The served number comes from `version.json`'s `appVersion`.
  - Its own header comment assumes the two are the same number ("version.json
    is written at deploy time with the same number").
- That assumption is false right now, in the shipped tree: `version.json`
  reads `{"appVersion": 490}` while `index.html` loads `app.js?v=489`
  (styles stamp `styles.css?v=290`). v490 was styles-only (fix-batch 124,
  version-log v490: "no app.js"), as were v483 (app stamp stayed 482) and
  v486 (styles-only). So a fully up-to-date v490 user has running = 489,
  served = 490, and the "A new version of The Quest Table awaits" notice
  fires. Tapping **Reload** reloads the same `app.js?v=489` — the notice
  returns on the next check (20 s after boot, then every 4 min / on focus).
  The only escape is the × dismiss, which remembers version 490 — i.e. the
  dismiss works and the primary action does not.
- **What breaks:** Users are told an update exists that they cannot install,
  repeatedly, after every styles-only release. It also trains users to
  dismiss a notice that is sometimes real.

## 2. The v485 delete sweep kept the confirm but not the error check — a failed delete looks exactly like a successful one that "didn't take"

- **Severity:** Medium — silent failure on destructive actions; the user
  re-opens the same list, sees the item still there, and gets no reason.
- **Size:** S (same one-line pattern at each site)
- **Evidence:** These handlers `await` the delete and then reload the list
  without ever reading the result:
  - DM animation delete — app.js ~19858: `await db.from("dm_animations").delete()…; loadDmAnimations();`
  - Quest delete — ~23237: `await db.from("quests").delete()…; loadQuests();`
  - NPC delete — ~23296: `await db.from("npcs").delete()…; loadNpcs();`
  - Map place delete — ~28527: `await db.from("map_markers").delete()…; loadMapView();`
  - Places-list delete (same `npcs` table, second surface) — ~28700
  - World unsave — ~29133: `await db.from("table_saved_maps").delete()…; loadTableWorlds();`
    (its sibling **save** handler directly above, ~29124, *does* check
    `r.error` and alerts — the pair is inconsistent within one function.)
  - Same shape in the AI DM collection flow, ~15104–15110: in
    `aiDmWriteAnswer()` the withdraw `delete()` and the supersede `update()`
    are unchecked — only the final `insert()` checks `ins.error`. A failed
    withdraw silently leaves the endorsement standing.
- **Contrast (proof this is a regression of consistency, not house style):**
  vault character delete (~5719), story delete (~11432), and the
  notification-device remove (~15847, the very control that prompted
  fix-batch 98) all capture the result, check `.error` (push remove also
  checks the returned row count, because RLS can silently filter), and tell
  the user. The v485 sweep converted the *controls* to the trash-can +
  named-confirm pattern app-wide but left these handlers' error paths behind.
- **What breaks:** On any RLS denial, offline drop, or server error, the
  confirm closes, the list re-renders unchanged, and nothing says why.
  Per the site's own locked button rule, that is a silent tap.

## 3. A pending AI DM roll request never expires, is not tied to its campaign, and is consumed *before* its fulfilment call is known to have landed

- **Severity:** Medium — can stall an AI DM round, or fulfil a request with
  the wrong roll.
- **Size:** S–M
- **Evidence:** Only two sites in app.js touch `qtPendingRollRequest`:
  - Set — ~15075, in `bindCollectionControls()`: tapping **Roll** on a roll
    request stores the request id in `localStorage` and switches to the
    Dice tab. Nothing records which campaign/character it belongs to, and
    nothing ever clears it except consumption (no tab-switch, sign-out, or
    age cleanup — grep shows no other removal site).
  - Consumed — `saveRoll()` ~23732–23737: on *any* later roll saved through
    the Dice tab's `doRoll` path, if the key exists and the *current*
    campaign has `ai_dm_books_enabled`, the key is removed first and then
    `db.functions.invoke("gemini-ai", {action:"dm_intake", roll_id})` is
    fired **without `await` and without a `.catch`** — an unhandled, unretried
    call.
- **What breaks, concretely:**
  1. Tap Roll, change your mind, play normally: days later, in a *different*
     AI-DM-books campaign, your next unrelated Dice-tab roll is shipped to
     the function as the fulfilment of the stale request (the client checks
     only the current campaign's books flag, never that the roll, character,
     or campaign matches the request).
  2. If the invoke itself fails (offline, function error), the request id
     has already been deleted from localStorage, so the real fulfilment
     trigger is lost with no message anywhere; the round is left waiting on
     a roll that, from the client's side, already happened.

## 4. Battle deletes route through `combatRetry`, which returns the error — and both callers throw the return value away

- **Severity:** Medium — "Clear Battle" can appear to succeed while the
  battle is still in the database.
- **Size:** S
- **Evidence:** `combatRetry()` (~23956) retries only on deadlock code
  `40P01` and then *returns* the result, error included. Its two delete
  callers ignore that return:
  - Combatant remove — ~24324: `await combatRetry(… combatants.delete() …);`
    then `loadCombatants(); noteWriteBackSkips();` unconditionally.
  - Clear Battle — ~24712: `await combatRetry(… delete all combatants …);`
    after which the flow unconditionally resets local state
    (`currentTurn = 0; battleState = {round: 1, …}`), saves that state, and
    reloads. The steps before it (write-back, outcome, XP award) have
    already run.
- **What breaks:** A non-deadlock failure (RLS, offline) leaves the rows
  standing; the reload resurrects the "cleared" battle on screen with its
  turn state reset to round 1 — a worse state than a plain failure message,
  and no error is ever shown. (Fix-batch 55 already parks a "Clear Battle
  did not clear on two clicks" report; this is a code path that can produce
  exactly that symptom without any message.)

## 5. Phase 3's NPC "met" flag has no client surface at all — the DM seat cannot see it or correct it, despite the schema promising both

- **Severity:** Medium-low — a wrong AI flip is invisible and uncorrectable
  in the app.
- **Size:** S–M
- **Evidence:**
  - The Phase 3 SQL (`fix-rehearsal/2026-12-16-ai-dm-phase3/sql/ai-dm-phase3.sql`
    ~130–137) adds `npcs.met` / `npcs.met_where` with the comment that the
    flag is *"correctable by the DM seat."* The Edge Function flips it on
    `state_delta.npcs_met` (function ~3483–3495), matching NPCs by
    case-insensitive name among up to 100 unmet rows.
  - In `app.js` there is **no** read or write of `npcs.met` / `met_where`
    anywhere (grep: zero hits outside the State renderer). `loadNpcs()`
    (~23262) selects `*` but renders only name, kind badge, notes, image,
    and the delete trash-can — no met indicator, no toggle. The State tab's
    "People met" card (~16318) is a read-only rendering of the State
    version's `npcs_met` list, with no correction control; editing the
    State's prose (the Phase 3 DM tools) does not write back to `npcs.met`,
    and the function's next State version is rebuilt from the `npcs` rows
    (function ~3116), so a wrong row-level flip re-enters the State the
    DM just corrected.
- **What breaks:** If the AI marks the wrong same-named NPC met (or misses
  one), the DM has no way to know from the NPC list and no in-app way to
  fix the underlying flag — the correction surface the design/SQL describes
  does not exist in the client.

## 6. State tools vanish exactly when an AI DM campaign has no database State version yet

- **Severity:** Low-medium — the DM seat loses Edit State / Version history
  in the one state where seeding a correction by hand matters most.
- **Size:** S
- **Evidence:** `loadState()` (~16072–16115): `renderStateTools()` is called
  only inside the `dbState && dbState.is_ai_dm && dbState.found &&
  dbState.state` branch. Any AI-DM-enabled campaign whose
  `get_campaign_state` answer is `found:false` (enabled but no turn has
  written a version yet — e.g. right after the Campaign Settings switch or
  a failed starter handoff) falls into the file branch, which renders the
  file State (or "No campaign state yet…") and never renders the tools.
  `renderStateTools()` itself (~16134) gates only on `can_control`, not on
  a version existing, so the tools *could* render there — the call site is
  what's missing.
- **What breaks:** No error, no dead button — the controls simply aren't
  there, and nothing tells the DM they'll appear after the first AI turn.

## 7. Ended campaigns still offer "Leave table" on the Profile cards — the v482 ruling was applied to one surface only

- **Severity:** Low — inconsistency, already flagged in the v482 build
  report as needing a separate ruling; still present in v490, recorded
  here so the sweep has it in one place.
- **Size:** S
- **Evidence:** My Campaigns cards gate Leave on `!c.completed_at`
  (~29735, fix-batch 105). Profile campaign cards (`loadProfileCampaigns`,
  ~5860) render the "Leave table" button unconditionally for the group's
  representative card; the representative-campaign pick (~5828–5832)
  prefers a non-completed campaign but falls back to `group.campaigns[0]`
  when all are completed, and the button then routes into
  `leavePartyFlow` / `leaveCampaignFlow` (~5872) for an ended campaign —
  the exact offer v482 removed elsewhere.

## 8. Latent: the full-exit confirm's "last character" count and the server's count can disagree for a pending character

- **Severity:** Low — no current flow produces the divergent state (this is
  the item-102 checker's own caveat, verified still present in v490 code);
  recorded as a latent hole, not a live defect.
- **Size:** S
- **Evidence:** `leaveTableCharacter()` (~2334) counts "others" from
  `charByPlayer`, which `loadCharacters()` builds skipping
  `join_mode = "pending"` rows (~17955 per the 102 checker record). The
  v488 server function counts every remaining row at the table, pending
  included. In an approved-plus-pending same-table state, the confirm
  would promise the full exit ("you leave the table too") that the server
  then does not perform — the character vaults, membership stays, and
  after the reload the table is still there, contradicting the confirm
  the user just accepted.

---

## Known-open, not new (not counted above)

- **Fix-batch 97, Part B** — the music pause bookmark is still two
  in-memory variables (`musicPausedFile` / `musicPausedPos`); an iOS page
  discard still loses the paused spot. Freshly diagnosed 2026-12-17
  against v487 (`fix-rehearsal/2026-12-17-item97-parts2b-diagnosis/`,
  Part 2 closed as covered by v457+v462, Part B confirmed open) with a
  staged build already in `fix-rehearsal/2026-12-17-item97-partb/`.
  Not re-reported as a sweep discovery.
- **Fix-batch 28** (AI Chat watcher hours as a Settings value) and other
  pre-v483 open batch items were not re-audited as holes; they are
  unbuilt features, not defects in shipped code.

## Minor note (risk, not a current break)

- The lazy loaders pin `class-data.js?v=1` and `levelup-logic.js?v=1`
  (app.js ~2069–2072) while `_headers` serves both paths
  `Cache-Control: public, max-age=2592000, immutable`. The discipline that
  makes this safe is a manual stamp bump on every content change (the
  pattern `dice3d.js?v=50` and `config.js?v=5` follow). Nothing is stale
  today — class-data last changed before the v=1 stamp was introduced —
  but a future class-data fix shipped without bumping `v=1` would not
  reach cached users for up to 30 days, with no error anywhere.

## Areas checked and clean

- **DOM wiring:** every `getElementById` / `$(…)` / `querySelector('#…')`
  target in app.js exists in index.html; every generated-HTML inline
  handler names a defined function; every `data-tab` target has a panel.
  The three button ids with no direct JS reference (`dm-ai-send-btn`,
  `map-mode-hide`, `map-mode-measure`) are in fact handled — by form
  submit and by the generic `.map-modes .mode-btn` handler (~31884).
- **CR dropdown (v489 / item 104):** the `_`-key filter is in place
  (~10352), and it is the only enumeration of the `QT_CLASS_DATA` tables
  that renders keys — no sibling dropdown kept the bogus-entry bug.
- **Character-card duplicate header (v490 / item 124):** the appended CSS
  block is correctly scoped with `:not(.pending-card)`; no other
  `.card-open` variant is caught by it.
- **Confirm-dialog placement (v486 / item 100):** the math checks out —
  base `.modal` padding 1rem + `.modal-box` margin 1rem = 32 px, and the
  appended rule makes the top padding `1rem + safe-area-inset`, i.e.
  91 px total on a 59 px-inset phone, 32 px where the inset is 0.
- **Starter framework failures (Phase 3):** both call sites surface
  failure — the start flow's done screen states the framework could not
  be written and the AI stays off (~13240 area, `starterStartFrameworkFailed`),
  and the handoff switch re-renders the card with the reason and a
  flip-to-retry note (~29475). Neither blocks a start nor strands a switch.
- **Phase 3 RPC backing:** `get_campaign_state`, `…_history`,
  `update_campaign_state`, `restore_campaign_state`, and
  `get_ai_dm_turn_audit` are all defined in the shipped Phase 3 SQL;
  the Phase 2 RPCs the client calls (`set_ai_dm_books_enabled`,
  `ai_dm_release_round`, etc.) are defined in the Phase 2 SQL. No
  UI-without-backing found in the v483–v490 work other than finding 5.
- **Edge Function `generate_image`:** returns "not available yet"
  server-side, but no client code calls it — no dead UI control.
- **Deletes that do it right:** vault character, story, and
  notification-device deletes all check errors (see finding 2's contrast).
- **Discord section:** every save/clear/toggle/test handler checks its
  RPC/invoke result and reports on the note line.
- **Modals:** every modal inventoried has a working exit (button,
  backdrop, and/or Escape); the party-switch choice and heal picker —
  the two promise-based modals without Escape — both carry explicit
  Cancel buttons. No modal trap found.

*Sweep Lens 1 only — no code, data, or settings were changed.*
