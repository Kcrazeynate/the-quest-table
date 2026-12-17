# Move the Music off GitHub Pages — Plan (Assembly Line Run #1, Stages 1–2)

**Date:** 2026-12-11. **Status:** PLAN ONLY. Nothing built, moved, or uploaded in this run.
**Why:** Scale audit B2/D5 (`scale-audit-2026-12-11.md`): the published site is 1,084,286,244 bytes
against GitHub Pages' 1 GB published-site limit, and the music library is the bulk of it.
**Gate:** production happens only on Nathan's Go, after the clone-test stage of the assembly line.

---

## 1. Inventory (verified 2026-12-11, not taken from the audit on trust)

### The files

| Measure | Local tree (`~/workspace/dnd-hub`) | Published tree (audit, GitHub API) |
|---|---|---|
| `assets/music/*.mp3` | **127 files, 819,442,102 bytes** | **128 files, 822,118,554 bytes** |
| All of `assets/` | 515 files, 1,036,989,700 bytes | 396 files, 1,015,002,913 bytes |
| Whole published site | — | 1,354 files, 1,084,286,244 bytes |

- **The 1-file / 2,676,452-byte delta between local and published is unresolved.** The delta is
  exactly the byte size of `opening-voyages-of-the-valiant.mp3` (which *is* present locally), so
  it is probably a published file that no longer exists locally, or an API counting artefact —
  not proven either way from here. **Consequence baked into §3: the migration inventory and the
  deletion list must be generated from the published tree at move time, never from local disk.**
- Mood split on disk (filename prefix = mood): combat 21, dungeon 20, opening 21, rest 24,
  town 22, travel 19 = **127**. Average track ≈ 6.45 MB; largest 11,400,279 bytes
  (`dungeon-the-hearth-of-riverton.mp3`); smallest 934,063 bytes.
- **Out of scope, deliberately:** `assets/sfx/` (20 tiny MP3s, ~0.5 MB total — DM preset sounds,
  stay on Pages) and `sound-candidates/` (~2.5 MB of working files, not app-referenced).

### How the app references the music (all verified in code)

- **The live player is inside `app.js`** (the copy at ~line 20838 ff.). `index.html` loads only
  `app.js?v=435`. **`music-player.js` is a stale v258 reference extract and is NOT loaded by the
  site** (version-log v304 says so explicitly). It must not be edited in this move, and the
  audit's initial-payload line that counts it as shipped JS is wrong — a correction worth making
  in the audit file when convenient. The URL swap happens in `app.js` only.
- `MUSIC_TRACKS` in `app.js` holds exactly **127 entries, matching disk 1:1** (verified by diff —
  no orphan files, no missing files). Each entry is `{ file, title, gain }` where `file` is the
  full relative path string `"assets/music/<name>.mp3"`, `title` is display metadata, and `gain`
  is the per-track loudness correction (measured LUFS values are documented in comments above the
  table). **All three fields must survive the move; only the meaning of `file` changes.**
- There is **no base-URL constant today** — the path prefix is repeated in all 127 strings.
- **Shared state carries the path string:** `music_state.track` stores `track.file` verbatim
  (app.js ~21512), and follower phones match it against `MUSIC_TRACKS` by **exact string
  equality** (~21548, ~21568, ~22147) and assign it directly as an element `src` (~21844, ~22041).
  The skip-vote row also stores a track file string. So whatever string `file` holds is the
  system's canonical track ID across devices and in the database.
- **The player routes audio through Web Audio:** two `Audio` elements (`musicAudioA/B`) are each
  fed through `createMediaElementSource` → per-element `GainNode` (this is how volume works on
  iPhone, which ignores element volume). **Neither element sets `crossOrigin` today** — safe
  only because the files are same-origin. This is the single most important technical fact in
  this plan (see §4, Risk 1).
- The service worker (`sw.js`) is push-only; it does not cache music. No cache layer to unwind.
- **Credits/attribution:** generated in `app.js` from `MUSIC_INCOMPETECH`, a map keyed by track
  basename: **60 tracks are Kevin MacLeod (incompetech.com), CC-BY 4.0**; the rest are
  Treblo-generated for the site. The credits UI groups them under a header stating the licence
  once, and `index.html` (~line 927) carries a static attribution line linking the CC-BY 4.0
  licence and incompetech.com. **Attribution is keyed to filenames, not URLs** — it survives any
  host move that preserves basenames.

---

## 2. Target evaluation

**Workload the host must serve:** 822 MB stored today; streaming playback from a two-element
crossfade player routed through Web Audio; ~15,000 plays/month now-ish per the audit's math
(≈ 97 GB/month of egress at 6.45 MB average), with the audit's growth scenario at ~50,000
plays/month (≈ 320 GB/month). Requirements that are not negotiable:

