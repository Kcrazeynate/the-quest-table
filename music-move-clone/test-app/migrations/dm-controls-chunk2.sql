-- DM controls. CHUNK 2 of 2. Run after chunk 1.
-- What it does: the dm_events table, one row per animation fired
-- (a custom animation from the DM bar, or a turn re-flash), plus the
-- two narrow fire RPCs. The app subscribes to this table over Realtime,
-- so every connected player in the campaign receives the animation;
-- delivery goes to eligible subscribers, not necessarily to every
-- player at the same instant. Events are fire-and-forget: the app never
-- updates or deletes them, and old rows are just history.
--
-- Boundaries (external reviews, 2026-12-02):
-- * The browser cannot INSERT into dm_events at all. Firing goes
--   through fire_dm_animation / reflash_dm_turn, which check the
--   caller is the current DM, find the preset (or combatant) in that
--   campaign, and copy the text and effect from the row, so a client
--   cannot fire a preset from another campaign or submit its own
--   text, effect, or target. A turn event always uses effect 'turn'.
-- * Both RPCs fail closed: they require a signed-in caller and a
--   positive DM result (is_campaign_dm IS NOT TRUE rejects NULL),
--   and they test IF NOT FOUND right after each SELECT INTO.
-- * Default execution is revoked from PUBLIC and anon before the
--   grant to authenticated, so an anonymous client cannot call them.
-- * A custom event requires a preset at firing time. The foreign key
--   is ON DELETE SET NULL, so deleting a preset keeps the fired
--   event's text and effect (copied at fire time) while its
--   animation_id becomes null; that is history, not a live row.
-- * Re-flash is a manual highlight: the client chooses the target
--   combatant and the RPC validates that choice against the campaign.
--   The app passes the combatant whose turn it currently is. The RPC
--   does not re-derive turn state because battle_state is keyed by a
--   hashed integer with no campaign column, so it cannot be joined by
--   campaign in SQL.
--   The target is the combatant id, not a player key: combatants
--   carry no player column, they link to characters by name, and the
--   client matches the combatant to its own character when it plays
--   the highlight back. If two characters share the name, the client
--   skips the match rather than guessing.
-- * campaign_id has a foreign key with ON DELETE CASCADE, so a deleted
--   campaign takes its events with it.
-- * The app subscribes to INSERT only for playback (v225), so the
--   SET NULL flip on an old row never replays it.
-- Run once. Expected: Success.
begin;

-- 1. The fired events. kind is 'custom' (a saved animation the DM
-- fired, animation_id points at dm_animations) or 'turn' (a re-flash
-- of the green turn highlight, target_combatant is the combatant whose
-- turn it is). text/effect are copied onto the row at fire time so the
-- event renders even if the saved animation is later deleted.
-- target_character is who a custom animation is sent to: null means
-- the whole table, a character id means only that character's player's
-- client plays it. The event itself stays in the log for every
-- campaign member to read, so the table can verify it happened; a
-- targeted send is not a secret message. The DM picks the recipient
-- from a dropdown in the DM bar; the dropdown shows readable names
-- (first name plus last initial, then a number when those still
-- match), and the code uses the ID.
create table if not exists public.dm_events (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.campaigns(id) on delete cascade,
  kind text not null check (kind in ('custom', 'turn')),
  text text not null default '',
  effect text not null default 'gold'
    check (effect in ('gold', 'damage', 'heal', 'levelup', 'slot', 'item', 'down', 'turn', 'xp', 'sparkle')),
  target_combatant uuid references public.combatants(id) on delete set null,
  target_character uuid references public.characters(id) on delete set null,
  animation_id uuid references public.dm_animations(id) on delete set null,
  created_by uuid not null,
  created_at timestamptz not null default now()
);

-- Defensive: if an earlier draft of this chunk ran, the table exists
-- without target_character. Add it explicitly; CREATE TABLE IF NOT
-- EXISTS does not add a column to an existing table.
alter table public.dm_events
  add column if not exists target_character uuid references public.characters(id) on delete set null;

create index if not exists dm_events_campaign_idx
  on public.dm_events (campaign_id, created_at desc);

alter table public.dm_events enable row level security;

-- Reads: campaign members only. That is how the table receives a
-- fired animation.
drop policy if exists "Members read" on public.dm_events;
create policy "Members read" on public.dm_events for select
  using (public.is_campaign_member(campaign_id) or public.is_admin());

