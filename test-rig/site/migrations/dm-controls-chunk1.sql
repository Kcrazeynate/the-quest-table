-- DM controls. CHUNK 1 of 2. Run this first, then chunk 2.
-- What it does: the dm_animations table, the DM's saved list of custom
-- animations (name, the words shown, the visual effect). The DM builds
-- each one once and fires it anytime from the DM bar; firing is chunk 2
-- (dm_events, via RPC). No app code reads this table until v225.
--
-- Boundaries (external review, 2026-12-02):
-- * campaign_id and owner_id are immutable to browser clients: the
--   table-wide UPDATE is revoked and only UPDATE (name, text, effect)
--   is granted, so a preset cannot be moved to another campaign.
-- * Only the CURRENT DM manages presets: update and delete require
--   ownership AND is_campaign_dm, so a former DM cannot keep editing
--   a campaign they no longer run.
-- * Preset reads are owner-only (plus admin), not members-read, so a
--   player cannot read a surprise animation's text before it fires.
--   Fired events (chunk 2) stay members-read; that is how the table
--   receives them.
-- * campaign_id has a foreign key with ON DELETE CASCADE, so a deleted
--   campaign takes its presets with it.
-- Run once. Expected: Success.
begin;

-- 1. The saved list: one row per custom animation the DM built.
-- owner_id is the DM who built it (their list, not the campaign's);
-- campaign_id scopes it to the campaign it was built for.
create table if not exists public.dm_animations (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.campaigns(id) on delete cascade,
  owner_id uuid not null,
  name text not null,
  text text not null,
  effect text not null default 'gold'
    check (effect in ('gold', 'damage', 'heal', 'levelup', 'slot', 'item', 'down', 'turn', 'xp', 'sparkle')),
  created_at timestamptz not null default now()
);

create index if not exists dm_animations_campaign_idx
  on public.dm_animations (campaign_id, created_at);

alter table public.dm_animations enable row level security;

-- Reads: the owner only (plus admin). A campaign member must not read
-- a preset's text before the DM fires it, or a surprise is spoiled.
drop policy if exists "Members read" on public.dm_animations;
drop policy if exists "Owner read" on public.dm_animations;
create policy "Owner read" on public.dm_animations for select
  using (owner_id = auth.uid() or public.is_admin());

-- Writes: the DM who owns the row, and only while they still run the
-- campaign. Insert also requires the caller to be a DM/owner of the
-- campaign, so a player cannot plant animations in a campaign they
-- do not run.
drop policy if exists "Owner insert" on public.dm_animations;
create policy "Owner insert" on public.dm_animations for insert
  with check (public.is_campaign_dm(campaign_id) and owner_id = auth.uid());

drop policy if exists "Owner update" on public.dm_animations;
create policy "Owner update" on public.dm_animations for update
  using (owner_id = auth.uid() and public.is_campaign_dm(campaign_id))
  with check (owner_id = auth.uid() and public.is_campaign_dm(campaign_id));

drop policy if exists "Owner delete" on public.dm_animations;
create policy "Owner delete" on public.dm_animations for delete
  using (owner_id = auth.uid() and public.is_campaign_dm(campaign_id));

-- Explicit grants: the browser roles get the operations the policies
-- allow. The table-wide UPDATE is revoked and only the three editable
-- columns are granted, so campaign_id and owner_id cannot be changed
-- by a browser client at all, whatever the policy says.
revoke update on public.dm_animations from public, anon, authenticated;
grant select, insert, delete on public.dm_animations to authenticated;
grant update (name, text, effect) on public.dm_animations to authenticated;

commit;
