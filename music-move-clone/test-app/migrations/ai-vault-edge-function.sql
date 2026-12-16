-- Host AI key in Supabase Vault, behind the gemini-ai Edge Function
-- (DM tools item 1; design DM-STORY-CREATOR-DESIGN.md, Stage 2 call path).
-- The host's Gemini key moves out of the plaintext ai_connections
-- column into Supabase Vault. ai_connections keeps only the Vault
-- secret id. The Edge Function (supabase/functions/gemini-ai) loads
-- the key with the service role, checks the caller, the enabled
-- flag, the paid-host rule, and the rate limits, then calls Gemini.
-- The browser never reads the key again after the app deploy.
--
-- Run in the Supabase SQL editor (same project, lstaouwvgalwceswnwvi).
--
-- CHUNK 1 (lines below, up to the chunk 2 marker): run BEFORE the
-- app deploy. It adds the Vault reference column, makes api_key
-- nullable so the function can clear it on cutover, adds the usage
-- log the function rate-limits against (with an index on owner and
-- time), and adds the three Vault wrapper functions. Nothing here breaks the current app: the old
-- app keeps reading and writing api_key directly until the new app
-- lands, and the function falls back to that column until cutover.
--
-- CHUNK 2 (after the chunk 2 marker): run AFTER the app deploy,
-- at cutover time. It revokes the browser's read and write access
-- to the api_key column, so no browser path can ever read or write
-- a plaintext key again. The Edge Function uses the service role
-- and is not affected. Do not run chunk 2 before the app deploy:
-- the old app reads api_key on load and drafting would fall back
-- to paste until the new app lands.
--
-- After chunk 2, Nathan creates a NEW Gemini key in AI Studio
-- and saves that in Settings, Your AI (paste the new key, Save).
-- Do not re-save the old key: it was readable by the browser
-- until cutover and may sit in backups. The function validates
-- the new key, stores it in Vault, and clears the old plaintext
-- copy. That is the cutover.
--
-- ADDITIVE ONLY, except chunk 2's revoke. No existing table changes
-- besides the two ai_connections column changes above.

begin;

-- Vault is pre-installed on Supabase projects; this is a no-op
-- when it already is.
create extension if not exists supabase_vault with schema vault;

alter table public.ai_connections
  add column if not exists vault_secret_id uuid;

-- The function sets this to null on cutover. The column keeps its
-- length check; a stored key is still 1-512 chars.
alter table public.ai_connections
  alter column api_key drop not null;

-- One row per AI call the function accepts, for the rate limits.
-- Service role only: RLS is on and no policy grants the browser
-- anything, so only the Edge Function (service role) can read or
-- write it. Rows older than 2 days are pruned by the function.
create table if not exists public.ai_usage_log (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  action text not null default 'generate',
  created_at timestamptz not null default now()
);

alter table public.ai_usage_log enable row level security;

revoke all on public.ai_usage_log from anon, authenticated;

-- The rate-limit counts read by owner and time, so index both.
create index if not exists ai_usage_log_owner_created_idx
  on public.ai_usage_log (owner_id, created_at desc);

-- Vault wrappers. Security definer so they run as the table owner
-- and can touch Vault; granted ONLY to service_role, which is the
-- Edge Function. The browser (authenticated) cannot call them at
-- all, and no caller-supplied owner id is ever trusted: the
-- function passes the user id from the verified JWT.
--
-- Each wrapper is one database transaction, and the Edge Function
-- makes a single RPC call for each save or clear. A Vault write
-- and the row change happen together, so a save cannot leave an
-- orphaned secret and a clear cannot leave a stale row pointing
-- at a deleted secret, or a plaintext key the fallback would
-- resurrect.
--
-- ai_key_save: stores the owner's key in Vault (creates the
-- secret on first save, updates it in place on a re-save, same
-- secret id, no orphans) and points the row at it, clearing the
-- old plaintext copy. The secret is named with the owner's
-- account id; a secret under this name from an earlier save is
-- updated, never duplicated (Vault names are unique). Enabled is
-- kept on a re-save, true on a first save.
-- ai_key_read: returns the decrypted key for the owner's secret,
-- or null when the id does not belong to that owner.
-- ai_key_clear: deletes the owner's Vault secret and the whole
-- row, so the Vault reference and any legacy plaintext key go
-- together. Vault deletes use DELETE FROM vault.secrets (the
-- documented call); there is no vault.delete_secret() function.
--
-- Drop the previous two-call wrappers if an earlier version of
-- this migration ever ran; they are superseded by save/clear.
drop function if exists public.ai_key_store(uuid, text, uuid);
drop function if exists public.ai_key_delete(uuid, uuid);
drop function if exists public.ai_key_delete(uuid);

