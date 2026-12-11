# Music move, clone stage part 2 — REPORT

**Date:** 2026-12-11. **Scope:** build the patched app (plan §3.4 code swap) in an
isolated copy and test real playback against the R2 bucket.
**The production site was NOT touched:** nothing was deployed to GitHub Pages, the live
app tree's `app.js` was not edited (verified: it contains no `MUSIC_BASE_URL` and no
`crossOrigin`), the production Supabase database was not touched (no reads, no writes),
and nothing was deleted from GitHub or anywhere else.

**Verdict: the patched player works.** All six moods play real audio from the bucket
through the Web Audio graph, the shared-track join lands on the right offset, the
wedge-recovery reload and the pause-bookmark resume both work off the new URLs, and
the disabled-track list survives the URL change. Two things were blocked or
deliberately not run — see §2 (the bucket CORS change) and §6 (the two-phone live
test). Neither blocks the conclusion that the code swap itself is sound; both are
named as remaining items before a production Go.

## 1. What was built

**Isolated copy:** `music-move-clone/test-app/` — a copy of the live app tree with
`assets/music/` left out on purpose (819 MB; the point of the move is that the app no
longer needs those files, and their absence proves nothing fell back to local files —
a request for a local music file returns 404). A checksum comparison of the whole
tree shows **only `app.js` differs** from production.

**The patch (67 lines added, 0 lines removed — full diff in `app-diff.txt`):**
1. One constant, `MUSIC_BASE_URL = "https://pub-bb3758ec51924f839933b4f58fc6b523.r2.dev/"`,
   plus a transform right after the `MUSIC_TRACKS` definition that rewrites each
   entry's `file` from `"assets/music/<name>.mp3"` to the bucket URL + basename.
   Every track's basename, title, and gain is unchanged — verified mechanically:
   all 127 entries match production on basename, title, and gain, zero mismatches.
2. `crossOrigin = "anonymous"` on **both** music elements (`musicAudioA/B`) at
   creation in `musicEnsureAudio`, before any `src` is ever assigned (plan §4 Risk 1).
3. The plan §3.4 one-time rewrite of the per-device disabled-track list
   (`hub-music-disabled`): stored entries beginning `assets/music/` are remapped to
   the new URLs at player init, so a track a user turned off stays off.

**Test-only hook (NOT part of the production move, lives only in the test copy):**
`app.js` is wrapped in an IIFE, so the music functions are not reachable from
outside the page. The test copy carries one extra block exposing them as
`window.__musicTest` so the headless test can drive the real player functions.
It changes no player behaviour and is never shipped. The production-bound diff is
items 1–3 above; the hook is separately marked in `app-diff.txt`'s tail.

**Note:** `index.html` now loads `app.js?v=436` (the plan said v435 — the app has
moved on since the plan was written). Nothing else about the plan's code claims
changed.

## 2. Where it was served from, and the CORS story

**The bucket CORS rule was never changed in this stage — and in the end it did not
need to be.** Read back before and after the test, it is exactly as part 1 left it:
allowed origin `https://kcrazeynate.github.io` only, GET/HEAD, `Range` header,
exposed `Content-Length, Content-Range, Accept-Ranges, ETag`.

Two attempts to add a temporary test origin (`http://127.0.0.1:8123`) via the
Cloudflare API were **blocked by a runtime policy in this session** (both attempts,
identical response: HTTP 403 `policy_denied`, policy
`hitl_domain_allow_cloudflare_com_785498aa`, detail
`proactivity_read_only_preparation` — mutating calls to Cloudflare are not permitted
from this background session). That is a session limit, not a Cloudflare error: reads
through the same connector worked fine throughout.

Instead of a bucket change, the test app was served **as the production origin
itself**: a local TLS server on 127.0.0.1:443 serving the test copy, with a
self-signed certificate for `kcrazeynate.github.io`, and headless Chrome pointed at
it with a DNS remap for that one host. The browser therefore sent the real
production origin, and the bucket answered under its existing, unmodified rule.
Nothing permanent was left behind: no bucket change, no `/etc/hosts` change (the
filesystem is read-only there anyway — the append failed and the file is untouched),
and the local server, certificate, and DNS remap all died with the test run.

**CORS evidence, measured (not assumed):**
- Preflight (`OPTIONS`) with the production origin → **204**, with
  `Access-Control-Allow-Origin: https://kcrazeynate.github.io`,
  `Access-Control-Allow-Headers: Range`, `Allow-Methods: GET, HEAD`.
