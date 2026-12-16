-- Phase 5, step 2 — chunk 2 of 4. Run after chunk 1.
-- Backfill the couples campaign to Frozen Sick.
-- Expected: one row returned (the couples campaign, starter_id 'frozen-sick').
-- If it returns no row, see the note below the update.
-- Chunk 2: backfill the couples campaign to Frozen Sick.
-- Only touches a row whose starter_id is still null, so a rerun
-- preserves a later correction. RETURNING shows exactly what changed.
begin;

update public.campaigns set starter_id = 'frozen-sick'
where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d' and starter_id is null
returning id, name, starter_id;

commit;

-- If chunk 2 returns no row, run this to tell "already backfilled"
-- apart from "missing or assigned to another starter":
-- select id, name, starter_id from public.campaigns
-- where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d';
-- starter_id 'frozen-sick' means already backfilled; another value
-- means it was assigned elsewhere, leave it; null or no row means
-- the campaign is missing, investigate before continuing.

