-- Party member-count race fix (fix-batch item 34 follow-up)
--
-- The bug: no FOR UPDATE lock exists in any party function.
-- leave_party reads the member count, then (DM last member) deletes
-- the party row. join_party inserts a new member without locking the
-- party row. If a join lands in the exact instant between the DM's
-- count read and the party delete, the new member's party_members
-- row is cascade-deleted with the party, silently losing them.
-- The lock only works if join_party takes the same lock too.
-- transfer_party_dm needs none: it changes the DM, not the count,
-- and either order leaves correctly.
--
-- The fix: both join_party and leave_party lock the parties row
-- with SELECT ... FOR UPDATE before touching membership, the same
-- pattern create_party_campaign already uses ("Lock the party row
-- first, so two double-clicks from the DM serialize here instead
-- of creating two campaigns"). Whichever call gets the lock first
-- completes; the other waits, then re-reads. If leave wins, the
-- party is gone and join raises 'Party not found.' If join wins,
-- the member is in, leave sees count 2 and raises 'Transfer the
-- DM role first.' No silent loss either way. Both functions lock
-- the parties row first and only then touch party_members, so
-- there is no lock-ordering deadlock.
--
-- join_party is re-created exactly as in phase4-parties.sql, with
-- only the parties select gaining FOR UPDATE. leave_party is
-- re-created exactly as in leave-party-dm-flag-fix.sql (the live
-- version: flag set/clear around the party delete, vault update
-- with status='approved' and join_mode=null), with only the lock
-- added at the top. Grants are re-applied.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

-- join_party: lock the party row before the membership checks.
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
begin
  if auth.uid() is null then
    raise exception 'join_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so a leave landing in this instant
  -- serializes here instead of deleting the party out from under
  -- this join. Same pattern as create_party_campaign.
  select name, is_public, join_code into v_name, v_is_public, v_code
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
  insert into public.campaign_members (campaign_id, user_id, role)
  select c.id, auth.uid(), 'player'
  from public.campaigns c
  where c.party_id = p_party_id and c.completed_at is null
  on conflict (campaign_id, user_id) do nothing;
  return v_name;
end;
$$;

revoke execute on function public.join_party(uuid, text) from public, anon;
grant execute on function public.join_party(uuid, text) to authenticated;

-- leave_party: lock the party row before the member count, so a
-- join cannot slip in between the count read and the party delete.
create or replace function public.leave_party(p_party_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
  v_member_count integer;
  v_party uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so a join landing in this instant
  -- serializes here instead of slipping in between the member
  -- count and the party delete (which would cascade-delete the
  -- new member). Same pattern as create_party_campaign.
  select id into v_party
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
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