1. **HTTP range requests** (seeking, the shared-track offset join, iOS playback all depend on it)
   and correct `audio/mpeg` content type.
2. **CORS with `Access-Control-Allow-Origin` on the media responses** — without it, Web Audio
   zeroes the output of a cross-origin track (see Risk 1). The app origin is
   `https://kcrazeynate.github.io`.
3. Egress pricing that does not punish success.
4. Public, stable URLs that can be treated as permanent (they become database-resident IDs).

*Prices/limits below are as published at plan time and are flagged for the Stage-2 checker to
re-verify against the providers' current pages.*

### (a) Supabase Storage — public bucket on the existing project (`lstaouwvgalwceswnwvi`)

- **Fit:** Storage is already in use on this project (`story-images` public + a private bucket),
  so a `music` bucket is a familiar pattern and uploads could ride existing tooling.
- **The plan question is decisive and UNVERIFIED.** The audit could not see the project's plan.
  - **If Free:** total file storage quota is **1 GB for the whole project**. The music alone is
    822 MB, on top of the existing image buckets — it does not fit with any headroom, and Free
    egress (5 GB/month, plus 5 GB cached — checker-verified) is far under the ~97 GB/month
    workload. **Free = does not fit, full stop.**
  - **If Pro:** 100 GB storage included — fits trivially. Egress: 250 GB/month included (plus
    a further 250 GB cached-egress pool), then ~$0.09/GB. At today's ~97 GB/month it fits
    inside the included amount; at the audit's 50k-play scenario (~320 GB) the overage is
    ~70 GB ≈ **$6–7/month** (less if traffic lands in the cached pool) and grows linearly
    forever. Workable, not free, and the meter runs on exactly the thing we want to grow.
- **Streaming/CORS:** public buckets serve range requests and `audio/mpeg`; bucket CORS is
  configurable. Technically sufficient.
- **What Nathan must verify in the dashboard (2 minutes, read-only):** Project Settings → the
  plan name (Free vs Pro); Storage usage so far; this month's egress. **Fallback if the quota
  doesn't fit:** the recommendation in (b) — do not start a Supabase upload until this is known.

### (b) Cloudflare R2 — **RECOMMENDED**

- **Fit:** Free tier includes **10 GB storage** (the library uses 0.82 GB — 12× headroom),
  **egress is $0 at every tier**, and free-tier operation allowances (1M Class A / 10M Class B
  requests per month) are far above anything a music player generates. Beyond free storage,
  $0.015/GB-month — even 5 GB of future library costs ~$0.05/month. **There is no egress bill
  at 15k plays, 50k plays, or 500k plays. This is the only candidate for which the audit's D5
  bandwidth cliff simply ceases to exist.**
- **Streaming/CORS:** R2 serves range requests, per-object content type (set `audio/mpeg` at
  upload), and bucket-level CORS rules that can allow the Pages origin. Public access via an
  `r2.dev` subdomain immediately, or a custom domain later (only the base-URL constant in §3
  changes if we ever swap).
- **Known weakness, stated plainly:** Cloudflare documents `r2.dev` as "not intended for
  production usage": throttling (429s) kicks in at **hundreds of requests/second**, and
  bandwidth may also be throttled (R2 Limits docs, checker-verified 2026-12-11). One table is
  nowhere near that — but the limit is **per bucket**, so every table's streams share the one
  `quest-table-music` endpoint and the aggregate is what counts as the site grows. Named
  trigger for moving to a custom domain: the first observed 429s, or before any public growth
  push, whichever comes first. The escape is structural: the base-URL constant makes a custom
  domain (or any other host) a one-line code change plus zero file moves, because R2 object
  keys don't change.
