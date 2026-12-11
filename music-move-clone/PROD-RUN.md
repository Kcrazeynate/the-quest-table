# Music move — production run (flip stage)

Run 2026-12-11, on Nathan's Go ~09:42 PT ("Go — flip production music to the bucket").
Outcome: **the code is in the repo as v437 and verified, but the GitHub Pages build
ERRORED, so the live site still serves v436. The flip is NOT live yet.** No
shake-loose commit was pushed — that needs Nathan's separate one-time approval.
No music has been deleted from GitHub or the local tree.

## What was ported

The clone-tested patch from `music-move-clone/test-app/app.js` was applied to the
current live tree's app.js (which was v436) as a 4-hunk patch, not a wholesale copy,
so nothing from v436 was lost. After porting, the live tree's app.js differs from
the staged copy by exactly one hunk: the staged copy's `window.__musicTest` block,
which is marked clone-test-only in its own comments and was deliberately NOT
shipped. `node --check` passes on the ported file.

The ported changes, identical to what the clone test ran:

1. `MUSIC_BASE_URL = "https://pub-bb3758ec51924f839933b4f58fc6b523.r2.dev/"` and
   the load-time transform rewriting every track's `file` from
   `assets/music/<name>` to the bucket URL by basename. Titles, gains, mood lists
   unchanged; `file` stays an opaque string for all consumers, so music_state
   sync between phones is untouched.
2. `crossOrigin = "anonymous"` on both music elements at creation (plan §4
   Risk 1 — without it the cross-origin player runs silent through Web Audio).
3. The one-time disabled-tracks remap: `hub-music-disabled` entries saved under
   old relative paths are rewritten to bucket URLs, so pre-move disabled tracks
   stay disabled (checker fix from the plan, §7).
4. The travel entry Nathan approved ~09:39 PT:
   `travel-voyages-of-the-valiant.mp3`, "Voyages of the Valiant", gain 0.55.
   The player now lists exactly 128 tracks, matching the bucket manifest both
   ways (verified in the addendum to REPORT-part2.md).

## Version

**v437** — `index.html` script tag bumped to `app.js?v=437`; version-log entry
added at the top of `version-log.md` in the log's existing style, describing the
flip and stating that deletion has NOT happened.

## Deploy

Surgical upload only (script:
`music-move-clone/prod-run/upload_v437.py`, adapted from the v436 run's script) —
the full-tree `upload_hub.py` walk was NOT used, so no scratch folders were swept
into the repo. All three files confirmed in the repo with blob SHAs matching the
local tree byte-for-byte:

- `app.js` — PUT, repo SHA = local SHA (752581467b…)
- `index.html` — PUT, repo SHA = local SHA (e707f3a849…)
- `version-log.md` — PUT, repo SHA = local SHA (4a0434618d…)

Repo HEAD after the run: `d1aecd331b05` (the version-log commit, last of the three).

## Pages build outcome — ERRORED

The Pages build for HEAD (`d1aecd331b05`, created 2026-12-11T17:43:42Z) sat in
"building" for about 12 minutes and finished at 17:55:52Z with status **errored**,
error message "Page build failed." This is the same GitHub Pages flakiness seen
repeatedly on 2026-12-10 (the v413 and v415 builds needed Nathan-approved
shake-loose commits). Per the run's instructions, the run stopped here: **no
shake-loose commit was pushed.** The next step is Nathan's call — a one-time
approval for a shake-loose (no-change) commit to re-trigger the build, as on
2026-12-10.

## Live verification

- Served site at the end of the run: still **`app.js?v=436`** (the errored build
  never published). The served app.js therefore does not yet contain the bucket
  base URL or the travel-voyages entry — that check passes against the repo copy
  (blob-identical to the local tree, which contains both) and will pass against
  the served copy once a build succeeds.
- Bucket side, fetched exactly the way the flipped app builds the URL
  (`MUSIC_BASE_URL` + basename): a range request for
  `travel-voyages-of-the-valiant.mp3` returned **HTTP 206** with exactly the
  1,000 bytes requested, `Content-Type: audio/mpeg`,
  `Content-Range: bytes 0-999/2676452`, `Accept-Ranges: bytes`. The bucket is
  ready; only the Pages build stands between here and live.

## Phone check Nathan needs to do (once the flip is actually live)

After a successful build publishes v437, on his phone:

1. Open The Quest Table, play music — a track starts and plays audibly
   (this is the crossOrigin check: silent-while-playing would mean it failed).
2. Switch the mood — music follows the new mood.
3. Pause, wait, resume — the same track picks up at the paused place.
4. Bonus: "Voyages of the Valiant" can now appear in the travel mood.

Until that check passes, nothing is deleted.

## Deletion stage — NOT done, still waiting

No music file has been deleted from GitHub or from the local tree in this run.
The deletion stage (plan §3.6) still waits for Nathan's phone check of the live
flip to pass. It includes the `upload_hub.py` skip-list change (exclude
`assets/music/` and add a delete path) so a later ordinary deploy cannot
re-upload the ~819 MB library and silently undo the move, and the tree-based
single-commit deletion script, clone-rehearsed before production.