create or replace function public.ai_key_save(p_owner uuid, p_secret text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := 'ai-key-' || p_owner::text;
  v_id uuid;
begin
  if p_secret is null or char_length(p_secret) = 0 or char_length(p_secret) > 512 then
    raise exception 'bad key';
  end if;
  select id into v_id from vault.secrets where name = v_name;
  if v_id is not null then
    perform vault.update_secret(v_id, p_secret, v_name, 'Quest Table host AI key');
  else
    v_id := vault.create_secret(p_secret, v_name, 'Quest Table host AI key');
  end if;
  insert into public.ai_connections (owner_id, provider, vault_secret_id, api_key, enabled)
    values (p_owner, 'gemini', v_id, null, true)
    on conflict (owner_id) do update set
      vault_secret_id = excluded.vault_secret_id,
      api_key = null;
  return v_id;
end;
$$;

-- ai_key_read: returns the decrypted key for the owner's secret,
-- or null when the id does not belong to that owner.
create or replace function public.ai_key_read(p_owner uuid, p_secret_id uuid)
returns text
language sql
security definer
set search_path = ''
as $$
  select decrypted_secret
  from vault.decrypted_secrets
  where id = p_secret_id
    and name = 'ai-key-' || p_owner::text
  limit 1;
$$;

-- ai_key_clear: removes the owner's Vault secret (Clear key) and
-- the connection row in one transaction.
create or replace function public.ai_key_clear(p_owner uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from vault.secrets where name = 'ai-key-' || p_owner::text;
  delete from public.ai_connections where owner_id = p_owner;
end;
$$;

revoke all on function public.ai_key_save(uuid, text) from public, anon, authenticated;
revoke all on function public.ai_key_read(uuid, uuid) from public, anon, authenticated;
revoke all on function public.ai_key_clear(uuid) from public, anon, authenticated;
grant execute on function public.ai_key_save(uuid, text) to service_role;
grant execute on function public.ai_key_read(uuid, uuid) to service_role;
grant execute on function public.ai_key_clear(uuid) to service_role;

commit;

-- Sanity checks (run after chunk 1, before the app deploy):
-- select column_name, is_nullable from information_schema.columns
--   where table_schema = 'public' and table_name = 'ai_connections'
--   and column_name in ('vault_secret_id', 'api_key');
-- select count(*) from public.ai_usage_log;
-- (Both should succeed. vault_secret_id is nullable; api_key is
-- now nullable too. The usage log starts empty.)
-- Service-role check (Rick, via the API, not the editor):
-- insert, read back, and delete one test row in ai_usage_log,
-- to prove the function can log usage. The table is service-role
-- only: anon and authenticated were revoked above.

-- ==================== CHUNK 2 ====================
-- Run AFTER the app deploy (see the header). Locks the plaintext
-- column away from the browser: no read, no write. The Edge
-- Function (service role) is not affected. Do NOT run this chunk
-- before the app deploy: the old app reads api_key on load and
-- drafting would fall back to paste until the new app lands.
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
-- The revoke removes grants to authenticated, anon, and PUBLIC;
-- the checks below verify effective access for both browser
-- roles. A table-level revoke also removes the corresponding
-- column privileges for the named grantees, so no separate
-- column revoke is needed. Privileges inherited through another
-- role are not removed by this statement; the checks below
-- would show them.
--
-- Before running: confirm the Edge Function keeps its access.
-- Revoking PUBLIC removes only grants made to PUBLIC, not direct
-- grants, but if service_role reached this table only through
-- PUBLIC, the function would lose its row reads. Check first:
-- select grantee, privilege_type from information_schema.role_table_grants
--   where table_schema = 'public' and table_name = 'ai_connections'
--   and grantee in ('service_role', 'PUBLIC');
-- service_role must show its own SELECT rows (and INSERT, UPDATE,
-- DELETE). If it only appears through PUBLIC, stop and fix the
-- grant before running this chunk.

begin;

revoke all privileges on table public.ai_connections
  from authenticated, anon, public;

grant select (owner_id, enabled)
  on public.ai_connections to authenticated;
grant update (enabled)
  on public.ai_connections to authenticated;

commit;
-- Sanity checks (run after chunk 2 commits, which is after the
-- app deploy). All rows should show false for sensitive access;
-- only authenticated should show true for the two enabled
-- columns, assuming signed-out clients do not need connection
-- status. RLS still applies on top of these grants: the "owner
-- all" policy lets a user read and update only their own row.
-- select role_name, column_name,
--        has_column_privilege(role_name, 'public.ai_connections', column_name, 'SELECT') as can_read,
--        has_column_privilege(role_name, 'public.ai_connections', column_name, 'INSERT') as can_insert,
--        has_column_privilege(role_name, 'public.ai_connections', column_name, 'UPDATE') as can_update
-- from (values ('anon'), ('authenticated')) as roles(role_name)
-- cross join (values ('api_key'), ('vault_secret_id'), ('enabled'), ('owner_id')) as cols(column_name);
-- For api_key and vault_secret_id expect all three false for
-- both roles. For enabled expect can_insert false for both;
-- can_read and can_update true only for authenticated. For
-- owner_id expect can_read true only for authenticated, and
-- can_insert and can_update false for both.