- **Nathan's account burden:** one free Cloudflare account; no domain purchase required to
  start. **A payment method on file IS required to enable R2, even at $0** (checker-verified
  against Cloudflare's Get Started docs and current setup guides) — that is a definite
  Nathan step in the action list below, not a possibility.

### (c) Backblaze B2 (credible third option, evaluated seriously)

- **Fit:** First 10 GB storage free (the whole library is free to store); storage beyond that
  $0.00695/GB-month ($6.95/TB — rate corrected by the checker). Egress $0.01/GB, with a free
  monthly allowance of 3× average stored volume (for this library only ~2.5 GB/month, so it
  barely dents the bill); at 97 GB/month the bill is on the order of **$1/month**, at
  320 GB/month ~**$3/month**. Public
  buckets serve friendly URLs with **no custom domain and no second provider required**;
  S3-compatible API makes the scripted upload/checksum flow easy; range requests and CORS
  (via the S3 API / bucket settings) are supported.
- **Why not first:** egress is cheap but not zero — the meter exists and grows with success —
  and it's one more single-purpose account. It is the **named fallback** if Nathan does not
  want a Cloudflare account.
- **Also considered and rejected: GitHub Releases.** Assets don't count against the repo, but
  release-download redirects give inconsistent CORS/range behaviour for Web Audio, and using
  Releases as an app asset CDN is off-label for the platform. Interim use only in an emergency;
  not recommended as the destination.

### Recommendation

**Cloudflare R2, public bucket `quest-table-music`, objects keyed by their current basenames,
served via the bucket's `r2.dev` public URL to start** — with one explicit branch at the Go
gate (checker S-3, accepted): **if the §2a dashboard check shows the Supabase project is
already on Pro**, Supabase Storage becomes a legitimate co-finalist — $0 incremental cost
today, no new account, no card — and the choice is Nathan's, made with both prices in front
of him: R2's $0-egress-forever and development-grade starting endpoint, versus Supabase's
familiar dashboard and an egress meter that starts charging (~$6–7/month) at the audit's
growth scenario. R2 remains the recommendation on the long-run math; what the checker
correctly blocked is presenting it as unconditional before the one check the plan itself
calls decisive. If the project is on Free, there is no branch: Supabase cannot hold the
library, and R2 (or B2) it is.

**Exact Nathan actions for the R2 path (and only these):**
1. Create a free Cloudflare account (his email, his password — via the secure capture flow,
   never through chat).
2. In the Cloudflare dashboard: enable R2 — **this requires a payment method on file even
   though the tier is $0** — and create the bucket named exactly `quest-table-music`.
3. Turn on the bucket's public `r2.dev` URL and copy that base URL to Rick.
4. Create an R2 API token (Object Read & Write, this bucket only) and hand it over via the
   Secure Vault, not chat — Rick uses it once for the scripted upload and verification.
*(If the card requirement is itself a deal-breaker at the Go gate, the fallback is Backblaze
B2 — its own account, the same one-time setup shape, ~$1–3/month at the volumes in §2c.)*

Everything else — upload, CORS configuration, code swap, verification, repo deletion — is
Rick-side work in the later assembly-line stages.

---

## 3. Migration sequence

**Principle: the new host proves itself from the live app before Pages gives anything up.**

1. **Freeze the inventory from the published tree** (GitHub API listing of `assets/music/`),
   resolving the 127-vs-128 delta from §1. That listing — names + byte sizes — is the manifest
   for every later step. Local disk is the upload source; any published file missing locally is
   downloaded from Pages first so the manifest is complete.
2. **Create the bucket and configure it before any upload:** public access on; CORS rule
   allowing origin `https://kcrazeynate.github.io` (GET/HEAD, including `Range`); this is set
   first so per-batch verification tests the real, final configuration. **Clone-stage note
   (checker S-5, accepted):** the assembly line's clone rehearsal serves the patched app from
   a different origin, which this CORS rule would silently reject — so the rehearsal stage
   temporarily adds the clone origin to the bucket rule and removes it before the production
   deploy. A clone test that can't hear music proves nothing; a waived one proves less.
3. **Upload in mood batches** (opening, travel, combat, dungeon, town, rest), objects keyed by
   basename, `Content-Type: audio/mpeg` set explicitly on every object. Per batch, verify:
   HEAD each object → 200, content-length equals the manifest byte count, `Accept-Ranges`
   present; one range request per batch → **206** with the right byte count; one request with
   an `Origin: https://kcrazeynate.github.io` header → `Access-Control-Allow-Origin` present.
   Keep a checksum/size manifest of what landed.
4. **Code swap (app.js only), two changes, one version:**
   a. Add one constant, `MUSIC_BASE_URL`, and a small transform immediately after the
      `MUSIC_TRACKS` definition that rewrites each entry's `file` from
      `"assets/music/<name>.mp3"` to `MUSIC_BASE_URL + "<name>.mp3"`. One constant is the only
      place the host lives, forever — every downstream consumer (src assignment, state writes,
      string-equality matching) already treats `file` as opaque, so no other logic changes.
      (`music-player.js` is dead code and stays untouched.)
   b. In `musicEnsureAudio`, set `crossOrigin = "anonymous"` on **both** elements at creation,
      before any `src` is ever assigned. Without this, the move produces a silent player
      (Risk 1). SFX elements are a different code path and stay same-origin — untouched.
   - One-time side effects, decided explicitly (checker S-4, accepted): in-flight
     `music_state.track` values hold old relative-path strings that won't string-match the new
     URLs — that part genuinely self-heals (a follower phone simply won't join the one track
     playing across the swap; the next track start writes a URL-form value). **Per-device
     disabled-track lists do NOT self-heal:** `hub-music-disabled` in localStorage is keyed by
     the old strings, so without handling, every track a user ever disabled would silently
     come back on. The same version therefore carries a one-time rewrite at player init: any
     stored entry beginning `assets/music/` is remapped to `MUSIC_BASE_URL + basename` before
     first use. Cheap, and it keeps a preference the user actually set.
5. **Deploy and prove it live, in this order:** the version ships; Rick verifies from the live
   site (track URL fetch with Origin header → CORS header present; range → 206; the app's own
   player code contains the new constant); **Nathan's phone check is the real gate** — play
   music, hear it (not silence), crossfade to a second track, and a second device joins the
   shared track mid-song. iOS is the canary for every failure mode in §4.
6. **Only after step 5 passes: delete `assets/music/` from the repo** — with the mechanism
   stated honestly (checker B-1, a genuine BLOCKER in the original draft): the existing deploy
   tool **cannot do this**. `upload_hub.py` walks the local tree and re-uploads anything the
   repo lacks; it has no delete path and no `assets/music` exclusion, and §3.7 keeps the local
   masters — so the first ordinary deploy after a naive deletion would **re-upload all
   819 MB and silently undo the move**. Two build steps are therefore part of this stage, not
   afterthoughts:
   a. **`upload_hub.py` gains an `assets/music/` skip**, landed no later than this step (and
      verified by a dry walk before the deletion), so the deploy tool can never resurrect the
      library.
   b. **The deletion itself is done by a small tree-based script** (build one tree without
      `assets/music/`, commit it once via the Git Trees API), rehearsed against the clone
      repo in the clone-test stage — not ~128 per-file Contents-API deletes through the
      pipeline the audit already flagged as fragile (D6).
   Published site then drops by 822,118,554 bytes to **≈ 262 MB — back under the 1 GB limit
   with ~740 MB of headroom.** Confirm via the GitHub API that the published tree reflects it.
7. **Rollback:** before step 6, rollback is reverting the one app.js version (files still on
   Pages, old strings work immediately). After step 6, rollback is re-uploading the MP3s plus
   the same revert — real, but slow (checker N-3): it rides the per-file pipeline (127+
   commits, Pages build limits), so post-deletion rollback is an hour-scale operation, not a
   keystroke; that asymmetry is one more reason step 5's phone check gates step 6. (Deleting
   files also does not shrink the repo's ~1.18 GB git history — harmless: the 1 GB limit that
   matters is on the published tree, not the repo.) **Local copies in `~/workspace/dnd-hub`
   are never deleted as part of this move**; the repo deletion is a publishing decision, not a
   destruction of the only masters. (Whether the local tree keeps its copies long-term is a
   separate tidy-up decision for Nathan, not part of this run.)

