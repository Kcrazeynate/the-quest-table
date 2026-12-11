CREATE OR REPLACE FUNCTION public.trg_achievement_heal()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from integer;
  v_to integer;
  v_actor uuid;
  v_target record;
begin
  if new.kind <> 'hp' then
    return new;
  end if;
  if coalesce(new.undone, false) then
    return new;
  end if;
  if coalesce(new.source, '') = 'battle' then
    return new;
  end if;
  v_from := public.achievement_safe_int(new.meta, 'hp_from');
  v_to := public.achievement_safe_int(new.meta, 'hp_to');
  if v_from is null or v_to is null or v_to <= v_from then
    return new;
  end if;
  v_actor := auth.uid();
  if v_actor is null then
    return new;
  end if;
  select user_id, player into v_target
    from public.characters where id = new.character_id;
  if not found or v_target.user_id is null then
    return new;
  end if;
  if left(coalesce(v_target.player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_actor, 'heal',
    new.campaign_id, null, new.character_id,
    jsonb_build_object(
      'target_character_id', new.character_id,
      'target_was_down', (v_from = 0),
      'hp_before', v_from,
      'hp_after', v_to),
    'heal:' || new.id::text);
  return new;
end;
$function$
