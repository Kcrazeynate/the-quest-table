-- Fix: leave_party, DM-last-member path (fix-batch item 34)
--
-- The bug: when the DM is the last member of a party, leave_party
-- deletes the party row. campaigns.party_id is
-- "references public.parties(id) on delete set null", so the delete
-- nulls the party_id of every campaign in that party, and the
-- campaigns_block_direct_state_change trigger blocks the update with
-- "Campaign completion and party assignment change only through the
-- party tools." The RPC never set the app.campaign_state_change flag
-- first, so the trigger saw a direct change.
--
-- The fix: set the flag before the party delete and clear it right
-- after, the same pattern set_campaign_complete uses in
-- phase4-parties.sql, and the same pattern leave_party already uses
-- for app.character_move in its non-DM path. Nothing else changes in
-- the DM path: the two-member path still says "Transfer the DM role
-- first", and the DM still stays owner of the campaigns, which become
-- standalone (party_id null) with their characters untouched.
--
-- Also folded in (Nathan, 2026-12-01 ~12:23 PT, from the security
-- review of this fix): the non-DM path's vault update now also sets
-- status = 'approved' and join_mode = null. A vault character has no
-- campaign and no DM to approve it, so it keeps the default
-- 'approved' status (phase2 force_character_pending); leaving a
-- 'pending' character 'pending' in the vault broke that rule. Both
-- columns are in the sanctioned-move list, so the trigger allows the
-- change. player is NOT cleared: the original schema has player text
-- not null and no migration ever dropped it, so setting it to null
-- would fail; it needs no clearing, since bring_vault_character
-- assigns a fresh slot when the character is brought back in.
--
-- Run: paste this whole file into the Supabase SQL editor and run it
-- as one chunk. Expect "Success. No rows returned". Then retry Leave
-- party on the campaign card; the party disbands and the campaign
-- goes standalone.

create or replace function public.leave_party(p_party_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
  v_member_count integer;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  select role into v_role
  from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this party.';
  end if;
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_role = 'dm' and v_member_count > 1 then
    raise exception 'Transfer the DM role first. The party needs a DM.';
  end if;
  if v_role = 'dm' then
    delete from public.party_members
    where party_id = p_party_id and user_id = auth.uid();
    -- Deleting the party nulls campaigns.party_id through the
    -- on delete set null foreign key. The state-change flag lets
    -- the campaigns trigger allow that null, same as
    -- set_campaign_complete does for its own update.
    perform set_config('app.campaign_state_change', '1', true);
    delete from public.parties where id = p_party_id;
    perform set_config('app.campaign_state_change', '', true);
    return true;
  end if;
  -- Characters in this party's campaigns go to the vault. The
  -- sanctioned-move flag lets the character triggers allow the
  -- campaign_id change, same as move_character. A vault character
  -- keeps the default 'approved' status with no join mode (there is
  -- no campaign and no DM to approve it); player keeps its old slot,
  -- a fresh one is assigned when the character is brought back in.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null,
      status = 'approved',
      join_mode = null,
      updated_at = now()
  where user_id = auth.uid()
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = auth.uid()
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  update public.campaign_players set left_at = now()
  where user_id = auth.uid()
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  -- Kick votes involving this player go too: votes against them,
  -- and votes they cast. Both are stale once they are out.
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = auth.uid() or voter_user_id = auth.uid());
  delete from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  return true;
end;
$$;

revoke execute on function public.leave_party(uuid) from public, anon;
grant execute on function public.leave_party(uuid) to authenticated;