-- Writes: none for the browser. Firing goes through the RPCs below,
-- which run as SECURITY DEFINER and do their own checks. There are
-- deliberately NO update/delete policies: an event that was fired
-- cannot be edited or recalled.
drop policy if exists "DM insert" on public.dm_events;

-- Explicit grants: SELECT only for the browser roles.
revoke insert, update, delete on public.dm_events from public, anon, authenticated;
grant select on public.dm_events to authenticated;

-- 2. Fire a saved custom animation. The caller must be the current DM
-- of the campaign, the preset must live in that campaign, and the
-- preset must be theirs (the list is private). The text and effect
-- are copied from the preset, never taken from the caller. The optional
-- target is a character in the same campaign; null sends it to the
-- whole table, a character id sends it only to that character's player.
-- Defensive: drop the two-argument overload from the earlier draft.
-- Creating the three-argument function with a default does not replace
-- the two-argument one, and a call with two arguments would still hit
-- the old version.
drop function if exists public.fire_dm_animation(uuid, uuid);
create or replace function public.fire_dm_animation(
  p_campaign_id uuid,
  p_animation_id uuid,
  p_target_character_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_preset record;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  select * into v_preset
    from public.dm_animations
    where id = p_animation_id
      and campaign_id = p_campaign_id
      and owner_id = auth.uid();
  if not found then
    raise exception 'animation not found in this campaign';
  end if;
  if p_target_character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = p_target_character_id
        and campaign_id = p_campaign_id
    ) then
      raise exception 'target character not found in this campaign';
    end if;
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_preset.text, v_preset.effect, null, p_target_character_id, p_animation_id, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$$;

revoke execute on function public.fire_dm_animation(uuid, uuid, uuid) from public, anon;
grant execute on function public.fire_dm_animation(uuid, uuid, uuid) to authenticated;

-- 3. Re-flash the turn highlight. The caller must be the current DM
-- of the campaign, and the target must be a combatant in that
-- campaign. The app passes the combatant whose turn it currently is.
-- The event stores the combatant id; the client matches it to its own
-- character by name when it plays the highlight back.
create or replace function public.reflash_dm_turn(
  p_campaign_id uuid,
  p_combatant_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_combatant record;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  select * into v_combatant
    from public.combatants
    where id = p_combatant_id
      and campaign_id = p_campaign_id;
  if not found then
    raise exception 'combatant not found in this campaign';
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'turn', 'Your turn!', 'turn', p_combatant_id, null, null, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$$;

revoke execute on function public.reflash_dm_turn(uuid, uuid) from public, anon;
grant execute on function public.reflash_dm_turn(uuid, uuid) to authenticated;

-- 4. Link combatants to characters by ID. A combatant is created by
-- typing a name, so it carries no player link today and the client
-- matches by name; two characters with the same name are ambiguous.
-- character_id is the stable link: the character row's UUID, unique
-- and never changing (the gamer tag is unique too, but the user can
-- change it, so the row ID is the safer anchor). Null for enemies and
-- NPCs, which are not characters. The app sets it when the DM adds a
-- combatant whose name matches exactly one character; the turn
-- highlight prefers it and falls back to the name match only for
-- older rows.
alter table public.combatants
  add column if not exists character_id uuid references public.characters(id) on delete set null;

create index if not exists combatants_character_idx
  on public.combatants (character_id);

-- The character_id link must point at a character in the same campaign
-- as the combatant. The app only links from the current campaign's
-- characters, but enforce it here too. A character that later moves
-- campaigns leaves a stale link behind; that link is harmless because
-- the client only matches IDs against the current campaign's
-- characters, so a moved character simply stops matching.
create or replace function public.validate_combatant_character()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = new.character_id
        and campaign_id = new.campaign_id
    ) then
      raise exception 'combatant character must be in the same campaign';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists combatants_character_campaign on public.combatants;
create trigger combatants_character_campaign
  before insert or update of character_id, campaign_id on public.combatants
  for each row execute function public.validate_combatant_character();

-- Realtime: the DM bar fires an event and every connected client in
-- the campaign renders it. Guarded so a re-run is safe.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'dm_events'
  ) then
    alter publication supabase_realtime add table public.dm_events;
  end if;
end $$;

commit;
