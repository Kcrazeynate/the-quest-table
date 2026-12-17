-- Phase 5, step 2 — chunk 4 of 4. Run after chunk 3.
-- transfer_party_dm takes the same party lock, so a DM handover
-- serializes with starts instead of racing them.
-- Expected: Success. No rows returned.
-- Chunk 4: transfer_party_dm takes the same party lock, so a DM
-- handover serializes with starts instead of racing them. The
-- signature is unchanged, so existing grants persist.
begin;

create or replace function public.transfer_party_dm(p_party_id uuid, p_new_dm_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_count integer;
  v_party uuid;
begin
  if auth.uid() is null then
    raise exception 'transfer_party_dm requires a signed-in user.';
  end if;
  -- Lock the party row first, the same lock create_party_campaign
  -- takes, so a handover and a start serialize instead of racing.
  select id into v_party from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can hand over the DM role.';
  end if;
  if p_new_dm_id = auth.uid() then
    raise exception 'You are already the DM.';
  end if;
  if not exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = p_new_dm_id
  ) then
    raise exception 'That player is not in this party.';
  end if;
  -- Being DM is a privilege: only a paying subscriber (or a
  -- Founders Pass holder) can be DM of a party with more than two
  -- people. A party of two or fewer is the free tier, so anyone
  -- can be DM there. can_be_dm is a stub until the subscription
  -- system is built; it returns true for everyone for now.
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_member_count > 2 and not public.can_be_dm(p_new_dm_id) then
    raise exception 'Only a paying subscriber can be the DM of a party with more than two players.';
  end if;
  -- Votes against the new DM go: the DM cannot be voted on.
  delete from public.party_kick_votes
  where party_id = p_party_id and target_user_id = p_new_dm_id;
  update public.party_members set role = 'player'
  where party_id = p_party_id and user_id = auth.uid();
  update public.party_members set role = 'dm'
  where party_id = p_party_id and user_id = p_new_dm_id;
  update public.campaigns set owner_id = p_new_dm_id
  where party_id = p_party_id and owner_id = auth.uid() and completed_at is null;
  update public.campaign_members set role = 'player'
  where user_id = auth.uid()
    and role = 'owner'
    and campaign_id in (select id from public.campaigns where party_id = p_party_id and completed_at is null);
  update public.campaign_members set role = 'owner'
  where user_id = p_new_dm_id
    and campaign_id in (select id from public.campaigns where party_id = p_party_id and completed_at is null);
  return true;
end;
$$;

commit;
-- Verify (run after chunk 4):
-- select id, name, starter_id from public.campaigns where starter_id is not null;
-- Expected: one row, the couples campaign, starter_id 'frozen-sick'.
-- select * from public.starter_ratings; -- Expected: no rows yet.
-- select count(*) from public.starters; -- Expected: 13.
-- select proname, pg_get_function_arguments(oid) from pg_proc where proname = 'create_party_campaign';
-- Expected: one row, (p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL, p_expected_active_id uuid DEFAULT NULL).
--
-- App checks after the build (through Supabase, not just the SQL
-- editor): the existing 3-arg create_party_campaign call and the new
-- 5-arg call; a hosting DM and a regular player on a qualifying
-- campaign can both rate; a player who has not qualified cannot; a
-- second rating for the same starter updates the first instead of
-- adding one; editing someone else's rating fails; two overlapping
-- starts from the same party state create only one campaign.
