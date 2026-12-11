# Deploying the Edge Function + Vault (DM tools item 1)

Plain-language runbook. State as of 2026-12-01 evening: the
function is deployed (v1, verified live), the migration is fixed
after review (see below) but not run yet, and the app change is
written locally. Steps in this order. Do not skip the order:
**the app change must ship together with the function deploy,
never before it.** If the app went live first, story drafting
would point at a function that does not exist yet.

Review 2026-12-01 evening: a column-only revoke in chunk 2 does
nothing while the Stage 2 table-level grant stands, so chunk 2
now revokes the table grant and grants back only the safe
columns. Chunk 1 now looks up a Vault secret by name before
creating one, checks ownership on store and delete, and indexes
the usage log. Cutover uses a NEW Gemini key, not a re-save of
the old one. The function is deployed as v2 (atomic save/clear,
reserve-first rate limit), verified live 2026-12-01 about
17:50 PT, so chunk 1 is safe to run now.

What this buys: the host's Gemini key moves out of the plain
`ai_connections` column into Supabase Vault, and the `gemini-ai`
Edge Function becomes the only path that loads it. The browser
never reads the key again.

## What you need

- The deploy runs through the Supabase Management API, not the
  CLI: the CLI rejects the `hsurr:` surrogate, so the deploy
  helper is
  `~/workspace/custom-connectors/custom.supabase-cli/bin/deploy.py`
  (connector doc `custom.supabase-cli`). It needs Nathan's
  personal access token, stored as `custom.supabase-cli`
  (created 2026-12-01, scoped to the-quest-table, Full access,
  expires about 2026-12-08; a fresh token is needed after that).

No secrets to set for the function: Supabase injects
`SUPABASE_URL`, `SUPABASE_ANON_KEY`, and
`SUPABASE_SERVICE_ROLE_KEY` into Edge Functions automatically.

## Step 1 — Deploy the Edge Function

Deployed 2026-12-01 about 16:29 PT as v1 through the Supabase
Management API, not the CLI: the CLI rejects the `hsurr:`
surrogate ("Invalid access token format"), so the deploy helper
is `~/workspace/custom-connectors/custom.supabase-cli/bin/deploy.py`
(connector doc `custom.supabase-cli`), posting the raw
`index.ts` to `/v1/projects/{ref}/functions/deploy`. Verified:
201, status ACTIVE, version 1, verify_jwt true; an
unauthenticated invoke returns 401 UNAUTHORIZED_NO_AUTH_HEADER.

A v2 redeploy (atomic `ai_key_save` / `ai_key_clear` wrappers
and the reserve-first rate limit, after the second review)
landed 2026-12-01 about 17:50 PT, verified: status ACTIVE,
version 2, verify_jwt true, unauthenticated invoke returns
401 UNAUTHORIZED_NO_AUTH_HEADER. Chunk 1 is safe to run now.

## Step 2 — Run migration chunk 1 (SQL editor)

In the Supabase dashboard, SQL editor, same project
(lstaouwvgalwceswnwvi). Run the extracted chunk 1 file:
`~/workspace/dnd-hub/migrations/ai-vault-edge-function-chunk1.sql`
(180 lines: the header plus chunk 1, first `begin;` to the
first `commit;`, plus its sanity checks).

Expected: Success. It adds the Vault reference column, makes
`api_key` nullable, adds the `ai_usage_log` table with an index
on owner and time, and adds the three Vault wrapper functions
(`ai_key_save`, `ai_key_read`, `ai_key_clear`; save and clear
are each one transaction). Nothing here breaks the live app:
the current app keeps reading and writing `api_key` directly
until the new app lands.

After chunk 1, Rick verifies the service role can use the
usage log (via the API, not the editor): insert, read back,
and delete one test row in `ai_usage_log`. The table is
service-role only, and the function inserts a row on every
generate call, so this must work before the app deploys.

Sanity check (optional, same editor):

```
select column_name, is_nullable from information_schema.columns
  where table_schema = 'public' and table_name = 'ai_connections'
  and column_name in ('vault_secret_id', 'api_key');
select count(*) from public.ai_usage_log;
```

