-- join_party, rescoped to the rooms model (2026-12-04).
--
-- The problem (Nathan, 2026-12-04): the old join_party added anyone
-- who joined a party to EVERY unfinished campaign that party had,
-- including saved rooms. So doing something in one room (joining a
-- party) put you in other rooms you never joined. That is how Angela
-- ended up in "new test": the old shared party had put her in that
-- room on paper, and the split copied the paper membership.
--
-- The rooms rule: a party is the group in ONE room at a time. Joining
-- the party puts you in the party and in its CURRENT room only.
-- Saved rooms are rooms you never played in; you do not join them.
-- When the party starts a new room, create_party_campaign adds all
-- party members to that new room (the party moves together, by the
-- DM's choice). That part is unchanged.
--
-- What changed, vs phase4-parties.sql:
--   * The party row is locked (for update) on the first read, so
--     active_campaign_id is stable and the join serializes with a
--     leave or a start for the same party.
--   * The campaign insert no longer reads "all unfinished campaigns
--     of the party". It inserts into the party's current room only
--     (active_campaign_id), and only if that room is still
--     unfinished. The campaign row is locked before the insert
--     (party-then-campaign order, the same order join_campaign
--     uses), so a room completing at the same moment cannot race it.
--   * A party with no current room (between rooms) adds the joiner
--     to the party only. They join the room when the party starts
--     or returns to one.
--
-- Run as one chunk in the SQL editor. Expect "Success. No rows returned".
-- This replaces the phase4 version; the signature and grants are
-- unchanged, so the app needs no change. The app's Join Party button
-- (app.js joinParty) calls this function.

create or replace function public.join_party(p_party_id uuid, p_code text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
  v_is_public boolean;
  v_code text;
  v_allowed boolean;
  v_active_campaign uuid;
  v_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'join_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so active_campaign_id cannot change
  -- under us and a join racing a leave or a start serializes here.
  select name, is_public, join_code, active_campaign_id
    into v_name, v_is_public, v_code, v_active_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member of this party.';
  end if;
  if v_is_public then
    v_allowed := true;
  else
    v_allowed := v_code is not null
      and p_code is not null
      and btrim(p_code) = btrim(v_code);
  end if;
  if not v_allowed then
    raise exception 'Wrong join code.';
  end if;
  insert into public.party_members (party_id, user_id, role)
  values (p_party_id, auth.uid(), 'player')
  on conflict (party_id, user_id) do nothing;
  -- Current room only. A party with no current room adds the joiner
  -- to the party only; saved rooms are never joined.
  if v_active_campaign is not null then
    select completed_at into v_completed
    from public.campaigns where id = v_active_campaign for update;
    if found and v_completed is null then
      insert into public.campaign_members (campaign_id, user_id, role)
      values (v_active_campaign, auth.uid(), 'player')
      on conflict (campaign_id, user_id) do nothing;
    end if;
  end if;
  return v_name;
end;
$$;

revoke execute on function public.join_party(uuid, text) from public, anon;
grant execute on function public.join_party(uuid, text) to authenticated;

-- Verification (read-only; run after, stop if it does not match):
--
--   select pg_get_functiondef(oid) from pg_proc where proname = 'join_party';
--   Expect the campaign insert to read "values (v_active_campaign,
--   auth.uid(), 'player')" and the old line "where c.party_id =
--   p_party_id and c.completed_at is null" to be gone.
