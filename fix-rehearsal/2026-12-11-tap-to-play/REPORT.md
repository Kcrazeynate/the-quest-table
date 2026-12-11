# Tap-to-play a specific track — staged build report

Nathan approved 2026-12-11 ~11:12 PT ("Build tap-to-play a track next").
Built on the v438 tree, assembly-line style: isolated copy, harness,
layout check. **Nothing deployed** — no version bump, no version-log
entry, `upload_hub.py` not run, the live tree at `~/workspace/dnd-hub`
is byte-identical to the pristine copies in this folder (verified
with `cmp` at the end of the run). The v438 upload still owns the
launch gate; this ships as the next version after it.

## What was built

In the Music tab, each track's title is now a button. Tapping it plays
that song right now, for the whole table:

- The pick goes through the exact path an advance pick already uses —
  `musicPlayTrack(track, 0, isFollow=false, cut=true)` — which shares
  the pick through `musicWriteTrackState`. Other phones follow it like
  any other track change (Realtime / resync), no parallel mechanism.
- The title button is a real `<button>`, so the locked button rule
  comes free: the global `:active` press sink and the delegated tap
  tick (Android vibrate / iOS switch overlay) both cover it with no
  extra wiring. It is styled to keep the row's plain-text look
  (transparent, inherited colour and font, left-aligned). The On/Off
  pill is untouched and stays a switch that shows its state.
- The row for the song currently playing on this phone gets a small
  muted "Playing" tag (the existing `.meta` style, one small rule to
  keep it from flexing). It refreshes whenever the list renders —
  including right after a tap — so it is a browsing aid; the status
  line above the player remains the live one.
- The shuffle queue is aligned to the pick, so when the picked song
  ends, the advance continues after it instead of replaying whatever
  the queue happened to hold next.

One supporting change: `musicWriteTrackState` now includes the
current `mood` in its single update (it already wrote `track` and
`started_at` to the same row). In every existing flow the value
written is the mood already in force, so nothing changes for them;
the field exists so a cross-mood pick is one atomic write (see
below).

## Deliberate choices (made as specified, on the record)

- **Cross-mood tap switches the mood as part of the play.** The tab
  shows one mood at a time, but you can browse another mood's tab
  while a different mood plays. Tapping a track there moves
  `musicMood` first, rebuilds that mood's shuffle, and the pick's
  single share write carries mood + track + started_at together —
  so the other phone never sees a mood change land a beat before
  the track belonging to it (its mood-change advance would otherwise
  pick and share a random track of the new mood first).
- **A turned-Off track still plays when tapped.** Off governs the
  shuffle, not a deliberate pick. The toggle itself is unchanged.
  One honest consequence, inherited from the existing follow rule:
  another phone that has the same track turned off on *its* device
  will not follow this pick — that is how every shared pick already
  behaves for per-device Off lists.
- **A paused phone starts playing.** The tap is a play command:
  `musicPlaying` is set and the track starts on this phone too.
  `musicPlayTrack` already clears the pause bookmark on any fresh
  track start (v405), so the old track's bookmark is gone and a
  later Play resumes the picked track, not the abandoned one.
  Verified in the harness (A6).
- **Tapping the song already playing restarts it from the top**,
  re-shared with a fresh `started_at`, so both phones restart
  together (harness A4).
- **Cut, not crossfade.** The tap abandons the current song on
  purpose, so the outgoing element is paused at once — the same cut
  `musicStart` uses when restarting a stale shared track. (The
  natural advance and the skip-vote path still crossfade as before;
  this only changes what a deliberate title tap does.)

## Edge cases, ruled

- **No campaign open:** the tap does nothing — there is no table to
  share the pick with. Rows still render. (Harness B.)
- **Shared state not loaded yet (`musicReady` false):** the pick
  still plays on this phone; `musicWriteTrackState` already no-ops
  until the state loads, so the pick simply is not shared. No new
  failure mode. (Harness C.)
- **Rapid double-tap on two different tracks:** a 400 ms guard
  window — the first pick stands, the second tap is ignored. Two
  racing picks could otherwise leave the shared row naming whichever
  write landed last, which need not be the song this phone ended on.
  A tap after the window works normally. (Harness A7.)