### The music-start push and the mood system are untouched — proof

- **Moods** are `MUSIC_MOODS` ids in code + the `mood` column of `music_state`. Neither changes.
- **Music-start push** (`send-music-push.js` + the music-start hook) keys off `music_state`
  row changes (play start) and sends a generic "Music is starting" body — verified by reading
  the sender: it never reads a track title or URL. The only value whose *format* changes is
  `music_state.track` (relative path → absolute URL), which the push path never inspects.
- The vote-to-skip flow stores a track string the same way `track` does and self-heals the
  same way (§3.4). No hook, sender, or SQL is modified by this move.

---

## 4. Risks

1. **iOS silence via Web Audio CORS — the move-killer if missed.** The player routes both
   elements through `createMediaElementSource`. A cross-origin track fetched without CORS mode
   makes the Web Audio graph output **silence** while the element appears to play — the exact
   "button says Pause, phone is quiet" shape of the v421 wedge. Defences, all in §3: bucket CORS
   allowing the Pages origin, `crossOrigin = "anonymous"` set at element creation, and Nathan's
   phone check as the ship gate. Desktop browsers fail the same way, so Rick's live verification
   catches a total miss before the phone ever sees it; the phone check still matters because
   iOS has historically had its own media-stack quirks on top of the standard rules.
2. **Range/seek behaviour differs by host.** The shared-track join seeks to an offset and the
   wedge-recovery reloads mid-track; a host that ignores `Range` (200 instead of 206) would
   break joining mid-song and inflate egress (full re-downloads). Mitigated by the per-batch
   206 verification in §3.3 — a host that fails it fails before any code ships.
