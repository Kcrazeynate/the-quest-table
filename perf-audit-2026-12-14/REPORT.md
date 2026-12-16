**Status update (2026-12-14):** Batch A from this audit's plan was built, checked, clone-rehearsed, and **launched as v466** the same day (package: `fix-rehearsal/2026-12-14-perf-batch-a/`). Batch B (boot diet) was built, checked, clone-rehearsed, given a fix pass for its story-editor CR data-loss window and vault-tap feedback, and **launched as v467** the same day (package: `fix-rehearsal/2026-12-14-perf-batch-b/`). Batches C–D remain open.

# The Quest Table — Performance Audit

**Date:** 2026-12-14. **Scope:** measurement and inventory only. No code was changed, nothing was deployed, production was only read (public served files + page loads). Live build measured: **v465** (`app.js?v=465`, `styles.css?v=274`) at https://quest-table.pages.dev.
**Why:** Nathan's ruling (2026-12-14) — a full polish pass for load speed and smooth, non-janky rendering must be fully done before subscriptions ever charge anyone. His symptoms: "sometimes when it loads right now it still takes a while to load, the screen seems a little janky." This audit is step one: it produces the prioritised plan for that pass.
**Method:** headless Chromium (Playwright headless shell) over CDP against the live site, phone viewport 390×844 @2x, touch on. Throttled profile: Slow-4G class (1.6 Mbps down / 750 Kbps up, 150 ms added RTT) + 4× CPU throttle. Per-request wire/decoded bytes from CDP Network events; paint/LCP/CLS from performance entries and observers; long tasks from a pre-navigation PerformanceObserver. Code inventory by direct inspection of `app.js` (29,910 lines), `styles.css` (8,974 lines), `index.html` (2,775 lines). Payload sizes from the clone backend (SQL via the clone helper; production data was never queried). Raw run data: `evidence/load-results.json`, driver: `measure.js` in this folder.
**Prior work:** `~/workspace/dnd-hub/scale-audit-2026-12-11.md` suspects were each re-verified against current live code — see §5. Several have been fixed since (music hosting, host-key); the polling and pagination suspects are confirmed unchanged.

---

## 1. The measured load, up front

### Cold load, phone-class throttled (two runs)

| Metric | Run 1 | Run 2 |
|---|---|---|
| Requests | 43 | 43 |
| **Total wire weight** | **13.38 MB** | **13.39 MB** |
| Decoded weight | 16.6 MB | 16.6 MB |
| TTFB (document) | 0.61 s | 0.38 s |
| First paint / first contentful paint | 2.8 s / 2.9 s | 2.5 s / 2.6 s |
| Largest contentful paint | 9.0 s | 8.8 s |
| DOMContentLoaded | 12.3 s | 11.7 s |
| Load event (all assets done) | ~67 s | ~67 s |
| Long tasks (>50 ms) | 15, totalling 939 ms | 2, totalling 148 ms |
| DOM nodes at the gate | 2,368 | 2,368 |
| JS heap at the gate | 9.5 MB | 9.5 MB |

### Warm reload (same profile, cache on, throttled)

4.12 MB wire / 19.2 MB decoded, FCP 1.4 s, LCP 2.6 s, DOMContentLoaded 2.3 s, load event ~23 s. **A warm reload still moves over 4 MB** — see finding F3: every asset is served `Cache-Control: public, max-age=0, must-revalidate`, so the browser revalidates everything and, in this run, re-downloaded several images at full size.

### Cold load, unthrottled (contrast, through the sandbox's fast pipe)

16.0 MB wire, FCP 2.1 s, LCP 2.8 s, DOMContentLoaded 3.6 s, load event ~10.5 s. (Wire reads slightly higher than the throttled runs — a couple of image requests differed between runs; treat cold wire weight as **13.4–16.0 MB**.)

### Where the weight is (cold run 1, by request)

Images are **~12.4 MB of the 13.4 MB wire (92%)**:

| Asset | Wire | Notes |
|---|---|---|
| 12 starter-campaign covers (`campaign-*.webp`) | **~8.9 MB total** (545–971 KB each) | All 1920×1280, shown in carousel cards a few hundred px wide. Loaded **eagerly at boot** — see F1 |
| `home-bg-left.jpg` + `home-bg-right.jpg` | 804 + 823 KB | Home tab CSS backgrounds, 1.63 MB the pair |
| `bg-opening-dark-left/right.webp` | 229 + 221 KB | Page background art pair, every view |
| Dice-tray textures (`felt-rose.png`, `die-marble.jpg`, `die-glitter.jpg`, `die-brushed.jpg`, …) | ~420 KB in the cold run (up to ~2.2 MB across runs) | Fetched at boot though the dice tray is a closed panel |
| `logo-mark-ink.png` | 87 KB | Header mark |

Code and data:

| Asset | Wire | Raw/decoded |
|---|---|---|
| `app.js?v=465` | 434 KB | 1,552 KB |
| `vendor/three.module.js` (3D dice) | 266 KB | 1,243 KB |
| `vendor/cannon-es.js` (3D dice physics) | 76 KB | 338 KB |
| `styles.css?v=274` | 58 KB | 221 KB |
| Supabase JS (jsDelivr CDN) | 48 KB | 218 KB |
| `index.html` | 41 KB | 176 KB |
| `class-data.js` | 26 KB | 173 KB |
| `dice3d.js` | 22 KB | 71 KB |
| Font `unifraktur-maguntia.woff2` | 22 KB | — |
| `levelup-logic.js` + `random-class-data.js` + `config.js` | ~14 KB | ~41 KB |

