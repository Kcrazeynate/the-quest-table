CREATE OR REPLACE FUNCTION public.spend_spell_slot(p_character_id uuid, p_level integer, p_total integer, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_used integer;
  v_new_used integer;
  v_new_slots jsonb;
  v_stored_used integer;
  v_new_rev integer;
  v_change_id uuid;
  v_ord text;
  v_server_total integer;
begin
  if p_level is null or p_total is null then
    raise exception 'slot level and total are required';
  end if;
  if p_level < 1 or p_level > 9 then
    raise exception 'invalid slot level';
  end if;
  if p_total < 0 then
    raise exception 'invalid slot total';
  end if;
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, slots_used, class, level
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- The client-supplied total is not trusted: derive the total from
  -- the character's class and level on the server and require the
  -- client to agree, so an inflated total cannot bypass the
  -- "no slots left" check.
  v_server_total := public.spell_slot_total(v_char.class, v_char.level, p_level);
  if v_server_total is null then
    raise exception 'this character has no slots at this level';
  end if;
  if p_total is distinct from v_server_total then
    raise exception 'slot total does not match the character';
  end if;

  v_used := coalesce((v_char.slots_used->>p_level::text)::integer, 0);
  if v_used < 0 then
    raise exception 'corrupt slot count';
  end if;
  if v_used >= v_server_total then
    raise exception 'no slots left at this level';
  end if;
  v_new_used := v_used + 1;

  perform set_config('app.slot_change', '1', true);
  update public.characters set
    slots_used = jsonb_set(
      coalesce(slots_used, '{}'::jsonb),
      array[p_level::text],
      to_jsonb(v_new_used),
      true
    ),
    updated_at = now()
    where id = p_character_id
    returning slots_used, revision into v_new_slots, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it.
  if not found then
    raise exception 'character update did not apply';
  end if;
  -- Return and log the stored count, not the calculated one: the
  -- stored count must be exactly the prior count plus one.
  v_stored_used := coalesce((v_new_slots->>p_level::text)::integer, 0);
  if v_stored_used <> v_new_used then
    raise exception 'slot count mismatch';
  end if;
  perform set_config('app.slot_change', '', true);

  v_ord := case p_level when 1 then 'st' when 2 then 'nd' when 3 then 'rd' else 'th' end;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'slot',
      'Cast ' || p_spell || ' (' || p_level::text || v_ord || '-level slot)',
      p_level, 'cast',
      jsonb_build_object('level', p_level, 'spell', p_spell, 'from', v_used, 'to', v_stored_used, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev, 'used', v_stored_used);
end;
$function$

