-- set_party_active_campaign: bring the party into the room it returns to
-- (2026-12-04, from the Copilot review of the join_party rescope).
--
-- The gap: the function only flipped parties.active_campaign_id to the
-- saved room. It never added party members to that room. A member who
-- joined while the party had no current room is in the party but in no
-- room; when the party returns to a saved room, that member would be
-- left out of the room the party is now in, even though the party is
-- supposed to move together. (Starting a NEW room does not have this
-- gap: create_party_campaign already adds every party member to it.)
--
-- The fix: after the flip, insert every current party member into the
-- room (DM as 'owner', the rest as 'player'), the same insert
-- create_party_campaign does for a new room. Existing memberships are
-- kept (on conflict do nothing), so nobody's role in a room they
-- already played in changes. The party row is already locked at the
-- top of this function, so the insert serializes with a concurrent
-- join or leave for the same party. The insert fires the
-- campaign_members_sync_players AFTER INSERT trigger, the same as a
-- new-room start does. It does not fire block_last_owner_leave
-- (DELETE only).
--
-- Nothing else in this function changes. Signature and grants are
-- unchanged, so the app needs no change.
--
-- Run as one chunk in the SQL editor. Expect "Success. No rows returned".

create or replace function public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_party uuid;
  v_new_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  select party_id, completed_at into v_new_party, v_new_completed
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_new_party is distinct from p_party_id then
    raise exception 'That campaign is not in this party.';
  end if;
  if v_new_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null and v_old_campaign is distinct from p_campaign_id then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  update public.parties set active_campaign_id = p_campaign_id where id = p_party_id;
  -- Bring the party into the room it is now in. A member who joined
  -- while the party had no current room is in the party but in no
  -- room; without this they would stay out of the saved room.
  insert into public.campaign_members (campaign_id, user_id, role)
  select p_campaign_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$;

revoke execute on function public.set_party_active_campaign(uuid, uuid, text) from public, anon;
grant execute on function public.set_party_active_campaign(uuid, uuid, text) to authenticated;

-- Verification (read-only; run after, stop if it does not match):
--
--   select pg_get_functiondef(oid) from pg_proc
--   where proname = 'set_party_active_campaign';
--   Expect the body to contain "insert into public.campaign_members"
--   right after "update public.parties set active_campaign_id".