Both should succeed. `vault_secret_id` is nullable, `api_key`
is now nullable too, and the usage log starts empty.

## Step 3 — Deploy the app (v210)

The app change is already in the local files (`app.js`,
`index.html`). Deploy it the usual way:

1. In `index.html`, bump the version queries by one from the
   live v209: `app.js?v=208` becomes `app.js?v=209`, and
   `styles.css?v=149` becomes `styles.css?v=150`.
2. Run `python3 ~/workspace/upload_hub.py` (background, ~5–11 min).
3. Verify on the live site: the Pages index references the new
   version queries and the live file sizes match local.

After this step the app calls the function for drafting, saving,
and clearing. Nathan's saved key still works: the function reads
the old plaintext copy until cutover.

## Step 4 — Run migration chunk 2 (SQL editor)

Same editor, **only after step 3**: run the extracted chunk 2
file: `~/workspace/dnd-hub/migrations/ai-vault-edge-function-chunk2.sql`.

Expected: Success. It revokes every grant on the table to the
browser roles (authenticated, anon, PUBLIC) in one statement,
then grants back only what the browser uses: read `owner_id`
and `enabled`, update `enabled`.
The browser no longer sends `updated_at` (the `set_updated_at`
trigger maintains it), so that column is not granted either.
No browser path can ever read or write a plaintext key again.
A column-only revoke would not do this: the Stage 2
table-level grant covers every column. The Edge Function
(service role) is not affected, as long as its access is a
direct grant, not only through PUBLIC: before running, check
the grants query in the chunk 2 file and confirm service_role
shows its own rows. Do not run this before step 3:
the old app reads `api_key` on load, and drafting would fall
back to paste until the new app lands.
the old app reads `api_key` on load, and drafting would fall
back to paste until the new app lands.

## Step 5 — Cutover: save a NEW key once

In the app, Settings → Your AI: create a NEW Gemini key in
Google AI Studio and paste that in, then tap Save key. Do not
re-save the old key: it was readable by the browser until
cutover and may sit in backups. The function validates the new
key with one small test call, stores it in Vault, and clears the
old plaintext copy. That is the cutover. The status should read
"A key is saved on your account." Save the new key in 1Password
first, and delete the old key in AI Studio after the cutover
works.

**Cutover is on hold until chunk 2 is reviewed.** Do not run
steps 4 or 5 until the chunk 2 grants have been reviewed.

Then test: open the Story Creator, tap "Draft with AI" with a
premise filled in. It should draft fields. The no-key paste
fallback is unchanged for anyone without a key.

## Cutover tests (before calling it done)

Test with the actual client roles, not just the SQL editor:

- Signed out (anon) and signed in (authenticated): neither can
  read or write `api_key`, change `vault_secret_id`, or execute
  the Vault wrappers (`ai_key_save`, `ai_key_read`,
  `ai_key_clear` are service-role only). Run this in the SQL
  editor after chunk 2 commits. For `api_key` and
  `vault_secret_id` expect all three false for both roles. For
  `enabled` expect `can_insert` false for both; `can_read` and
  `can_update` true only for `authenticated`. RLS still applies
  on top: the "owner all" policy lets a user read and update
  only their own row.

  ```sql
  select role_name, column_name,
         has_column_privilege(role_name, 'public.ai_connections', column_name, 'SELECT') as can_read,
         has_column_privilege(role_name, 'public.ai_connections', column_name, 'INSERT') as can_insert,
         has_column_privilege(role_name, 'public.ai_connections', column_name, 'UPDATE') as can_update
  from (values ('anon'), ('authenticated')) as roles(role_name)
  cross join (values ('api_key'), ('vault_secret_id'), ('enabled'), ('owner_id')) as cols(column_name);
  ```
- Test the shipped toggle with a signed-in account: it updates
  that account's own row, the trigger maintains `updated_at`,
  and another account's row cannot be changed. The privilege
  query checks columns, not row ownership.
- Test Save, Draft, and Clear through the Edge Function with a
  fresh key after chunk 2 runs, to confirm the function still
  works once PUBLIC is revoked.
- Saving a fresh key clears the plaintext field: check the row
  afterwards, `api_key` is null and `vault_secret_id` is set.
