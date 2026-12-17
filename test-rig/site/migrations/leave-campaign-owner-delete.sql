-- Leave a campaign: a character is never stuck in a campaign
-- (fix-batch item 34 follow-up, Nathan 2026-12-03).
--
-- Rule (Nathan, 2026-12-03): "Your character shouldn't be stuck
-- in a campaign, I should be able to take him out and the
-- campaign gets deleted." Refined the same day: "Unless there's
-- another player it can drop to." So when the owner leaves, the
-- campaign drops to another player if there is one (the
-- earliest-joined member becomes the owner); if the owner is the
-- only member, leaving takes their character out to the vault
-- and deletes the campaign. The old "You are the only owner.
-- Hand the campaign to someone else first." block is gone; the
-- owner is never stuck. A regular player leaving is unchanged:
-- their character goes to the vault and the campaign stays.
--
-- Verdict fixes (Nathan, pasted 2026-12-03, applied here):
-- (1) Revoke/grant added for leave_campaign (and join_campaign),
-- following the project pattern, so public/anon cannot execute.
-- (2) The campaign row is locked FOR UPDATE before the member
-- count, so a join landing in the same instant cannot be lost
-- when the sole owner deletes the campaign; join_campaign takes
-- the same lock, so the two paths serialize (the same race the
-- party fix closed). (3) The regular-leave path now resets the
-- vault character (status 'approved', join_mode null), the same
-- fix leave_party got: a 'pending' character no longer lands in
-- the vault as 'pending'. (4) If another member already has the
-- owner role, no one is promoted; the leaver just leaves and the
-- existing owner stays. The unreachable fallback branch is gone.
-- (5) The delete path vaults EVERY character in the campaign,
-- not just the leaver's, so no one's character is deleted by the
-- cascade (DM-created companions, kicked-player leftovers).
-- (6) block_last_owner_leave (a DELETE trigger on
-- campaign_members) would block the campaign delete, because the
-- cascade deletes the sole owner's membership row and the
-- trigger sees no other owner. It now allows the delete when the
-- sanctioned campaign-state-change flag is set, the same flag
-- the campaigns trigger uses; leave_campaign sets it around the
-- campaign delete. The campaigns trigger does not block
-- owner_id updates (it only guards completed_at, party_id,
-- starter_id), so the handoff write passes. There is no UPDATE
-- trigger on campaign_members, so promoting the new owner is
-- not blocked. No DELETE trigger exists on campaigns itself.
-- The story snapshot stays hidden after the delete: the author's
-- story list filters on source_story_id, not campaign_id, so
-- setting stories.campaign_id to null does not make a snapshot
-- reappear. The delete is destructive (messages, quests, logs,
-- maps, ratings, and past players' history cascade away); the
-- app confirm (v252) warns the sole owner the campaign will be
-- deleted before it runs. Known limitation: the automatic
-- handoff does not check whether the new owner can host (no
-- paid/host check exists yet; subscriptions are not built, so
-- there is nothing to check against). Revisit when
-- subscriptions land.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

-- (6) Let a sanctioned campaign delete pass the last-owner guard.
-- The trigger's job is to stop a campaign being orphaned (no
-- owner left). Deleting the campaign itself leaves no orphan, so
-- the flag allows it. Every other delete still needs another
-- owner present.
create or replace function public.block_last_owner_leave()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return OLD;
  end if;
  -- A sanctioned campaign-state change (leave_campaign deleting
  -- the campaign as the sole owner) sets this flag; the delete
  -- is allowed because no campaign remains to be orphaned.
  if current_setting('app.campaign_state_change', true) = '1' then
    return OLD;
  end if;
  if OLD.role = 'owner' and not exists (
    select 1 from public.campaign_members
    where campaign_id = OLD.campaign_id
      and role = 'owner'
      and user_id <> OLD.user_id
  ) then
    raise exception 'The last owner cannot leave the campaign; transfer ownership first.';
  end if;
  return OLD;
end;
$$;

