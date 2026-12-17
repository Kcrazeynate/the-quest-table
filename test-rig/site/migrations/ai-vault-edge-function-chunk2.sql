-- ==================== CHUNK 2, PART 2: THE CHUNK ====================
-- Run AFTER part 1 (pre-check) and AFTER the app deploy. Locks
-- the plaintext column away from the browser: no read, no write.
-- The Edge Function (service role) is not affected. Do NOT run
-- this before the app deploy: the old app reads api_key on load
-- and drafting would fall back to paste until the new app lands.
--
-- A column-only revoke does NOT do this job. The Stage 2
-- migration granted select, insert, update, delete on the whole
-- table to authenticated, and a table-level grant permits every
-- column, so revoking api_key alone changes nothing. Revoke the
-- table grant entirely, then grant back only what the browser
-- uses. The browser reads enabled and filters on owner_id, and
-- updates enabled (the on/off toggle); updated_at is maintained
-- by the set_updated_at trigger, so the browser no longer sends
-- it. Save and Clear go through the Edge Function. After this,
-- select * from the browser fails with permission denied, and
-- the app must name columns, which the shipped app already does
-- (select("enabled")).
--
-- The revoke removes grants to authenticated, anon, and PUBLIC.
-- A table-level revoke also removes the corresponding column
-- privileges for the named grantees, so no separate column
-- revoke is needed. Privileges inherited through another role
-- are not removed by this statement; part 3 would show them.
--
-- After this commits, run part 3 (checks).

begin;

revoke all privileges on table public.ai_connections
  from authenticated, anon, public;

grant select (owner_id, enabled)
  on public.ai_connections to authenticated;
grant update (enabled)
  on public.ai_connections to authenticated;

commit;
