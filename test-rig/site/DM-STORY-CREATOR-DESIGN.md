# DM Tools Design — written up from Nathan's calls, 2026-11-30

Two tools, designed before any code (standing rule). The **DM Story Creation tool** (hub todo #17) is where a DM writes an adventure. The **campaign select card Start / AI-framework handoff** is where a finished story becomes a campaign: the card shows the player the overview and hook, and on Start the AI gets the framework — setting and premise, quests and what finishes them, key NPCs and places, progression.

Research behind this design: `~/workspace/research_notes/dnd-adventure-creator-research-20261130-2329/report.md` (also published as the "D&D Adventure Creator Research" page). The field list it recommends — 21 must-have, 18 should-have, 12 nice-to-have fields, each with a one-line reason — is the starting point for the field set below.

## Decision 1 — Fields with AI drafting, plus an import path (LOCKED 2026-11-30 ~16:13 PT)

Fields are the underlying model. Two ways to fill them:

- **AI drafting.** The DM gives a few prompts (premise, villain, setting) and the AI drafts the fields, then the DM edits. The field blocks a new DM fills in themselves teach them to write.
- **Import.** An experienced DM with a pre-written adventure pastes the whole story into one box, the AI parses it into the structured fields, and the DM verifies each field before it is used.

Verification is the essential step, either way. The AI will misread things — a red herring taken as fact, a missed clue, a guessed DC — and it has to guess what is DM-only versus player-facing, so the DM sets those flags while verifying. Import needs text; a photo of handwritten notes or a scanned PDF would need extraction first. Named SRD monsters can be pulled in as stat blocks; homebrew stats need the DM to check them.

## Decision 2 — Both: run it, and optionally share it (LOCKED 2026-11-30 ~16:17 PT)

Every finished story becomes a campaign the DM runs, and sharing it to the Mission Board is the DM's choice. The both option encourages people to put their adventures on the app.

- The board shows only the player-facing blurb. Visibility flags guard the DM-only parts.
- Played-it-only ratings apply to shared adventures, same as starters.
- The author keeps control: edit, unpublish.
- Starting a campaign takes a copy, so later edits do not change running campaigns.
- User-made adventures appear in the board's New and All rows, possibly with their own community row.

## Decision 3 — Automatic as the primary way, manual paste as the fallback (LOCKED 2026-11-30 ~17:26 PT)

On Start the app hands the framework to the campaign's AI as structured instructions. No copy and paste. If no AI or key is set up, Start asks for that first, or falls back to giving the DM clean text to paste into their own AI.

## Decision 4 — Checklist with a warning at Start, never a hard gate (LOCKED 2026-11-30 ~18:14 PT)

The six-element adventure check is shown as a checklist, not enforced:

1. Three separate leads.
2. A twist in the middle and a twist at the end, with the first suspect never the whole story.
3. A choice with a real cost.
4. A non-combat way to win, and a way to lose without dying.
5. An NPC who wants something different, and an NPC who will lie for a good reason.
6. A consequence that carries forward.

The AI fills the checklist in from the fields, and the DM corrects the ticks it gets wrong, the same way they verify everything else. At Start, missing elements produce a warning and a nudge to try for a fully checked-off list, but the DM can start anyway. Nathan's reason: not every story needs every one of those elements to be interesting and fun.

## Creator incentives (starting set LOCKED 2026-11-30 ~17:03 PT)

- **Free host-tier months** earned by plays and good ratings.
- **Featured board placement plus creator badges/trophies** (profile trophy room).
- **Referral-style credit** when a group subscribes after playing your adventure (extends the planned referral codes).

Guardrail: reward plays and ratings, never uploads, or the board fills with junk. Played-it-only ratings are what make the rewards honest. Nathan's words: giving people free time to continue using the app is the idea starting out; it does two things, it incentivizes them to share and it gives stories for other people to play.

Later phase, not launch: **paid adventures and tipping a creator** (Nathan confirmed 2026-11-30 ~17:04 PT he definitely likes tipping later on). Needs Stripe payouts and tax plumbing.

## Stage 2 AI call path (LOCKED 2026-11-30 ~19:06 PT, corrected ~19:12 PT)

- **One API connection for the whole site, not one per feature.** A paying member connects their AI once, with an API key in Settings, and that same connection is used everywhere the site needs AI: the story creator drafting and the campaign AI. Nathan's words (2026-11-30 ~19:12 PT): if a paying member has already connected an AI through an API key, why would they then need to connect it again for the story creator? They would not. The creator never asks for its own key.
- **Players ride on the host's connection.** A base or free player joining a paid host's campaign needs no AI of their own. The host's connected AI covers the whole campaign, and AI chat is how players reach it. (Nathan, 2026-11-30 ~19:15 PT.) Consequence: the key lives with the host's account in Supabase (owner-only RLS), not only in the host's browser, so the campaign's AI can use it for everyone in the campaign. Storage: ai_connections table, migration migrations/host-ai-connection.sql.
- **Off switch for the host's AI.** (Nathan, 2026-11-30 ~19:17-19:18 PT: "We should make an off switch for that too so people are not just using up someone's connected Ai allotment", "Or some kind of protection", "For the host Ai".) The host's AI connection has an on/off switch in Settings ("AI on"). When off, the key is not used anywhere: the story creator falls back to the paste option and the campaign AI does not use it, so nobody can use up the host's allotment. Stored as the `enabled` flag on ai_connections, default on. A usage cap is built on top of the switch (Nathan, 2026-12-03, v248/v249, Edge Function v3/v4): one overall daily cap per key owner (`daily_cap` on ai_connections, default 500), set by the owner in Settings ("AI usage" card), plus an image permission (`allow_images`, default false, chat only unless allowed). The Edge Function reads both from the owner's row on every call. There is no hardcoded daily default and no ceiling in the code; the default of 500 lives in the column default, and a host with a large AI subscription can set a high cap. Usage shown as "X of Y used in the last 24 hours" via `ai_usage_today()`. Per-campaign and per-player caps are parked (Nathan, 2026-12-03: "Overall cap only for now, add the granular ones later").
- **Player-facing AI goes through an Edge Function, not the browser.** (Review of the ai_connections design, 2026-11-30; the table and owner-only RLS are correct for the host's own drafting, but the design contradicts itself for players.) The host's browser reads their own key and calls Gemini directly for drafting, which works. Players can never read the host's key, and widening the policy would expose it to every player. So AI chat and any other player-facing AI call a Supabase Edge Function with the player's JWT; the function checks campaign membership, the enabled flag, and the paid-host rule, loads the key with the service role, and calls Gemini with the x-goog-api-key header, returning only the result. The key never reaches any browser. That is also where per-campaign and per-player rate limits and spending caps live. When that lands (Stage 4), the key moves to Supabase Vault and ai_connections keeps only the secret id, and the key column becomes write-only (no select on api_key, only a has_key or masked-tail view). Until then the key sits in plaintext in the table, readable only by the owner via RLS; that is the known limitation of the Stage 2 direct-call design. The app already uses the x-goog-api-key header, never a query parameter. The set_updated_at bodies in story-creator.sql and host-ai-connection.sql were verified identical 2026-11-30. Paid rule (Nathan, 2026-12-01, correcting his earlier tap for free-for-all): attaching a key requires a paid subscription, at no extra cost to the paying subscriber; a free account cannot attach a key. The check starts open until subscriptions exist, then enforces.
- **DMs use their own Gemini key (BYOK).** Each DM pastes a free Gemini API key once in Settings; the app calls Gemini straight from the browser. No cost to Nathan, no new backend, matches the BYOK plan in the business plan. Gemini first, since that is what the site's AI already runs on; other AIs can be added to the same connection later.
- **Key storage:** once, account-level, in Supabase. The key lives in the `ai_connections` table (one row per account, owner-only RLS), never only in the host's browser: a base or free player joining a paid host's campaign needs no AI of their own, because the host's connected AI covers the whole campaign and AI chat is how players reach it, so the campaign's AI has to be able to use the key for everyone in the campaign. The key is never logged and never sent anywhere except generativelanguage.googleapis.com. A DM re-enters it only if they clear it; it travels with the account, not the device. (Corrected 2026-11-30 ~19:15 PT; was per-device localStorage.)
- **Default model:** gemini-3.5-flash-lite with JSON response mode (the model the hooks already use; 2.5-flash was retired for our key in November 2026, so do not default to it). Model availability changes, so keep the model name in one place that is easy to change.
- **No key, no block:** a DM with no key gets the manual paste fallback from Decision 3 — clean text to paste into their own AI.
- The three prompt specs live in DM-STORY-AI-PROMPTS.md: draft fields from prompts, parse a pasted adventure, fill the six-element checklist. The verification flow (DM checks each field, AI flags every guess) is part of Stage 2.

## Edge Function + Vault built (2026-12-01, not yet deployed)

DM tools item 1, the follow-up from the Stage 2 design review. The
key moves out of the plaintext `ai_connections` column into
Supabase Vault, and the `gemini-ai` Edge Function is the only path
that loads it. Status: built, not deployed, not live. Deploy
runbook: `EDGE-FUNCTION-DEPLOY.md`.

- Function: `supabase/functions/gemini-ai/index.ts` (Deno).
  Actions: `status`, `generate`, `save_key`, `clear_key`. It
  checks the caller's JWT, the enabled flag, the paid-host rule,
  campaign membership when a campaign id is given, and the rate
  limits, then calls Gemini with the host's key. Model is
  gemini-3.5-flash-lite. A 429 is never retried; a 503 is retried
  once after 2 seconds. The key is never logged.
- Rate limits (generous, in one place in the function): 30 calls
  per minute and 500 per day, per host account, counted in the
  `ai_usage_log` table.
- Paid rule: the check starts OPEN (allow) until subscriptions
  exist, so Nathan's own key keeps working; it enforces once
  subscriptions exist. A paying subscriber pays nothing extra.
- Migration: `migrations/ai-vault-edge-function.sql`. Chunk 1
  (lines 35-133) runs before the app deploy: Vault reference
  column, `api_key` nullable, usage log, three Vault wrapper
  functions granted only to service_role. Chunk 2 (lines 142-146)
  runs after the app deploy: revokes the browser's read and write
  on the `api_key` column.
- App: `app.js` routes story drafting through
  `db.functions.invoke("gemini-ai")`, and Settings save/clear go
  through the function too. The browser never reads the key. The
  direct browser path to Gemini is kept only to validate a freshly
  typed key in Settings before it is handed to the function. The
  no-key paste fallback is unchanged.
- Cutover: Nathan re-saves his key once in Settings, Your AI.
  Until then the function falls back to the old plaintext copy,
  so a saved key keeps working. The app change must ship together
  with the function deploy, never before it.

## Stage 3 and Stage 4 shipped as v197 (2026-12-01 ~06:30 PT)

- Stage 3: the Start review in the Story Creator warns about any of the six adventure check items that are missing, names them, and nudges toward a fully checked-off list, but the DM starts anyway. Never a hard gate.
- Stage 4: "Start as a campaign" in the story editor creates a campaign for the DM's party through the existing create_party_campaign RPC (end-or-save for the party's current campaign first, same as Campaign Settings). Before the app switches to the new campaign, it writes a snapshot copy of the story (source_story_id pointing at the original, campaign_id at the new campaign), so later edits to the story do not change the running campaign, and marks the original "Started as a campaign". Snapshots are owner-only and hidden from the story list; the campaign AI reads the framework from the snapshot by campaign_id. With the host AI connected, Start says the connected AI will run the campaign from the framework. With no key, or the AI switched off, Start points at Settings, Your AI, and offers the framework as clean text to copy and paste into the DM's own AI. The text never carries the API key.
- The Edge Function plus Vault move for player-facing AI (from the Stage 2 design review) is still to build; it is the follow-up for the campaign AI calling the host key on players' behalf, not part of this release.

## Stage 5 shipped as v198 (2026-12-01 ~06:45 PT)

- Post to the board: a finished story (status Ready to run) gets a "Share to Mission Board" button in the editor, and "Remove from the Mission Board" once shared. The board listing comes from the list_shared_stories function (migration migrations/stage5-board-sharing.sql), which returns only the player-facing projection: never DM-only background, premise, villain goal/plan/motive, stakes, failure condition, climax, rewards, progression, or secrets. Level range, party size, and starting level are mechanical cover facts and are always shown; every other scalar is shown only when the author marked it player-facing (blurb, hook, alternative hook, and what the players know default to player-facing). Locations show name, read-aloud text, and map link only; NPCs show name and role only; quests show giver, goal, and reward only. Encounters, secrets, and endings are never shared. Unpublishing never touches campaigns already running from the story: they have their own copies.
- Start from the board: a shared story shows as a "Community story" card in New, All, Most popular (player count times average rating, like other campaigns), Matches, and search results. Its detail shows the blurb, hook, what the players know, quests, and places, plus the story rating. "Start this campaign" opens the same Start review as Stage 4 (checklist warning, party pick, AI status), then creates the campaign through create_party_campaign and copies the full story with copy_shared_story (source_story_id on the copy), so later edits to the original do not change the running campaign. The original is never touched by the starter. With no AI connected, the framework is shown to copy after the campaign starts.
- Played-it-only ratings for shared stories: 1 to 5 stars through story_ratings, with can_rate_story mirroring can_rate_campaign (played in a campaign started from the story, not the author, and that campaign is complete, or the player left it, or all of its quests are Done). Owners cannot rate their own story.
- The migration (chunk 1: shared flag, list_shared_stories, copy_shared_story; chunk 2: story_ratings, can_rate_story) must be run in the SQL editor before sharing works; until then the board shows no shared stories and the Share button says the update is needed instead of crashing. The starter "Start this campaign" button is still the old placeholder: starting a starter needs the starter's framework in the app, which is the planned Phase 5 starter work, not Stage 5.

## Stage 5 security fix shipped as v199 (2026-12-01 ~06:46 PT)

- A security review of the Stage 5 migration (pasted by Nathan) found one serious bug before the migration was run: copy_shared_story let any signed-in user copy a full story, secrets included, by calling it with a null campaign id, which skipped the ownership check. Fixed: the campaign id is now required, and the caller must own it, or the call fails with "You can only start a campaign you own." One campaign holds at most one snapshot copy (partial unique index on stories (campaign_id) where source_story_id is not null).
- Sharing now goes through a share_story function, not a direct column update: only the story's owner may call it, sharing needs status Ready to run and all six checklist keys present (true or false, never all true, per Decision 4), and it sets shared and shared_at itself. A trigger blocks direct writes to those two columns, with the function passing a transaction-local flag so its own write goes through. The app calls the RPC and shows its errors plainly.
- The projection no longer returns owner_id: attribution is the display name from profiles, falling back to "Host". Rating averages, counts, and the caller's own rating are computed in the projection, so the board never reads the ratings table, and the ratings read policy now allows only the caller's own rows. The board uses the projection's author_name and aggregates. Locations, NPCs, and quests have a per-item "Hide from board" checkbox in the editor, and hidden items stay out of the projection. can_rate_story also excludes the DM of the snapshot campaign. The "Own story rating write" policy is renamed "Own story rating insert". The board index is now on shared_at desc where shared. No new index was needed on campaign_players(campaign_id) or stories(source_story_id): both lookups are already covered by a primary key and an index. The ratings table is created in chunk 1, not chunk 2, because the projection reads it and a SQL function cannot be created while a table it reads does not exist yet.
- Residual gaming surface, reported not fixed: an author could still rate their own story from a second account that plays a campaign started from it. No minimum players, sessions, or time was added; the rating bar stays the same as campaign ratings.
- The migration is now safe to run: chunk 1 (lines 64-309), then chunk 2 (lines 318-388), each should report Success.

## Image uploads shipped as v200 (2026-12-01 ~07:54 PT)

- One Supabase Storage bucket (story-images, migration migrations/story-images-storage.sql) holds every image a DM uploads for a story: the cover photo, NPC portraits, enemy images, and maps. JPEG, PNG, WebP, or GIF, 5 MB max, uploaded into a folder named with the DM's own account id. Anyone may read; only a signed-in DM may upload into their own folder. The migration must run first (chunk 1: bucket and policies; chunk 2: the board projection update); until then the upload buttons say the update is needed instead of failing silently.
- Cover photo: an upload slot in Basics, stored in fields.cover_image so saving never breaks before the migration runs. It is player-facing by design, and shows on the board card, in the board detail, and in the story list. The world map option in the picker reads "Quest Table map" (picker only; the Maps tab is untouched).
- NPC portraits: an upload slot on each NPC row (stored as portrait on the row). Enemy images: an upload slot on each encounter row (stored as image on the row). A preview shows once uploaded, and the DM can replace or remove it. The board projection returns a portrait only for NPCs not hidden from the board, and the board detail lists People with their portraits. Enemy images never leave the author's account, because encounters are never shared.
- Map upload: the picker has an "Upload a map" button as the primary path. The file goes up, a map row is created in the current campaign (named from the filename) and picked for the location at once, and the Maps tab shows it like any other map.
- AI image generation is a later option, not built: it would generate from the description already written, using the host's connected AI, and image generation is a separate cost from text drafting.

## Image uploads security fix shipped as v201 (2026-12-01 ~08:13 PT)

- A security review of the v200 image-uploads migration (pasted by Nathan) found three must-fix problems before the migration was run. Fixed in migrations/story-images-storage.sql and the app.
- The hidden test no longer casts to boolean: `(v ->> 'hidden')::boolean` raised an error on any garbage hidden value ("yes", "hidden", "") and would have taken the whole board down, since list_shared_stories is open to anonymous users. The test is now cast-free: an item stays in the projection unless `coalesce(v ->> 'hidden', 'false')` is 'true', 't', or '1'. A garbage value simply does not hide the item.
- Two buckets instead of one. story-images stays public and holds ONLY covers and NPC portraits, the images the public board shows. story-images-private (public = false) holds enemy images and unshared maps. The public select policy on storage.objects is dropped entirely: public URLs work without it, and the policy let anyone enumerate every object through the Storage list API. The private bucket has owner-only insert, select, update, and delete policies (folder named with the caller's own account id). Private images are viewed through signed URLs the app generates at render time, good for an hour and cached per path.
- Uploads use a random filename (crypto.randomUUID plus the extension from the MIME type), never the original filename. The app stores the object path in fields or the map row, never a full URL. The board projection returns a full public URL only for a plain stored path (no scheme, no parent traversal, no leading slash, not empty); anything else returns null, so an author cannot point the board at an external URL. The rating average is rounded to two decimals.
- Bucket inserts use on conflict do update, so re-running the migration updates the bucket settings instead of silently keeping old ones.
- Known limitation, recorded not fixed: a copied story's images still point at the original author's folder, because copy_shared_story copies fields and SQL cannot copy storage objects. If the author deletes them, the running campaign loses its images. The real fix is copying the objects into the new owner's folder at campaign start, which needs an Edge Function; that is Stage 4 architecture work (the same Edge Function planned for player-facing AI calls), not this build.
- Not built here, noted to Nathan: no upload quota or paid gating, no moderation or report path, and no orphaned-file cleanup job for replaced or deleted images.
- The migration is now safe to run: chunk 1 (lines 39-79), then chunk 2 (lines 87-187), each should report Success.

## Image uploads second security fix shipped as v202 (2026-12-01 ~08:24 PT)

- A second security review of the v201 migration (pasted by Nathan) found two more things to fix before the migration runs. Fixed in migrations/story-images-storage.sql and the app.
- The old "Story images public read" policy is now dropped in chunk 1: the v201 file removed the create but never added the drop, so if the first version of the file ever ran, the old policy would have kept letting anyone enumerate the public bucket.
- Hidden is now fail-closed in all three places (locations, NPCs, quests): an item shows only when `coalesce(lower(v ->> 'hidden'), 'false') = 'false'`. The v201 test failed open: "True", "TRUE", "yes", or any odd hand-edited value would have published a hidden item.
- The path check is now a strict allowlist in one immutable helper, public.story_image_public_url(p_owner, p_path), used by both the cover and the NPC portrait so the two cannot drift apart. A path is valid only when it is the story owner's own folder, the cover or portrait kind, a random UUID filename, and an allowed extension; anything else returns null. The v201 denylist missed encoded traversal, backslashes, query strings, and control characters, and never checked the path belonged to the story owner.
- The storage policies now check the kind folder: only cover and portrait kinds in the public bucket, only enemy and map kinds in the private one (verified against the app's kind strings: "cover", "portrait", "enemy", "map"). The update policy is gone entirely, not just constrained: the app only uploads new objects (upsert is false) and never updates one, so nothing can move an object between buckets.
- The app now tolerates missing images: every image that displays a story image (board card and detail cover, board People portraits, story list cover, editor cover preview, NPC portrait and enemy image previews, map preview) hides itself on a load error instead of showing a broken image. That is the cheap half of the copy problem: a copied story's enemy image in the private bucket will not load for the new DM, and a deleted cover will not load either, and both now fail quietly.
- The random-name fallback for browsers without crypto.randomUUID now generates a UUID-shaped hex string (8-4-4-4-12), so the board's strict path check accepts it exactly like a real randomUUID.
- Known limitation, still recorded not fixed: a copied story's images still point at the original author's folder. The object-copy half needs an Edge Function at campaign start; that is Stage 4 architecture work. Not built here, noted to Nathan: no upload quota or paid gating, no moderation or report path, and no orphaned-file cleanup job.
- The migration is now safe to run: chunk 1 (lines 49-99), then chunk 2 (lines 107-213), each should report Success.

## Image uploads hardening pass (2026-12-01 ~08:35 PT, migration-only, no app version)

- A third security review of the v202 migration (pasted by Nathan) said the version was ready to run and nothing blocked it, with four checks and minor hardening. All three pre-run checks were clean at the time: the stories table held only The Vanishing Soul with no cover or portrait stored, the only storage upload call in app.js uses upsert: false, and neither bucket existed.
- Nathan ran the migration at ~08:37 PT, during this hardening pass, with the v202 file. Both buckets now exist live (created 08:37:32 PT) and the v202 projection is live. The hardening landed on GitHub after that run, so it is NOT in the database yet. The fix is to re-run the same file: both chunks are re-runnable (every policy create is preceded by a drop-if-exists, the helper is create-or-replace, the grants are idempotent). New chunk lines: chunk 1 (lines 55-116), then chunk 2 (lines 124-237).
- The four hardening pieces, all in migrations/story-images-storage.sql:
  - An owner-only select policy on the public bucket (authenticated, the caller's own folder): the Storage API's remove() also checks that the caller can see the object, so without it a DM could not delete their own cover or portrait. Scoped to the owner's own folder it cannot expose anything to anyone else. Added now rather than testing first, because a broken delete button is worse than a redundant policy.
  - `array_length(storage.foldername(name), 1) = 2` on both upload-policy branches, so paths cannot nest deeper than `<id>/<kind>/file`.
  - `jsonb_typeof(v) = 'object'` on the three projection where clauses (locations, NPCs, quests), so a stray string or number in a list does not produce an empty entry with null fields.
  - Execute on public.story_image_public_url revoked from public and granted only to authenticated; the security definer projection still calls it, since it runs as the owner.
- Still open, not built: upload quota or paid-DM gating, moderation or a report path, orphaned-file cleanup, and copying objects at campaign start (Edge Function work). The copy limitation stands: a copied story's images point at the original author's folder, and its private enemy images will not load for the new DM; the app hides missing images instead of showing broken ones.

## For the instructions (user guide, when features are final)

- A DM using Muse can have their own Muse agent open the site, sign in as them, and fill in the story creator fields. No API key needed; it uses their Muse tokens and only works for their own account. The built-in drafting is the quicker in-app path.

## Supporting design (from the research, not yet decided)

- **Structure picker.** The creator offers a structure — five-room dungeon, three-act, node-based, Lazy DM, 2024 DMG — scaffolding the same fields differently.
- **Field-level visibility.** Every field carries a flag: player-facing, DM-only, or revealed-when. The player view is a generated projection of the fields. Kanka's per-field permissions plus preview-as-player is the model.
- **AI-DM handoff extras over paper.** Explicit information control (never reveal hidden info, never lead toward clues, narrate only what the character perceives, dice resolved before narration); machine-readable quests with testable completion and failure conditions; per-scene objectives, DCs, and branching (success, failure, partial, if skipped); per-NPC knowledge, voice, and state; a rules hierarchy (adventure over SRD 5.2 over oracle); and a persistent structured world-state register (dead/alive, revealed/unrevealed, promises, inventory, HP, quest flags, doom-clock stage) re-read every turn, the fix for documented AI forgetting, drift, and hallucination.
- **Map location picker.** When a story location is linked to a map the DM has already made, the creator shows the map itself with its sections highlighted, at least as a reference, not just a dropdown. A dropdown does not explain much — the DM needs to see where things are. The world map's named regions and the area maps' keyed locations are the sections to highlight. Each location in the story carries its map link (map plus section/marker) in the `fields` data, so the pick survives into the Start handoff. (Nathan, 2026-11-30 ~19:04 PT, testing the creator on his phone: right now there is only one map, so its option reads "Quest Table map"; more maps will fill the list later. And uploading their own map is probably what DMs will use the most, so the upload path is the primary one in the picker, not an afterthought. That needs a storage place for uploaded map images, such as a Supabase Storage bucket, plus an upload button in the picker that creates the map row.)

## What the DM AI is for (Nathan, 2026-12-01 ~11:34 PT)

- The DM AI's primary job is creating story, in the creator, and then running the campaign for the people the DM hosts. That is what the AI is for.
- Mechanical tracking is not AI work: character cards, HP, spell slots, XP and gold are programmed, not read by the AI, except where an event exists only as free text in the log (see todo #29 for the full design: program everything that can be a tap, use AI only for what is narrated in free text). Keeping the AI on story and the code on tracking is the point: the AI's effort goes to the story and the running of the campaign, not to bookkeeping.