create or replace function public.leave_campaign(p_campaign_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_party uuid;
  v_role text;
  v_member_count integer;
  v_other_owner uuid;
  v_new_owner uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_campaign requires a signed-in user.';
  end if;
  -- Lock the campaign row first, so a join landing in the same
  -- instant serializes against this leave instead of being lost
  -- when the sole owner deletes the campaign.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    raise exception 'That campaign is in a party. Leave the party instead.';
  end if;
  select role into v_role
  from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this campaign.';
  end if;
  -- A character is never stuck in a campaign. When the owner
  -- leaves, the campaign drops to another player if there is one
  -- (the earliest-joined member becomes the owner); if the owner
  -- is the only member, leaving takes their character out to the
  -- vault and deletes the campaign.
  if v_role = 'owner' then
    select count(*) into v_member_count
    from public.campaign_members
    where campaign_id = p_campaign_id;
    if v_member_count <= 1 then
      -- Sole member and owner: vault EVERY character in the
      -- campaign, then delete it. Characters are moved first
      -- because their foreign key cascades on campaign delete,
      -- which would delete them instead of vaulting them. The
      -- campaign-state-change flag lets the delete pass
      -- block_last_owner_leave (no campaign remains to orphan).
      perform set_config('app.character_move', '1', true);
      update public.characters
      set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
      where campaign_id = p_campaign_id;
      perform set_config('app.character_move', '', true);
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.campaigns where id = p_campaign_id;
      perform set_config('app.campaign_state_change', '', true);
      return true;
    end if;
    -- Other members remain. If one already has the owner role,
    -- nothing is promoted; the leaver just leaves and the
    -- existing owner stays. Otherwise drop ownership to the
    -- earliest-joined other member, then leave as normal. The
    -- campaign stays, under the new owner.
    select user_id into v_other_owner
    from public.campaign_members
    where campaign_id = p_campaign_id and role = 'owner' and user_id <> auth.uid()
    limit 1;
    if v_other_owner is null then
      select user_id into v_new_owner
      from public.campaign_members
      where campaign_id = p_campaign_id and user_id <> auth.uid()
      order by joined_at asc nulls last, user_id asc
      limit 1;
      if v_new_owner is not null then
        update public.campaign_members
        set role = 'owner'
        where campaign_id = p_campaign_id and user_id = v_new_owner;
        update public.campaigns
        set owner_id = v_new_owner
        where id = p_campaign_id;
      end if;
    end if;
  end if;
  -- Regular leave (and the owner-after-handoff path): the
  -- character goes to the vault as a clean vault character.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where user_id = auth.uid() and campaign_id = p_campaign_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  update public.campaign_players set left_at = now()
  where campaign_id = p_campaign_id and user_id = auth.uid();
  return true;
end;
$$;

-- Same row lock on the join path, so a join and a sole-owner
-- leave serialize instead of the join being lost to a delete.
-- Body is otherwise identical to the live join_campaign.
create or replace function public.join_campaign(p_campaign_id uuid, p_code text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_is_public boolean;
  v_code text;
  v_completed timestamptz;
  v_allowed boolean;
  v_inserted uuid;
begin
  if auth.uid() is null then
    raise exception 'join_campaign requires a signed-in user.';
  end if;
  select is_public, join_code, completed_at
    into v_is_public, v_code, v_completed
    from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_completed is not null then
    raise exception 'This campaign is finished.';
  end if;
  if exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member of this campaign.';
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
  insert into public.campaign_members (campaign_id, user_id, role)
  values (p_campaign_id, auth.uid(), 'player')
  on conflict (campaign_id, user_id) do nothing
  returning campaign_id into v_inserted;
  if v_inserted is null then
    raise exception 'Already a member of this campaign.';
  end if;
  return true;
end;
$$;

revoke execute on function public.leave_campaign(uuid) from public, anon;
grant execute on function public.leave_campaign(uuid) to authenticated;
revoke execute on function public.join_campaign(uuid, text) from public, anon;
grant execute on function public.join_campaign(uuid, text) to authenticated;