3. **Hotlink exposure.** A public bucket means anyone with a track URL can stream it. For
   CC-BY music and generated tracks this is an acceptable, licence-compatible exposure (it is
   the same exposure Pages gives today). If it ever matters, a custom domain on R2 unlocks
   Cloudflare referer/WAF rules without moving a single file. No mitigation is built now, by
   design.
4. **Link rot / host lock-in.** `music_state` rows and every client will hold absolute URLs, so
   renaming or abandoning the bucket would break playback and strand stored strings. Defences:
   the bucket name is chosen once, here (`quest-table-music`); the base URL exists in exactly
   one code constant; object keys are plain basenames, so a future host change is an upload +
   one-line change, and stored state self-heals within one track change (§3.4). R2 buckets
   cannot be renamed in place, which cuts both ways — the name can't be fat-fingered either.
5. **Kevin MacLeod licence terms on re-hosting.** CC-BY 4.0 permits redistribution, including
   hosting the files on another service, provided attribution is given. Attribution here is
   filename-keyed and host-independent (§1): the in-app credits page keeps naming Kevin
   MacLeod / incompetech.com and linking the licence for the same 60 tracks, and the static
   attribution line in `index.html` is untouched. The Treblo-generated tracks carry no
   third-party licence (flagged as an assumption: they were generated for the site; no terms
   were found in the repo restricting their hosting).
6. **The unresolved 128th file.** If the published tree holds a track the local tree lost, a
   local-only inventory would silently drop it from the new host (it would 404 after repo
   deletion if any stale reference survived). §3.1 exists because of this risk: manifest from
   the published tree, gaps fetched from Pages before upload.
7. **r2.dev rate limiting** (see §2b). The threshold is published — throttling at hundreds of
   requests/second, per bucket, aggregate across all tables — and the trigger for leaving is
   named in §2b (first observed 429s, or before any public growth push). If it is ever hit,
   the symptom is failed track loads, and the fix is a custom domain — hours, not a
   re-migration, because the base URL lives in one constant.

---

## 5. Mood rearrangement — assignments become editable data (Nathan's addition, 2026-12-11 ~00:21 PT)

Nathan's words: some tracks filed under the battle mood are not battle songs, and he needs to
be able to rearrange them himself. This section covers that. It is a **fast follow to the move,
not part of the move's version** (see §5.4 for why, and for the one interim exception).

**Decision locked (Nathan, 2026-12-11 ~00:23 PT): rearranging tracks between moods is
DM-GATED — only a DM can do it.** The design below treats that gate as settled, not as a
recommendation: the DM who can rearrange is **the table's DM, acting on their own table**, so
arrangements are **per-table property**, and the site-wide library in code is the default
every table starts from. §5.3 prices this as the leading (and now only) option and records
what it costs; a global-only design survives in this plan only as a priced alternative the
checker would have to explicitly defeat the DM-gate implication to revive.

### 5.1 How mood assignment works today (verified in code)

- A track's mood is **which array it sits in** inside the `MUSIC_TRACKS` object literal in
  `app.js` (~line 20885): six keys — `opening` 21, `travel` 19, `combat` 21, `dungeon` 20,
  `town` 22, `rest` 24. That is the entire mechanism. There is no database table, no data file,
  and no UI for it.
- **Who can change a mood today: nobody, short of a code edit and a full site deploy by Rick.**
  Nathan cannot fix a miscategorised track himself at any price — that is the actual defect
  behind his request, and it would survive the host move untouched if this section didn't exist.
- (Separate mechanism, not mood assignment: each device keeps a localStorage list of disabled
  tracks, keyed by file string. Already covered in §3.4.)

### 5.2 Design: sparse overrides in the database, shipped defaults as the floor

**Store: a small Supabase table of overrides — not a data file on the new host.**

```sql
music_track_moods (
  track_key  text not null,          -- the track's basename, e.g. 'combat-chase.mp3'
  party_id   uuid not null,          -- the table this arrangement belongs to
  mood       text not null,          -- one of the six mood ids
  updated_by uuid not null,
  updated_at timestamptz not null default now(),
  primary key (track_key, party_id)
)
```

- **Sparse by design:** a row exists only where a table's DM has moved a track away from its
  shipped default. Effective mood for a table resolves in two layers: **that table's row → the
  shipped default in code**. Moving a track back to its default deletes the row. The table
  stays tiny, and the code's arrays remain the always-available floor (see fallback below).
  The DM-gate decision also simplifies the schema: because every row belongs to a table,
  `party_id` is `NOT NULL` and the primary key needs no null-handling trick.