- Drafting succeeds in the Story Creator with the new key.
- Clear key leaves drafting without a saved credential: the
  status reads "No key saved", and drafting falls back to paste
  instead of using an old key.
- Once the new key works, revoke the old Gemini key in AI
  Studio. Clearing the database field does not invalidate
  copies that may already exist.

## If something goes wrong

- Function deploy fails: nothing is live yet, fix the error and
  re-run step 1. The app and the database are untouched.
- Chunk 1 fails: the app and the function are untouched; fix the
  error and re-run chunk 1 (it is re-runnable: `if not exists`,
  `create or replace`, `drop` before policy creates are not
  needed here because the objects are new).
- App deploy fails: the function and the database are fine;
  drafting still works the old way until the new app lands.
- After cutover, drafting fails: the key in Vault is the one
  saved in step 5. Re-save it in Settings; the function updates
  the same Vault secret in place. The old plaintext copy is gone
  by then, so keep the key somewhere safe (1Password) before
  starting step 5.

## Rate limits (for the record)

Generous, in one place in the function (`index.ts`, top):
**30 calls per minute and 500 per day, per host account.**
A story draft, parse, or checklist check is one call each.
If a limit is ever hit, the app shows "Too many AI calls in the
last minute" or "Today's AI limit for this account is reached."

## Paid rule (for the record)

Attaching a key requires a paid subscription, at no extra cost
to the paying subscriber; a free account cannot attach a key.
The check starts **open (allow)** until subscriptions exist, so
Nathan's own key keeps working. It enforces once subscriptions
exist.

## More than one AI (bring your own AI) — added 2026-12-03 (Nathan)

The design is provider-neutral. Today only Gemini is wired in,
but the shape already supports more providers. The rule is:
**everything the app already does must keep working with any
provider a host connects.**

How it fits together:

- One connection per host, stored in `ai_connections` (Vault).
  The host connects once; that key serves story drafting and
  campaign AI; players ride on the host's key.
- The Edge Function is the only path that loads a key. Adding a
  provider means adding one adapter in the function (each
  provider has a different endpoint and request/response shape).
  The app keeps calling the same actions (`status` /
  `save_key` / `clear_key` / `generate`) with a provider field.
  No rebuild of the app or the key storage.
- A provider fits when it has a simple API key, JSON/structured
  output (the story creator needs it), fast responses (campaign
  chat), and a cost per call the host can carry for a whole
  table.

Providers, in the order to add them:

- **Gemini (live now, gemini-3.5-flash-lite): the default.**
  Fast, JSON mode, and basically free on Google's tier. Best
  for cost.
- **Claude (Anthropic, Sonnet / Haiku): best for story.** If
  you want better writing, better DM narration, better prose,
  this is the pick. Sonnet is the sweet spot; Haiku is the
  cheap/fast one.
- **OpenAI (GPT-4o mini / GPT-4o): the key most people
  already have**, so the easiest for a new host to connect.
  Cheap and reliable JSON mode.
- **DeepSeek: very cheap, solid quality**, less well known.
- **Muse Wonder (Meta Model API, `muse-wonder-1.0`): the Muse
  option.** Pay-as-you-go, $4 per million input tokens, $0.20
  cached input, $20 output (Standard mode, verified
  2026-12-03 on dev.meta.ai). 1M token context. Good at
  long-running, agentic work — keeping track of a whole
  campaign over many turns and remembering context — which is
  the campaign AI's real job. For pure story prose, Claude is
  still the better writer. Pricier on output than Claude
  Sonnet. Notes: a Muse consumer subscription does NOT include
  API credits; the API is separate pay-as-you-go billing with a
  card. Muse Wonder Full is not on the public API at all (only
  via Muse Code $50/$200 plans). The model is still labeled
  preview, so limits and behavior can change.

Recommendations (for the Settings → Your AI screen, once more
than one provider exists):

- Want the best story and DM narration? Use Claude.
- Want the cheapest way to run a table? Use Gemini.
- Already have an OpenAI key? Use that, it just works.
- Want the AI to remember a long campaign and keep the threads
  straight? Muse Wonder is built for that kind of long-horizon
  work, but it costs more per word out.