## Verification

- `node --check` on the patched `app.js`: passes.
- **Harness** (`harness.js`, the real SFX + Music chunks extracted
  verbatim from the patched `app.js`, mocked audio, a recording db
  stub, and a minimal fake DOM so the shipped `renderMusicTab`
  markup and its own attached click handlers are what get exercised):
  **41 passed, 0 failed.** Covers the render (one play button per
  track, toggles intact, Playing tag on the current row only), a
  normal tap (one share write with track + mood + fresh started_at,
  local cut play, tag moves), an Off-track tap, a same-track restart,
  a cross-mood tap (exactly one write carrying both mood and track),
  the paused-phone tap (bookmark cleared), the double-tap guard, the
  no-campaign no-op, and the not-ready local-only play. Run against
  the pristine v438 file, the harness refuses to run — the feature
  is absent there — confirming it tests the new code.
  Two early failures during development were the harness tapping
  inside the guard window in fake time (the guard working as
  designed); the scenarios now step past the window explicitly.
- **Regression:** the v421 music regression harness
  (`regression-v421-on-work.js`, a path-swapped copy of the
  2026-12-10 stranded-battle harness) scores **identically on the
  pristine v438 tree and on the patched tree — 28 passed, the same
  6 failed** (watchdog-reload and bookmark-resume cases written
  against the v421-era file; they fail the same way with no patch
  applied). The patch introduces no regression the suite can see;
  the 6 are pre-existing harness drift, flagged here rather than
  fixed, as they are outside this build.
- **Layout** (headless Chromium, the real patched `styles.css`,
  exact row markup, 390 px, both themes — `fixture-dark.html`,
  `fixture-light.html`, `shot-dark.png`, `shot-light.png`): no page
  overflow, no row overflow, a deliberately long title wraps inside
  its row with the toggle and Playing tag staying put. The title
  button computes to transparent background, weight 400, zero top
  margin (the global gold-button paint fully overridden); the Off
  row keeps its muted struck-through look in both themes (dark
  `rgb(179,162,132)`, light `rgb(74,52,19)`). Toggle alignment
  parity-checked against the shipped markup: the toggle sits 8 px
  below the title's border-box top versus 6 px for the old span
  (the pre-existing offset from the global button margin, halved by
  flex centring) — a 2 px difference from the button's padding,
  not a visible change.
- **Patch round-trip:** `tap-to-play.patch` applied to a fresh copy
  of the pristine files reproduces the work copies byte-for-byte
  (`patch -p1` + `cmp`).

### Harness limits, honestly

The sandbox cannot reach Supabase, so the db layer is a stub that
records update payloads — the harness proves the app *sends* the
right single write, not that a second phone follows it. The follow
path itself is the shipped one (advance picks already travel it),
and the real two-phone check stays Nathan's, on his phones, after
the ship — same as every music build. The layout fixture is the
row markup in isolation, not the full app page.

## What the production ship needs

1. Apply `tap-to-play.patch` to the then-current tree (it is cut
   against v438; if the tree has moved, re-cut from `work/`).
2. Bump the version in `index.html` (`app.js?v=`) and add the
   version-log entry — deliberately not done here.
3. Deploy `app.js`, `styles.css`, `index.html`, `version-log.md`
   via `upload_hub.py`. No database change, no new files, no asset
   changes.
4. Phone check (Nathan's): open the Music tab, tap a song title —
   it should start at once on both phones; tap one from another
   mood's tab — the mood and song should change together; tap the
   playing song — it should restart on both phones.

## Files in this folder

- `tap-to-play.patch` — the whole change (app.js + styles.css)
- `work/` — the patched files (app.js, styles.css, index.html
  carried along unchanged for reference)
- `pristine/` — the v438 originals the patch was cut against
- `harness.js` — the 41-check harness (`node harness.js`;
  `TAP_APP=` points it at another app.js)
- `regression-v421-on-work.js` — the path-swapped v421 regression
- `fixture-dark.html`, `fixture-light.html`, `fixture-oldmark.html`,
  `fixture-template.html` — layout fixtures
- `shot-dark.png`, `shot-light.png` — layout screenshots at 390 px