- **The gate, concretely:** writes are allowed only when the caller is that table's DM — the
  same `party_members.role = 'dm'` condition the table-rename RPC enforces (RLS policy or a
  small SECURITY DEFINER RPC in the `rename_party` shape; the migration stage picks one and
  rehearses it on the clone). Reads: a table's members can read their own table's rows —
  they hear the result anyway. Nobody else can read or write another table's arrangements.
  (Checker S-8, adapted to the DM-gate design and accepted: the read policy is specified here
  deliberately — member-read-own-table via the existing `is_party_member` helper, DM-write
  via `is_party_dm` — and the client fetch is scoped to the current table only, so no client
  ever downloads another table's arrangements. The checker also verified both helpers and the
  `rename_party` gate exist in the live schema exactly as this plan assumes.)
- **Validity is enforced in the schema:** `mood` carries
  `CHECK (mood in ('opening','travel','combat','dungeon','town','rest'))` (checker S-8) — a
  bad row must error loudly at write time, never silently drop a track from every pool.
- **Why not a JSON file on R2:** the app cannot write to R2 without putting credentials in the
  client or standing up an Edge Function to sign writes — at which point the database, which
  already gives us RLS, per-user identity, an audit column, and Realtime propagation for free,
  is strictly less machinery. A file also makes concurrent edits a whole-file race. Rejected
  as the store; the file idea survives only as the player's read cache (below).
- **Keys are basenames, never URLs.** This is why this design and the host move don't fight:
  §3.4 already keeps basenames stable across hosts, so mood data written before, during, or
  after the move means the same thing.

### 5.3 Per-table arrangements, DM-owned — the locked design, priced honestly

The DM gate decides the global-vs-per-table question: a gate that says "only a DM" names a
role that exists **per table** (there is no site-wide DM role in the app), so arrangements
belong to tables and each table's DM owns theirs. The site-wide library in code is the
default every table starts from; a DM's overrides are that table's private arrangement of it.

What this costs, stated plainly (the scale rule cuts both ways):

- **Nathan's misplaced battle tracks get fixed at his tables, by him, as their DM** — which
  is where he hears them. A brand-new table still starts from the shipped defaults, wrong
  battle tracks included, until its DM rearranges. There is no "fix it once for everyone"
  button in this design. Fixing the *defaults themselves* stays what it is today: a code
  change in a deploy (see the interim exception in §5.4, which is exactly that).
- **At hundreds of tables this scales cleanly:** rows are sparse (≤127 per table, in practice
  a handful), reads are one small per-table query at player init, and no table's arrangement
  can leak into another's — the `party_id` filter is the same shape as every other table
  boundary in the app. The support question "whose list is this?" has a one-word answer:
  the table's DM's.
- **It matches how music already works at a table:** the DM runs the table's music today
  (only DM/owner/host writes the shared mood), so the person who picks the mood owning the
  lists the mood draws from is one coherent rule, not two.

**The priced alternative — global-only — and why it is not the design:** one site-wide
arrangement, editable by an admin, fixes a miscategorised track once for every table
(smallest build, tiniest support surface). It fails Nathan's decision on its face: the only
editor it can name is a site admin, not a DM — and the moment it instead lets "any DM edit
the global list," one table's DM is silently rearranging every other table's music, which is
worse than either option. It is recorded here so the checker can attack the choice with the
price in front of it: **to revive global-only, the checker must explicitly defeat the
DM-gate implication above, not just prefer the smaller build.** A future *additional*
admin-curated layer (site admin adjusts defaults for new tables) is not ruled out forever —
it is simply not this feature, and it is out of scope unless Nathan asks for it.

- **UI shape:** an "Organise" mode inside the Music panel, visible only to the current
  table's DM. Tracks listed grouped by their effective mood *at this table*; each track gets
  a simple mood picker (a select, not drag-and-drop — phone-friendly and button-rule
  compliant). Saving writes or deletes the one override row for this table. **A track that is
  playing is never yanked mid-play:** changes apply to queues built afterwards, and other
  phones at the table pick the change up through the same refresh path that already syncs
  mood/track state.
- **Propagation, specified (checker S-6, accepted):** an earlier draft of this section implied
  the database would push changes for free; it would not — the existing Realtime channel
  subscribes to specific tables and a new table joins it only if added. The mechanism chosen
  here needs no publication change: **the player refetches the current table's override rows
  on the existing 15-second music resync tick and whenever the Music panel opens.** Worst-case
  lag for another phone already in session is ~15 seconds; a track already playing is never
  affected. (Adding `music_track_moods` to the Realtime publication remains possible later;
  it is not needed to ship this.)

### 5.4 Fallback, and the relationship to the URL move

