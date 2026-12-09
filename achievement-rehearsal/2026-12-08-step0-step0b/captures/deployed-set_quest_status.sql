CREATE OR REPLACE FUNCTION public.set_quest_status(p_quest_id uuid, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_party uuid;
  v_locked_campaign uuid;
begin
  if auth.uid() is null then
    raise exception 'set_quest_status requires a signed-in user.';
  end if;
  if p_status not in ('Active', 'Done') then
    raise exception 'Quest status must be Active or Done.';
  end if;
  select campaign_id into v_campaign from public.quests where id = p_quest_id;
  if not found then
    raise exception 'Quest not found.';
  end if;
  select party_id into v_party from public.campaigns where id = v_campaign;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = v_campaign for update;
  select campaign_id into v_locked_campaign
    from public.quests where id = p_quest_id for update;
  if not found then
    raise exception 'Quest not found.';
  end if;
  if v_locked_campaign is distinct from v_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  if public.is_campaign_dm(v_campaign) is not true
     and public.is_admin() is not true then
    raise exception 'Only the DM can change quests.';
  end if;
  perform set_config('app.quest_write', '1', true);
  update public.quests set status = p_status where id = p_quest_id;
  perform set_config('app.quest_write', '', true);
  return true;
end;
$function$

