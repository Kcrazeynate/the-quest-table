-- AI usage: record which player spent a call (actor attribution)
--
-- Staged 2026-12-12 with the host-key table-owner fallback build
-- (fix-rehearsal/2026-12-12-host-key-ai/). STATUS: RUN ON
-- PRODUCTION 2026-12-12 (the host-key launch, app v458 /
-- function v6), before the function deploy, and verified by
-- reading ai_usage_log's columns back from information_schema
-- (actor_id uuid, nullable, present). Never run on the clone
-- (its Management token was dead). It had to land BEFORE the
-- updated gemini-ai Edge Function deployed, because the new
-- function writes actor_id on every usage row it inserts.
--
-- Nathan (2026-12-12): a host whose key serves their whole
-- table should be able to see WHICH member spent each call, not
-- just that the allotment went down. ai_usage_log already
-- records the bill (owner_id = the connection owner whose cap
-- the call counts against); this adds who acted.
--
--   actor_id   the signed-in user who made the call. On the
--              caller's own connection actor_id = owner_id. On
--              a campaign call it is the member who asked,
--              while owner_id stays the host whose key paid
--              (the campaign owner, or the table owner when
--              the fallback is covering).
--
-- Additive only: the column is nullable, there is no backfill,
-- and existing rows keep actor_id null (they predate the
-- record; nothing about their counting changes — the caps and
-- rate limits read owner_id and created_at, never actor_id).
-- ON DELETE SET NULL, unlike owner_id's cascade: if a member
-- account is ever deleted, the host's usage history (and its
-- counts) should survive with the actor simply unnamed.
--
-- The Edge Function writes ai_usage_log with the service role,
-- and the table stays revoked from anon/authenticated, so no
-- policy or grant changes are needed for the new column.

alter table public.ai_usage_log
  add column if not exists actor_id uuid
    references auth.users(id) on delete set null;

comment on column public.ai_usage_log.actor_id is
  'The signed-in user who made the call this row bills to owner_id. Null on rows written before the column existed.';