- **Fallback is structural, not a feature:** overrides are fetched at player init (and
  refreshed per §5.3). Any failure — offline, RLS denial, table not yet migrated — leaves the
  player on the **shipped defaults in code, i.e. exactly today's behaviour**. Music never
  blocks waiting for overrides. Last-good overrides are cached in localStorage (same pattern
  as the disabled-track list) and used when a fetch fails; no cache → defaults. **One honest
  bound on that claim (checker S-7, accepted):** a *stale* cache is a third state — neither
  defaults nor current truth — and in the worst case a follower phone with stale assignments
  fails to join one shared track (its mood lookup misses) until its next successful fetch.
  Bounded and self-healing, but not "exactly today's behaviour," and the plan no longer says
  so. The cache is also **keyed to the app build version and discarded when the version
  changes**, so a deploy that moves shipped defaults (including the §5.4 interim exception)
  can never fight a cache written against the old ones. If the interim exception lands, the
  §1/§5.1 mood counts are re-stated in the same commit (checker N-5).
- **Why a fast follow and not the same version as the move:** the move's risk is playback
  (CORS/iOS silence, §4 Risk 1) and its rollback is "revert one app.js version." Folding a
  data-model change into that version would muddy both the phone check and the rollback.
  Sequenced instead: move ships → Nathan's phone check passes → the mood feature ships as its
  own version with its own (small) migration, clone-rehearsed under the usual gate.
- **One interim exception, Nathan's call at the Go gate:** if he names the misplaced battle
  tracks, moving them between arrays is a data-only edit inside the same `MUSIC_TRACKS` block
  the move already touches — it can ride the move's version at near-zero added risk. In the
  locked design this reads as improving the *shipped default library* every table starts
  from; the DM-gated in-app rearrangement then lets each table's DM take it from there.
  Offered, not assumed.

---

## 6. What this plan does NOT do

- The move itself changes no SFX hosting, no push behaviour, no mood *playback* logic, and no
  database schema. Mood *assignment* becoming editable data is §5 — a separate fast-follow
  version with its own migration, not part of the move's deploy.
- No change to track files themselves (no re-encoding — the LUFS/gain work in the code assumes
  these exact files; re-encoding to save space is a different project with its own listening
  check, and 822 MB is not a problem worth solving twice once egress is free).
- No production step in this run. Next assembly-line stages after Nathan's Go: clone test
  (bucket + patched app against the clone site), then production, then his phone check.

---

## 7. Stage-2 checker verdict (independent check, completed 2026-12-11)

**Verdict: SOUND WITH FIXES.** The core move — R2, basename keys, one base-URL constant, the
`crossOrigin` fix, deletion only after Nathan's phone check — is technically sound, and most
of the plan's code claims were independently re-verified from scratch (see "Confirmed"
below). Two BLOCKERs and eight lesser issues were raised; every one is answered in the plan
text above, as itemised here. Nothing found kills the plan or changes its destination.

**Timing note that matters for reading the issues:** the checker was briefed against §5's
original layered/global draft. Nathan's DM-gate decision (~00:23 PT) landed while the check
ran, and §5 was revised to per-table, DM-owned arrangements (`party_id NOT NULL`) in
response. Where a checker issue targets the superseded draft, that is stated — the revision
mooted one BLOCKER outright and simplified two other issues.

### Issues and what changed in response

- **B-1 (BLOCKER, accepted — the plan was wrong):** `upload_hub.py` has no delete path and no
  `assets/music` exclusion, and §3 keeps local masters — so the first ordinary deploy after
  the planned repo deletion would have re-uploaded all 819 MB and silently undone the move;
  and "delete in a single commit" was not executable with existing tooling. **Fix in §3.6:**
  the deploy tool gains an `assets/music/` skip as part of the deletion stage (verified by a
  dry walk first), and the deletion is specified as a tree-based single-commit script,
  rehearsed against the clone repo.
