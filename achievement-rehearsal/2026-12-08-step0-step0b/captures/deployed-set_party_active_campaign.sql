CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_party uuid;
  v_new_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  -- Party lock first (the one lock order), then every authority and
  -- destination check under the lock: a DM handoff or story change
  -- while waiting must not let a stale switch through. Earlier draft
  -- checked DM only before the lock; that fix had not landed.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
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
  -- An 'end' confirmation must name the story it expected to end,
  -- same stale-check shape as create_party_campaign, so an old
  -- confirmation cannot end a newer story. The argument is required
  -- for 'end': omitting it (nil UUID default) is an error, not a
  -- skip; explicit NULL means the confirmation expected no active
  -- story. Phase B already blocks old writers, so no exception.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_old_action = 'end'
     and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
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
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_campaign_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$

