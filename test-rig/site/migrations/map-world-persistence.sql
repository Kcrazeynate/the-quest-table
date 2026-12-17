-- Map persistence per world + table (v315, Nathan 2026-12-06).
--
-- Rule: a world map does not start fresh when a new story starts on
-- the same table, and switching away from a world and back keeps
-- everything uncovered on it. Fog, markers and visited places belong
-- to the WORLD on a TABLE, not to one story (campaign).
--
-- How it works (app side, no schema change to the map tables):
-- maps / map_cells / map_markers stay per-campaign rows, but whenever
-- the app creates a map row for a world, it copies the table's
-- existing state for that world (revealed fog cells + markers, with
-- visited flags) from the most-explored map row of the same world on
-- another campaign of the same party. Returning to a world therefore
-- restores it; a world never played on the table starts covered.
--
-- This file adds only the one new table the app needs: the explicit
-- "Save for later" bookmark per world per table, shown in the Maps
-- tab's "Worlds on this table" section. Persistence itself is
-- automatic and does not depend on the bookmark; the bookmark is how
-- a DM marks a world they mean to come back to, so it is listed
-- first and its state is easy to find again.
--
-- Run order: clone first, then production. Idempotent: safe to
-- re-run (CREATE TABLE IF NOT EXISTS, DROP + CREATE policies).

create table if not exists public.table_saved_maps (
  id uuid primary key default gen_random_uuid(),
  party_id uuid not null references public.parties(id) on delete cascade,
  world_id text not null,
  saved_by uuid,
  saved_at timestamptz not null default now(),
  unique (party_id, world_id)
);

alter table public.table_saved_maps enable row level security;

drop policy if exists "Members read" on public.table_saved_maps;
create policy "Members read" on public.table_saved_maps
  for select using (public.is_party_member(party_id) or public.is_admin());

drop policy if exists "DM insert" on public.table_saved_maps;
create policy "DM insert" on public.table_saved_maps
  for insert with check (public.is_party_dm(party_id) or public.is_admin());

drop policy if exists "DM delete" on public.table_saved_maps;
create policy "DM delete" on public.table_saved_maps
  for delete using (public.is_party_dm(party_id) or public.is_admin());

-- Post-checks (fail the run if any of these is wrong).
do $$
declare
  v_policies integer;
begin
  if not exists (select 1 from information_schema.tables
                 where table_schema = 'public' and table_name = 'table_saved_maps') then
    raise exception 'map-world-persistence: table_saved_maps missing';
  end if;
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname = 'public' and c.relname = 'table_saved_maps' and c.relrowsecurity) then
    raise exception 'map-world-persistence: RLS not enabled on table_saved_maps';
  end if;
  select count(*) into v_policies from pg_policies
    where schemaname = 'public' and tablename = 'table_saved_maps';
  if v_policies <> 3 then
    raise exception 'map-world-persistence: expected 3 policies, found %', v_policies;
  end if;
end $$;