- **B-2 (BLOCKER on §5's original draft — MOOTED by the DM-gate revision):** the original
  sketch put a nullable `party_id` inside a primary key, which Postgres forbids, so global
  rows could never have been inserted. The revised §5 has no global rows at all: every
  override belongs to a table, `party_id` is `NOT NULL`, and the key is sound as written.
  (Had the layered design survived, the checker's sentinel-UUID fix was the right one.)
- **S-1 (accepted, §2b + action list corrected):** enabling R2 **does** require a payment
  method on file, even at $0. It is now stated as a definite Nathan step, not a possibility.
- **S-2 (accepted, §2b + §4 Risk 7 corrected):** the r2.dev throttle threshold is published
  (hundreds of requests/second, per bucket, bandwidth may also be throttled). The plan now
  quotes it, notes the aggregate-across-tables effect, and names the custom-domain trigger.
- **S-3 (accepted, Recommendation rewritten):** if the Supabase project is already on Pro,
  the R2 recommendation is not automatic — the plan now presents the branch explicitly at the
  Go gate with both prices, instead of an unconditional R2 action list.
- **S-4 (accepted, §3.4 decided explicitly):** disabled-track lists do **not** self-heal after
  the URL swap — without handling, users' disabled tracks would silently return. The move's
  version now includes a one-time localStorage remap of stored entries to the new URLs.
- **S-5 (accepted, §3.2 amended):** the bucket CORS rule as specified would have made the
  clone-stage rehearsal fail or be waived; the clone origin is now temporarily added for
  rehearsal and removed before production.
- **S-6 (§5, accepted as adapted):** the original draft claimed Realtime propagation the
  design didn't actually wire. In the revised §5 the mechanism is specified: refetch of the
  current table's overrides on the existing 15-second resync tick and on Music-panel open.
  (The checker's "global OR my party" filter problem disappears with the global layer.)
- **S-7 (§5, accepted):** the stale-cache third state is now named honestly in §5.4, including
  the worst case (one missed shared-track join), and the cache is keyed to the app build
  version and discarded on version change.
- **S-8 (§5, accepted as adapted):** the schema now carries the mood `CHECK` constraint, and
  the read policy is specified (members read their own table's rows via `is_party_member`;
  fetches scoped to the current table). The checker additionally verified the assumed gates
  exist in the live schema (`is_admin()`, `is_party_dm()`, `rename_party`'s gate).
- **N-1 (accepted, §2c corrected):** B2 storage is $0.00695/GB-month and the free egress
  allowance is 3× average stored volume/month (~2.5 GB here); the ~$1/~$3 conclusions stand.
- **N-2 (accepted, §2a corrected):** Supabase egress is two pools (Free 5 GB + 5 GB cached;
  Pro 250 GB + 250 GB cached); the Free conclusion is unchanged.
- **N-3 (accepted, §3.7 amended):** post-deletion rollback is hour-scale via the per-file
  pipeline, and repo size ≠ published size (git history does not shrink; harmless).
- **N-4 (noted):** the dead `music-player.js` carries its own stale 59-track mood arrays —
  one more reason it stays untouched and unloaded.
- **N-5 (accepted, noted in §5.4):** if the interim array move lands, mood counts are
  re-stated in the same commit.
- **N-6 (no issue):** the CC-BY re-hosting reasoning in §4 Risk 5 was checked and holds;
  credits keying (`split("/").pop()`) works unchanged on full URLs after the move.

### Independently confirmed (not taken on trust)

Inventory numbers to the byte (127 files / 819,442,102 B locally; the 127-vs-128 delta is
exactly 2,676,452 B and genuinely unresolved — §3.1's published-tree manifest is the right
mitigation); `index.html` loads only `app.js`; `MUSIC_TRACKS` matches disk 1:1 with no
base-URL constant today; Web Audio routing and the total absence of `crossOrigin` (Risk 1 is
real); `music_state.track` string storage + exact-equality follower matching, **including
consumers the plan didn't name** (wedge-recovery reload, bookmark resume, `musicTrackByFile`)
— all derive from `track.file`, so the §3.4 transform covers them; the music-start push sender
and hook never read track/URL/title (§3's "untouched" proof holds); 60 `MUSIC_INCOMPETECH`
keys, all basenames of live tracks; post-delete published size ≈ 262 MB. Provider figures:
Supabase Free/Pro quotas and $0.09/GB overage, R2 free tier (10 GB, 1M/10M ops, $0 egress,
$0.015/GB-month beyond) and the documented bucket-CORS behaviour for public access, B2's
first-10-GB-free and $0.01/GB egress — all verified against current published pages
2026-12-11. §5.1's account of today's mood assignment verified exactly.

### What remains open after Stage 2

1. **The Supabase plan check** (§2a) — still unverified, still decisive for the §2 branch.
   Two minutes in the dashboard at the Go gate.
2. **Nathan's Go**, with three explicit decisions in front of him: R2 vs Supabase-if-Pro;
   the R2 payment-card step (or the B2 fallback); and the §5.4 interim offer (name the
   misplaced battle tracks to fix the shipped defaults in the move's version, or leave them
   for the DM-gated editor).
3. **The 128th published file** — unresolved until the §3.1 manifest is generated at move
   time; the sequence already handles it.
4. Everything else is execution: clone-test stage next (bucket + patched app + deletion
   script rehearsed), then production, then Nathan's phone check before any deletion.