Boot also makes the store-window `campaigns` REST calls against production Supabase before sign-in (answered 401 as anon — small, but they are two round trips, the second being the code's fallback re-query).

---

## 2. Findings, ranked by user impact

### F1 — The store-window carousel downloads ~9 MB of cover art before anyone scrolls it (slow load) — fix size: SMALL code, MEDIUM asset job
`initCampaigns()` (`app.js:613`) renders one card per starter campaign with a plain eager `<img src="…">` — no `loading="lazy"`, no dimensions. All 12 covers (1920×1280, 545–971 KB each, ~8.9 MB total; 12 MB on disk including two stale `-OLD` copies) download on every cold boot, for every visitor, signed in or not. They are the bulk of the load event's ~67 s throttled tail and push LCP to ~9 s. The cards display at a few hundred CSS pixels wide, so the art is ~4–6× oversized per dimension.
**Proposal:** generate card-width renditions (~800 px wide, expect 80–150 KB each), add `loading="lazy"` + `decoding="async"` + explicit width/height (also kills any layout-shift risk), keep full-size art only for the campaign detail view. Expected effect: cold wire −~8 MB.

### F2 — Background art pairs are heavy and always on (slow load) — fix size: SMALL–MEDIUM
Home's two JPEG backgrounds total 1.63 MB; the opening art pair behind every page adds 450 KB. The home pair are JPEGs where the opening pair shows WebP was available. **Proposal:** re-encode the home pair as WebP at display-appropriate resolution (expect −60–75%), and consider a single joined image or lower-resolution variant for phone widths.

### F3 — Nothing is allowed to stay cached (slow warm loads) — fix size: SMALL
Verified response headers on the document, `app.js`, `styles.css`, every boot script, and the icon: `Cache-Control: public, max-age=0, must-revalidate`. The filenames already carry version query strings (`?v=465`), so they are safe to cache hard — the version bump *is* the invalidation. Instead, every repeat visit revalidates every file, and the measured warm reload still transferred 4.12 MB. **Proposal:** a Cloudflare Pages `_headers` rule giving `?v=`-versioned static assets a long `max-age` (e.g. 30 days), keeping the HTML itself revalidated as today. Expected effect: warm/repeat loads drop to little more than the HTML + API calls.

### F4 — The 3D dice engine (three.js + physics) loads for every visitor at boot (slow load, parse jank) — fix size: MEDIUM
`dice3d.js` is a deferred module script in `index.html` that imports `vendor/three.module.js` (1.24 MB decoded) and `vendor/cannon-es.js` (338 KB decoded) — 342 KB wire, ~1.6 MB of JS to parse on a phone CPU — whether or not the user ever rolls a 3D die. **Proposal:** dynamic `import()` on first 3D-dice use; the 2D roller covers the wait.

### F5 — Board, AI chat, and campaign log load their ENTIRE history and rebuild the whole list on every refresh (in-session jank, grows forever) — fix size: LARGE
Confirmed in v465, unchanged from the scale audit:
- `loadMessages()` (`app.js:13501`): `select("*")`, one campaign, **no limit** — then `renderMessages()` replaces `#messages-list` innerHTML with the whole board, and `renderDockLogs()` builds a second full copy for the dock. Runs at boot and **every 15 s**.
- `loadAiChat()` (`app.js:13688`): same shape, ascending, full innerHTML rebuild. It computes a change signature (`newSig`) — but only *after* re-rendering, so an unchanged chat still pays a full DOM rebuild every 15 s.
- `loadLogEntries()` (`app.js:14284`): two unbounded queries (`log_entries` + `log_effects`) and a full render, on every log view.
- (`refreshRollsList()` is the exception that proves the pattern: it caps at 50 rows — but still rebuilds innerHTML every 15 s.)

Clone-backend payload reality today: busiest campaign = 128 board messages × ~0.83 KB JSON ≈ **106 KB per `loadMessages()` fetch, repeated every 15 s per signed-in client (~425 KB/min)** — and the same again in DOM rebuild cost. At 1,000 messages (a busy table's first long campaign) that's ~0.83 MB per poll, ~3.3 MB/min, plus a ~1,000-node list rebuild four times a minute. This is the finding that most directly matches "a little janky": every 15 s the phone throws away and rebuilds its biggest lists whether anything changed or not.
**Proposal:** paginate all three (latest ~50, load-older on demand); gate re-renders on a cheap signature/row-count check done *before* rendering (AI chat already computes one — move it); render the dock logs from the same pass only when the dock is open.

### F6 — Poll cadence: four 3-second polls + a 15-second refresh group, re-fired in a burst on every refocus (jank spikes, battery, data) — fix size: MEDIUM
Confirmed in v465 (`app.js:29705–29722`): `pollDmEvents`, `pollCharacterChanges`, `pollMyAchievements`, `pollBattleState` every 3 s; the 15 s group (`loadMessages` + `loadAiChat` + `refreshRollsList` + `musicResyncTick`); `visibilitychange` and `focus` immediately re-fire all four 3 s polls. Individually the poll queries are well-shaped (indexed, watermark-bounded — verified in the scale audit and still true). The perf problem is coincidence: when a 3 s poll lands a change, handlers run full reloads (`loadCharacters()` + `loadHomeParty()` + `refreshDmScreen()`), and when several polls and the 15 s group land together — exactly what happens on refocus — their renders stack into one visible hitch. The music timers (`musicMaybeAdvance` every 250 ms, `musicResumeIfInterrupted` every 3 s) are guarded local-state checks with no network or DOM cost worth naming.
**Proposal:** Realtime-first (the filtered `hub-live` channel already exists and is sound): demote the 3 s polls to a 30–60 s fallback that only runs at full rate when Realtime reports trouble; stagger the refocus burst instead of firing all four in the same tick.

### F7 — One 1.59 MB `app.js` for every surface (slow cold load, parse cost) — fix size: LARGE
`app.js` has grown since the scale audit (1.43 MB → 1.59 MB raw; 434 KB wire). Every phone parses all of it — Story Creator, map tooling, level-up, admin-ish surfaces — before the app is interactive; throttled DOMContentLoaded measured ~12 s. **Proposal:** split rarely-entered surfaces into lazily loaded chunks (Story Creator and map tooling first), keeping the boot bundle to gate + home + core play. This is the structural fix; F1–F4 are the cheap 80%.

### F8 — The version checker re-downloads the whole page every 4 minutes (minor, constant) — fix size: SMALL
`checkForUpdate` (`app.js:~29905`): first run 20 s after boot, then every 4 min and on focus/visibility (60 s minimum gap), fetching `index.html?_vcheck=` with `cache:"no-store"` — the full 41 KB wire / 176 KB document, to read one version number. It fired during this audit's own measurement window. **Proposal:** check a tiny `version.json` (a few hundred bytes) instead.

### F9 — Dice-tray textures ride along at boot (slow load) — fix size: SMALL
`felt-rose.png` alone is 892 KB on disk; the die-face textures (`die-marble.jpg`, `die-glitter*.png`, `die-brushed.jpg`, `die-pearl.jpg`) add ~1 MB more. They were fetched during cold boot in this audit even though the dice tray starts closed. **Proposal:** lazy-load tray textures when the tray first opens; re-encode `felt-rose.png` as JPEG/WebP.

### Checked and cleared (suspects that did NOT pan out)
- **CSS effects:** `styles.css` has exactly 1 `backdrop-filter`, no `will-change`, and its infinite animations are confined to small elements (rolling die, map pin pulse, party ring). Not a jank source worth a batch.
- **Layout thrash:** 34 layout reads (`getBoundingClientRect` etc.) in 29,910 lines, nearly all one-off interaction handlers (map, crop, chat landing). No read-in-a-loop-after-write pattern found. Refuted as a systematic source.
- **Music library rendering:** renders one mood (~14–20 rows) at a time, not all 102 tracks. Fine.
- **Rolls list:** capped at 50 (see F5 for its remaining re-render cost).
- **DOM size:** 2,368 nodes at the gate (all 38 tab panels ship in the one HTML file) — real parse/layout weight, but it is the architecture F7 addresses; not a standalone fix.
- **Music streaming:** no music bytes in boot traffic; tracks stream from R2 on demand. The scale audit's music-on-Pages finding (B2/D5) is **fixed** and stays fixed.

---

## 3. Data weight at boot and in session (clone backend)

Measured on the clone (production-shaped rehearsal data; production itself was not queried):

| Table / call | Clone reality | Per-call payload |
|---|---|---|
| Board messages, busiest campaign | 128 rows × ~829 B JSON | ~106 KB per `loadMessages()` — every 15 s per client |
| AI chat messages, busiest campaign | 13 rows | ~11 KB per `loadAiChat()` — every 15 s |
| Campaign log, busiest campaign | 30 entries × ~879 B | ~26 KB + effects, per log view |
| Characters | 46 rows total, ~924 B each | Small today; `loadCharacters()` is a full-party reload per change event |
| Campaigns / parties / profiles | 108 / 55 / 13 rows | Board catalogue queries are whole-table (see §5, D1) |
| Music state | 14 rows | Single-row reads in practice; negligible |

Signed-in boot sequence (from code): session restore → profile → parties/memberships → campaigns → characters → home party → combatants → music state → board + AI chat + rolls — roughly a dozen REST round trips before the first tab is fully painted, each individually small today. The risk is not today's bytes; it is F5's unbounded growth per campaign.

---

## 4. Proposed polish-pass build order

Each batch goes through the standing assembly line (builder → independent checker → clone rehearsal → report → Nathan's Go → launch), and each ends with Nathan's phone verdict, since his phone is where the jank lives.

**Batch A — Asset diet + caching (no app-logic changes; biggest win per effort)**
F1 (right-sized, lazy campaign covers), F2 (WebP home backgrounds), F3 (`_headers` caching for versioned assets), F9 (lazy dice textures), F8 (version.json).
*Expected: cold wire 13.4 MB → ~2.5–3 MB; warm wire 4.1 MB → under ~0.5 MB; LCP ~9 s → ~3 s class on Slow 4G.*

**Batch B — Boot diet**
F4 (lazy-load three.js/cannon-es on first 3D-dice use), defer `class-data.js`/`levelup-logic.js` to first character flow.
*Expected: −~370 KB wire and ~1.7 MB of parse off every cold boot; DOMContentLoaded seconds faster on slow phones.*

**Batch C — Session smoothness (the jank batch)**
F5 (paginate board/AI chat/log; signature-gate re-renders before touching the DOM; dock renders only when open), F6 (Realtime-first polling, 30–60 s fallback, de-burst refocus).
*Expected: steady-state per-client data during play drops by an order of magnitude on a mature campaign; the periodic full-list rebuild hitch goes away.*

**Batch D — Structural (only if A–C leave load still feeling heavy on Nathan's phone)**
F7 (split app.js by surface).

Suggested gate for "polish pass done" before subscriptions: Batch A + B + C launched and phone-verified, with a re-run of this audit's measurement showing cold wire ≤ ~3 MB and warm wire ≤ ~0.5 MB under the same profile.

---

## 5. Scale-audit (2026-12-11) suspects: verified or refuted against v465

| Scale-audit item | Verdict today |
|---|---|
| B2/D5 Music hosted on Pages (site >1 GB, bandwidth) | **FIXED** — music streams from R2; zero music bytes in boot traffic |
| B3 Client polling ~1.5 req/s per client | **CONFIRMED unchanged** — same intervals, same focus burst (F6) |
| B4 Board/AI chat unpaginated, full history every 15 s | **CONFIRMED unchanged** — no limits in either query; rolls list has since been capped at 50 (F5) |
| B7 Host-key not implemented in Edge Function | **FIXED** — shipped as v458/function v6 (2026-12-12); out of this audit's scope, noted for completeness |
| D1 Mission Board resolves whole catalogue in browser | **PARTIALLY improved** — shared stories now come from a server-side projection RPC; a signed-in visit still pulls all `campaign_ratings`, `starter_ratings`, `campaign_players`, and `profiles` and aggregates client-side |
| D4 Version checker fetches whole page every 4 min | **CONFIRMED unchanged** (F8) |
| D9 One 1.4 MB app.js, no splitting | **CONFIRMED, grown** — 1.59 MB raw (F7); this audit adds the three.js stack (F4) to the same ledger |
| D3 Realtime handlers reload whole datasets per event | **CONFIRMED** — the reload-on-change pattern is what makes F6's coincident polls expensive |

---

## 6. Honest limits

- **Absolute times are pessimistic.** Every request in the throttled runs also crossed this sandbox's egress proxy, stacking its latency on top of the emulated 150 ms RTT. A real phone talks to a nearby Cloudflare edge. Treat the throttled seconds as an upper bound and a comparison baseline; the **byte counts are exact** and are the solid ground.
- **Headless shell ≠ Nathan's iPhone.** The home-screen app is a WKWebView with iOS's own audio/session and compositing behaviour — where yesterday's ghost lived. Nothing here proves or disproves how the app *feels* scrolling during a live session; F5/F6 are code-proven costs, but the final word on "janky" is Nathan's phone, ideally mid-session with polls firing.
- **Signed-in behaviour was inventoried, not live-measured.** No account was signed in for this audit (production untouched beyond public reads), so in-session render costs are established from code + clone payload sizes, not from a timed signed-in trace. A follow-up measurement with a test account on the clone would firm up Batch C's targets.
- **Long-task readings varied between runs** (939 ms total vs 148 ms) — parse/GC timing on a shared-CPU sandbox is noisy. The direction (a 1.6 MB monolith + 1.6 MB dice engine parse on boot) is not in doubt; the exact split is.
- **One warm-run anomaly:** a few image requests reported different encoded sizes between runs (e.g. `felt-rose.png` 191 KB cold vs 892 KB warm) — consistent with revalidation responses being recorded differently, not investigated further; it does not change any ranking.

## 7. Errors encountered while measuring

- First browser run failed outright (`net::ERR_NO_SUPPORTED_PROXIES`): Chrome drops credentials embedded in proxy URLs. Fixed by reusing the rehearsal suite's local no-auth proxy relay on 127.0.0.1:3129 — the same workaround prior clone rehearsals used.
- The first timed run hit the shell's 280 s timeout before writing results (the throttled loads genuinely take ~67 s each). Fixed by writing results incrementally after each run; the reported numbers are from the completed second run.
- The clone's `campaign_ratings` table is empty (rehearsal data), so D1's ratings payload could not be sized from the clone; it is reported from code only.

---

*Prepared 2026-12-14. No production changes were made. Next step is Nathan's: pick the build order (recommended: A → B → C, D only if needed) and each batch still launches only on his Go.*