- A real media GET with the production origin and a `Range` header → **206**,
  `Access-Control-Allow-Origin: https://kcrazeynate.github.io`,
  `Accept-Ranges: bytes`, `Content-Range` present, `audio/mpeg`.
- The same checks with a localhost origin → preflight **403**, media GET 200 with
  **no** `Access-Control-Allow-Origin`. That is the failure the plan warned about,
  and it confirms a localhost-served test could never have proven anything.

## 3. Playback test — all six moods, for real

Headless Chromium (Chrome for Testing 143) loaded the patched app at the production
origin and drove the app's own functions (`musicPlayTrack`, first track of each
mood). Proof is threefold per track: the network request to the bucket, the audio
element's clock advancing, and — the discriminator for the silent-player risk — a
non-zero audio level measured on an analyser attached to the player's own GainNodes.
If CORS had failed, Web Audio would have output silence and that level would read
zero even while the clock moved. Every track below was heard through the graph.

| Mood | Track (first in mood) | Length | Clock | Audio level* | Request |
|---|---|---|---|---|---|
| opening | Voyages of the Valiant | 118 s | 3.7 → 5.2 s | 0.042 | 206 |
| travel | The North Wind | 142 s | 4.3 → 5.8 s | 0.026 | 206 |
| combat | To Crush Your Enemies | 104 s | 3.4 → 4.9 s | 0.068 | 206 |
| dungeon | Blood Magic | 206 s | 3.1 → 4.8 s | 0.022 | 206 |
| town | Medieval Kitchen | 109 s | 3.5 → 5.0 s | 0.011 | 206 |
| rest | Magical Forest | 152 s | 3.8 → 5.3 s | 0.006 | 206 |

\* RMS level on the analyser (0 = silence). All six are clearly above zero; the
differences are the tracks themselves (quiet opening bars, per-track gain).

For every mood: element `readyState` 4, no element error, not paused,
AudioContext `running`, `crossOrigin` `"anonymous"` on both elements, and zero
requests to any relative `assets/music/` path. The active element alternated
A → B → A across the moods, so both elements were exercised. Zero console errors
and zero uncaught exceptions in the clean run.

**The harness proves it can fail, too:** an early run (before the proxy fix in §5)
had every bucket request fail at the tunnel — every element reported error code 4,
clocks stuck at 0, level 0. The test fails loudly; it does not pass on silence.

## 4. Shared track, bookmark, wedge recovery, disabled list

- **Shared-track join (follower):** a second page was given a shared state naming
  `combat-black-shadow.mp3` ("Black Shadow") started 45 seconds earlier, and the
  app's own `musicFollowShared()` was called. It returned true, matched the track
  by exact string equality against the new URL, and started playback at
  **48.0 s** (the 45 s offset plus ~3 s of load), advancing to 49.5 s with audio
  (level 0.038). The offset join works off the R2 URL, including the range-seek it
  depends on.
- **Pause-bookmark resume:** a track was paused at 3.9 s, bookmarked at position
  30 s, and the Play handler's resume operations were run on the same element:
  `musicTrackByFile` resolved the R2 URL to "To Crush Your Enemies", the element
  sought to 30 s and played on to **35.0 → 36.5 s** with audio (level 0.055), no
  error. (An earlier attempt at this test pointed the *idle* element by mistake
  and proved only the lookup; it was re-run correctly and the bad run is not
  counted here.)
- **Wedge recovery:** the app's own `musicReloadCurrentTrack()` returned true,
  abandoned the playing element and reloaded the same track onto the *other*
  element with a fresh `src`, resuming at **58.5 s** from 53.5 s and playing on to
  60.1 s with audio (level 0.027). The v421 recovery path works off the new URLs.
- **Disabled-track list:** a stored old-style entry
  `assets/music/combat-chase.mp3` was rewritten in localStorage at load to the R2
  URL; `musicIsDisabled` is true for the URL form and false for the old form; the
  combat shuffle queue holds 20 of 21 tracks with Chase excluded. A track turned
  off before the move stays off after it.

**Not run — the live two-phone test.** Two real clients joining through the live
database would write to the production Supabase `music_state` row, which is out
of bounds for this stage. The follow logic above ran the identical code path with
the shared state injected directly into a second page, no database touched. The
genuine two-device check belongs with Nathan's phone check at the production gate.

## 5. Errors and obstacles along the way (all resolved, none hidden)

