# Music move, clone stage part 1 — REPORT

**Date:** 2026-12-11. **Scope:** prepare the Cloudflare R2 bucket and upload the music library.
The production site was NOT touched: nothing was deployed to GitHub Pages, the live app tree's
`app.js` was not edited, and nothing was deleted anywhere.

## 1. Public address turned on — DONE

- The bucket `quest-table-music` now has its public `r2.dev` address enabled:
  **pub-bb3758ec51924f839933b4f58fc6b523.r2.dev**
- Verified by reading the setting back after the change: `enabled = true`.

## 2. CORS (the rule that keeps the player from going silent) — DONE, with one flag

Set on the bucket and read back exactly as written:

- Allowed origin: `https://kcrazeynate.github.io` (the live site)
- Allowed methods: GET and HEAD
- Allowed request headers include `Range`
- Exposed response headers: Content-Length, Content-Range, Accept-Ranges, ETag

**Flag — no clone-site origin was added, because there isn't one to add.** The plan said to
temporarily add the clone rehearsal site's origin. I searched the rehearsal records under
`~/workspace/dnd-hub` and checked the GitHub account itself: the "clone" in every earlier
rehearsal is the clone *database* project (quest-table-clone), not a second website. The
GitHub account holds only two repos — the production site and the Elite Dangerous guide — so
no clone Pages origin exists. **Part 2 will need this handled before a clone app test can
hear music:** whatever origin the patched clone app is actually served from has to be added
to this CORS rule first (a one-line change), or the clone test will play silence for reasons
that have nothing to do with the app.

## 3. The song list (manifest) — DONE, and the mystery 128th file is solved

Built from the **published** GitHub Pages tree (repo `Kcrazeynate/the-quest-table`, branch
`main`, commit `35f41d51ed6f8b964a212fb483215063533a051b`), never from local disk alone:

- **128 files, 822,118,554 bytes total** — exactly the audit's published numbers.
- **The 128th file is `travel-voyages-of-the-valiant.mp3`** (2,676,452 bytes). It exists on
  the published site but not on local disk. (The plan guessed it might be the same-sized
  `opening-voyages-of-the-valiant.mp3`; that one is present locally — the missing one is its
  travel sibling.) It was downloaded from the live Pages site into
  `music-move-clone/downloads/` and its byte size matches the published tree exactly. The
  local app tree was not modified to do this.
- All other 127 published files match the local copies byte-size for byte-size. Zero
  mismatches.
- Mood counts in the manifest: opening 21, travel 20, combat 21, dungeon 20, town 22, rest 24.
- The manifest (names, byte sizes, SHA-256 hashes) is saved as `manifest.json` in this folder.

## 4. Upload — DONE, complete

- **128 of 128 songs uploaded** to the bucket, each keyed by its plain filename, each stored
  with Content-Type `audio/mpeg`.
- **822,118,554 bytes** total. Zero failures, zero retries needed on any file.
- Uploaded in mood order (opening, travel, combat, dungeon, town, rest) by the resumable
  script `upload.py` in this folder; per-file results are in `upload-log.json`.

## 5. Verification (public side, no login) — ALL PASS

- **Every song answers:** HEAD requests to all 128 public URLs returned 200 with a
  Content-Length matching the manifest exactly — 128/128.
- **Every song is labelled right:** all 128 serve as `audio/mpeg`.
- **Seeking works:** one range request per mood (6 total) each returned **206** with exactly
  the 1,000 bytes asked for — the shared-track mid-song join depends on this.
- **The CORS rule answers:** a request carrying the live site's Origin came back with
  `Access-Control-Allow-Origin: https://kcrazeynate.github.io` and the exposed headers listed
  in §2, plus `Accept-Ranges: bytes`.
- Full machine-readable results are in `verify-results.json` in this folder.

## What did not happen

- No app code was changed (that is part 2). No production deploy. No deletions — the songs
  still live on GitHub Pages exactly as before, and the local masters are untouched.
- The only open item carried forward is the CORS flag in §2: a clone origin must be added
  when part 2 decides where the patched clone app will be served from.

## Files in this folder

- `manifest.json` — the frozen song list from the published tree
- `configure_bucket.py` — the domain + CORS setup (already run, verified by read-back)
- `upload.py` / `upload-log.json` / `upload.out` — the upload and its record
- `verify.py` / `verify-results.json` — the public-side checks and their results
- `downloads/travel-voyages-of-the-valiant.mp3` — the recovered 128th song
- `cf.py` — the shared Cloudflare helper the scripts use
