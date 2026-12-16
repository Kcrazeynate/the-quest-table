# gemini-ai Edge Function

Deno runtime, deployed with the Supabase Management API (see
`~/workspace/custom-connectors/custom.supabase-cli/bin/deploy.py`
and connector doc `custom.supabase-cli`; the Supabase CLI rejects
the `hsurr:` surrogate, so the CLI deploy path does not work from
here). This is the only path that loads a host's Gemini key: the
key lives in Supabase Vault, the `ai_connections` table keeps only
the Vault secret id, and the browser never sees the key.

## Actions (POST, caller's JWT in Authorization)

- `status` — `{ ok, has_key, enabled }` for the caller's account.
  `has_key` is true when a Vault secret or a pre-cutover plaintext
  key exists on the row.
- `generate` — `{ prompt, json?, campaign_id? }` — checks the
  caller is signed in, the connection is on, the paid-host rule,
  campaign membership when a `campaign_id` is given, and the
  rate limits, then calls Gemini and returns `{ ok, text }` or
  `{ ok: false, message }`. Story drafting passes no campaign_id
  (the caller is the host, using their own key). Campaign-AI
  calls pass one: the caller must be a member of that campaign,
  and the call then runs on the CAMPAIGN HOST's connection —
  host = `campaigns.owner_id` — so the host's key, on/off
  switch, daily cap, image flag, and usage log are what govern,
  whoever at the table asked. Refusals on that path name the
  host as the one who can change things. ONE fallback (Nathan,
  2026-12-12): only when the campaign owner has NO KEY
  CONNECTED AT ALL, the TABLE owner's connection covers
  instead — table = `campaigns.party_id`, owner =
  `parties.created_by` (the app's own isTableHost definition) —
  with that host's key, switch, cap, image flag, and bill. A
  campaign owner whose key is off or capped never triggers it.
  And the table owner counts only while they still SIT at the
  table: a key can only ever serve a table its owner currently
  sits at (Nathan, 2026-12-12), so the creator is the table's
  host for key purposes only while a `party_members` row seats
  them there (the same rows the app's table list is built
  from). A creator who has left the table is never reached by
  the fallback, and is never named in a refusal or reported by
  `status` as a host who could cover or connect a key.
  Every usage row also records the acting caller (`actor_id`,
  needs `migrations/ai-usage-log-actor.sql`, run before this
  function deploys) so the billed host can see who spent a call.
- `status` with a `campaign_id` — the host-connection variant:
  a campaign member gets `{ ok, has_key, enabled, is_own,
  via_fallback, has_table_host }` for the EFFECTIVE connection
  (the campaign host's, or the table host's when it covers by
  fallback; booleans only), so campaign surfaces can tell
  whether the AI can run at that table and whose switch governs
  it. Non-members are refused.
- `save_key` — `{ api_key }` — validates the key with one small
  Gemini call, then makes one `ai_key_save` RPC: the wrapper
  stores the key in Vault (updates in place on a re-save) and
  points the row at the secret, clearing the old plaintext copy,
  in a single transaction. This is the cutover step: saving a
  fresh key moves the account into Vault.
- `clear_key` — one `ai_key_clear` RPC: the wrapper deletes the
  Vault secret and the row together, in a single transaction, so
  no orphan secret or stale row is left behind.

## Limits (in `index.ts`, one place each)

- Rate limits, generous by design: **30 calls per minute and 500
  per day, per host account**, rolling windows, counted in the
  `ai_usage_log` table. A story draft, parse, or checklist check
  is one call each.
- Paid-host rule: **open (allow) until subscriptions exist.**
  Attaching a key requires a paid subscription, at no extra cost
  to the subscriber; a free account cannot attach a key. When
  subscriptions are built, the check in `paidHostAllowed` is where
  it enforces. No subscriptions table is invented here.
- Model: `gemini-3.5-flash-lite`, one place in the file. The key is
  sent only to `generativelanguage.googleapis.com`, never logged.
- Retries: a 429 from Gemini is never retried; a 503 is retried
  once after 2 seconds (same rules as the app's old direct path).
- Prompts are capped at 100,000 characters.

## Atomicity (by design)

- Save and clear are each a single RPC to a security-definer
  wrapper (`ai_key_save`, `ai_key_clear`), so the Vault write
  and the row change happen in one database transaction. A save
  cannot leave an orphaned secret, and a clear cannot leave a
  stale row the plaintext fallback would resurrect.
- The rate limit reserves the call's slot first: `generate`
  inserts its usage row, then counts including it, and proceeds
  only while the count is within the limit. Concurrent calls
  cannot both slip under the same limit.
- Vault deletes use `DELETE FROM vault.secrets`, the documented
  call. There is no `vault.delete_secret()` function.