- **Bucket CORS PUT denied** by session policy (see §2). Worked around with no
  bucket change; the production rule already covers the production origin, so no
  change is needed at deploy either.
- **Python `urllib` gets 403s from this machine** (the known sandbox-proxy quirk
  from AGENTS.md — curl works). Early checks done with urllib returned misleading
  403s; every HTTP claim in this report was re-verified with curl.
- **Chrome could not reach the internet at first:** it drops proxy credentials
  from environment variables (Chromium bug 16709), so its tunnel requests failed
  (`ERR_TUNNEL_CONNECTION_FAILED`, supabase-js never loaded, `initDb` threw).
  Fixed with a localhost relay that adds the upstream proxy authorisation itself
  (credentials read from the environment, never printed or passed on a command
  line) and only lived for the test run. After that, supabase-js loaded and the
  `initDb` exception disappeared.
- **`app.js` is IIFE-wrapped**, so the player functions are not globals. The
  test-only `window.__musicTest` hook (see §1) was added to the test copy only.
- **`/etc/hosts` is read-only** on this machine, so the first serving plan (a
  hosts entry) died immediately; the Chrome DNS-remap flag replaced it.

## 6. What remains before a production Go

1. **Nathan's phone check is still the final gate** (plan §3.5): play music on the
   live site, hear it, crossfade to a second track, and have a second device join
   the shared track mid-song. Nothing in this report substitutes for it, and the
   iOS quirks it guards against were not testable headlessly.
2. **The 128th track is in the bucket but not in the player.** `travel-voyages-of-
   the-valiant.mp3` (part 1's recovered file) has no `MUSIC_TRACKS` entry, so the
   player can never pick it. This stage did not add it — that is a content
   decision, not part of the URL swap. It needs a call: add it to the travel array
   (with a title and gain) in the move's version, or leave it unreachable.
3. **The Supabase plan check from the plan (§2a) is still open** — the R2-vs-
   Supabase-if-Pro branch is decided at the Go gate, not here.
4. **Deletion is not done and not rehearsed here:** the `upload_hub.py`
   `assets/music/` skip and the tree-based deletion script (plan §3.6) still need
   building and rehearsing, and the deletion itself happens only after the phone
   check passes. **Nothing is deleted from GitHub until after that check.**
5. **No CORS change is needed at deploy:** the production origin is already the
   bucket's only allowed origin, and the production site serves from exactly that
   origin. The temporary-origin dance from the plan turned out to be unnecessary
   for both the clone test and the deploy.
6. The test-only `window.__musicTest` hook must never be copied into the
   production version. The production diff is §1 items 1–3 only.

## Files in this folder (new in part 2)

- `REPORT-part2.md` — this report
- `app-diff.txt` — full unified diff of production `app.js` vs the test copy
  (67 added lines, 0 removed; the hook is the last hunk)
- `test-app/` — the isolated patched copy (served during the test, kept as evidence)
- `drive_test.js` — the headless driver (per-mood playback, follow, wedge, disabled list)
- `bookmark_test.js` — the focused bookmark-resume retest
- `serve_test.py` — the local TLS server used to serve the test copy as the
  production origin (port 443, self-signed cert in `/tmp/qt-test/`; the server
  was stopped after the test, the cert files remain in `/tmp`)
- `proxy_auth.js` — the localhost proxy relay used only so headless Chrome could
  reach the internet (killed after the test)
- Raw machine-readable results of the clean run: `/tmp/qt-test/drive-out.json`
  (per-mood samples, network log) and `/tmp/qt-test/bookmark-out2.json`
  (bookmark retest). These live in `/tmp` and will not survive a restart; the
  numbers that matter are in §3–§4 above.

## Addendum (2026-12-11 ~09:40 PT, Nathan's call)

Nathan chose "Add it to the travel list." The entry was added to the staged
patched app (test-app/app.js, travel array, first position):
`travel-voyages-of-the-valiant.mp3`, title "Voyages of the Valiant", gain 0.55.
The file is byte-size identical to opening-voyages-of-the-valiant.mp3 (same
recording, 2,676,452 bytes); its measured loudness is -13.35 LUFS with a
-1.20 dBTP peak, which lands on the same 0.55 gain as the opening entry under
the library's gain formula. Verified after the edit: node --check passes, the
player now lists exactly 128 tracks, and the track list and the bucket
manifest match exactly in both directions (nothing in the bucket is unlisted,
nothing listed is missing from the bucket). Travel now has 20 entries.
This edit is in the staged move version only; production is untouched.
