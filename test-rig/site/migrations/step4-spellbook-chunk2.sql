-- Step 4 (v222) chunk 2: the spellbook RPCs and the redefined
-- functions. Addresses the external review of the first draft:
-- (1) equip_spell now validates the operation in the DB (the new
-- list must be exactly the old list with this one spell added or
-- removed, the spell must be in the spellbook, and it must land in
-- its spellbook level group); (2) the undo data stores the original
-- nullable spells value, so a NULL restores NULL; (3) the slot flag
-- is now separate (app.slot_change permits only slots_used; the
-- general app.character_change flag no longer does), so the spend
-- RPC is the only way an owner can change slots_used; (4) this
-- chunk defines log_cantrip_cast as well, so it is self-contained,
-- and the revision-bump trigger is BEFORE UPDATE, so RETURNING
-- carries the bumped revision. Run chunk 1 first, then this chunk.
-- Expected: Success.
begin;

-- Helpers for the spellbook validation below. spell_names returns
-- the distinct spell names in a grouped spell text, sorted, so two
-- lists can be compared as sets. spell_level returns the level of
-- the group a spell sits in (0 for cantrips), or NULL when the spell
-- is not in the text or its group has no recognised level.
create or replace function public.spell_names(p_text text)
returns text[]
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_names text[] := '{}';
  v_line text;
  v_rest text;
  v_part text;
  v_idx integer;
begin
  if p_text is null or btrim(p_text) = '' then
    return v_names;
  end if;
  foreach v_line in array string_to_array(p_text, E'\n') loop
    v_idx := position(':' in v_line);
    if v_idx > 0 then
      v_rest := btrim(substr(v_line, v_idx + 1));
    else
      v_rest := btrim(v_line);
    end if;
    if v_rest <> '' then
      foreach v_part in array string_to_array(v_rest, ',') loop
        v_part := btrim(v_part);
        if v_part <> '' and not (v_part = any(v_names)) then
          v_names := array_append(v_names, v_part);
        end if;
      end loop;
    end if;
  end loop;
  select array_agg(x order by x) into v_names from unnest(v_names) as x;
  return coalesce(v_names, '{}');
end;
$$;

create or replace function public.spell_level(p_text text, p_spell text)
returns integer
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_line text;
  v_label text;
  v_rest text;
  v_part text;
  v_idx integer;
  v_l text;
  v_m text[];
begin
  if p_text is null or p_spell is null or btrim(p_text) = '' then
    return null;
  end if;
  foreach v_line in array string_to_array(p_text, E'\n') loop
    v_idx := position(':' in v_line);
    if v_idx > 0 then
      v_label := btrim(substr(v_line, 1, v_idx - 1));
      v_rest := btrim(substr(v_line, v_idx + 1));
      foreach v_part in array string_to_array(v_rest, ',') loop
        if btrim(v_part) = p_spell then
          v_l := lower(v_label);
          if v_l in ('cantrip', 'cantrips') then
            return 0;
          end if;
          v_m := regexp_match(v_l, '^([0-9]+)(st|nd|rd|th)?(\s+level)?$');
          if v_m is not null then
            return v_m[1]::integer;
          end if;
          return null;
        end if;
      end loop;
    end if;
  end loop;
  return null;
end;
$$;

-- Equip or unequip a spell, atomically. The app passes the whole
-- new spells text, but the DB does not trust it: it validates that
-- the new list is exactly the old list with this one spell added or
-- removed (set comparison, so an arbitrary replacement labelled as an
-- equip is rejected), that an equipped spell is in the spellbook,
-- and that it lands in the same level group it sits in in the book
-- (so a 1st-level spell cannot be filed as a cantrip and dodge the
-- prepared count). The prepared limit itself stays a UI rule in v1.
-- The row is locked, the caller must be the owner or DM, the
-- revision must match, and the log carries DB-generated undo data:
-- the exact spells text before/after, with NULL preserved (a NULL
-- spells_from restores NULL, not an empty string).
create or replace function public.equip_spell(
  p_character_id uuid,
  p_spell text,
  p_equip boolean,
  p_new_spells text,
  p_expected_revision integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_char record;
  v_campaign uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_old_names text[];
  v_new_names text[];
  v_book_names text[];
  v_book_level integer;
  v_new_level integer;
  v_name text;
  v_new_spells text;
  v_new_rev integer;
  v_change_id uuid;
  v_detail text;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;
  if p_equip is null then
    raise exception 'equip flag is required';
  end if;
  if p_new_spells is null then
    raise exception 'new spells text is required';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;

  select id, campaign_id, user_id, spells, spellbook, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  -- Owner-or-DM, like item Use. Fail closed: a NULL anywhere is
  -- not TRUE, so the request is denied.
  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- Stale write: the character must still be at the revision the app
  -- read. Two clients preparing a new list from the same old text
  -- cannot overwrite each other; the second reloads and retries.
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;

  -- Validate the operation against the locked row.
  v_old_names := public.spell_names(v_char.spells);
  v_new_names := public.spell_names(p_new_spells);
  v_book_names := public.spell_names(v_char.spellbook);
  -- Complete grouping check: every spell except the one being
  -- equipped or unequipped must stay in the same level group it
  -- was in (an unrecognised group counts as NULL and must stay
  -- NULL). A set comparison alone would miss moving a spell
  -- between levels to dodge the prepared count.
  foreach v_name in array v_old_names loop
    if v_name <> p_spell then
      if public.spell_level(v_char.spells, v_name) is distinct from public.spell_level(p_new_spells, v_name) then
        raise exception 'spells must stay in their original level groups';
      end if;
    end if;
  end loop;
  if p_equip then
    if p_spell = any(v_old_names) then
      raise exception 'spell is already equipped';
    end if;
    if not (p_spell = any(v_book_names)) then
      raise exception 'spell is not in the spellbook';
    end if;
    if cardinality(v_new_names) <> cardinality(v_old_names) + 1 then
      raise exception 'new spells list must add exactly one spell';
    end if;
    if not (v_new_names @> v_old_names) then
      raise exception 'new spells list must keep every equipped spell';
    end if;
    if not (p_spell = any(v_new_names)) then
      raise exception 'new spells list does not contain the spell';
    end if;
    v_book_level := public.spell_level(v_char.spellbook, p_spell);
    v_new_level := public.spell_level(p_new_spells, p_spell);
    -- The book level must be a recognised level: if the spellbook
    -- group cannot be recognised, the level check would be skipped
    -- and the spell could be filed anywhere, so reject it.
    if v_book_level is null then
      raise exception 'spell is not in a recognised level group in the spellbook';
    end if;
    if v_new_level is distinct from v_book_level then
      raise exception 'spell must be equipped at its spellbook level';
    end if;
  else
    if not (p_spell = any(v_old_names)) then
      raise exception 'spell is not equipped';
    end if;
    if cardinality(v_new_names) <> cardinality(v_old_names) - 1 then
      raise exception 'new spells list must remove exactly one spell';
    end if;
    if not (v_old_names @> v_new_names) then
      raise exception 'new spells list must keep every other equipped spell';
    end if;
    if p_spell = any(v_new_names) then
      raise exception 'new spells list still contains the spell';
    end if;
  end if;

  perform set_config('app.character_change', '1', true);
  update public.characters set
    spells = p_new_spells,
    updated_at = now()
    where id = p_character_id
    returning spells, revision into v_new_spells, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it. The bump
  -- trigger is BEFORE UPDATE, so RETURNING already carries the
  -- bumped revision; the logged revision is never stale.
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.character_change', '', true);

  v_detail := case when p_equip then 'Equipped ' || p_spell else 'Unequipped ' || p_spell end;
  insert into public.character_changes
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'spell', v_detail, null, 'app',
      jsonb_build_object('spell', p_spell, 'spells_from', v_char.spells, 'spells_to', v_new_spells, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$$;

revoke execute on function public.equip_spell(uuid, text, boolean, text, integer) from public, anon;
grant execute on function public.equip_spell(uuid, text, boolean, text, integer) to authenticated;

-- Log a ritual cast. Mirrors log_cantrip_cast: the signature is
-- deliberately narrow (only a character id and a spell name). Kind,
-- detail, source, and metadata are derived on the server, and the
-- entry records the character's current revision so the move rule
-- applies to it like any other entry. No character state changes
-- (a ritual spends no slot), so the undo only marks it undone.
create or replace function public.log_ritual_cast(
  p_character_id uuid,
  p_spell text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_char record;
  v_campaign uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  select id, campaign_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'ritual',
      'Cast ' || p_spell || ' as a ritual',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$$;

revoke execute on function public.log_ritual_cast(uuid, text) from public, anon;
grant execute on function public.log_ritual_cast(uuid, text) to authenticated;

-- log_cantrip_cast (step-3 definition, repeated here so this
-- chunk is self-contained):
create or replace function public.log_cantrip_cast(
  p_character_id uuid,
  p_spell text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_char record;
  v_campaign uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  select id, campaign_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'cantrip',
      'Cast ' || p_spell || ' (cantrip)',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$$;

revoke execute on function public.log_cantrip_cast(uuid, text) from public, anon;
grant execute on function public.log_cantrip_cast(uuid, text) to authenticated;

-- Trusted slot totals, ported from the app's slotTotals
-- (FULL_CASTER_SLOTS, HALF_CASTER_SLOTS, warlockPactSlots). Returns
-- the total slots a character of the given class and level has at the
-- given slot level, or NULL when the class has no slots there.
-- spend_spell_slot validates the client-supplied total against this.
create or replace function public.spell_slot_total(p_class text, p_level integer, p_slot_level integer)
returns integer
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_key text := lower(btrim(coalesce(p_class, '')));
  v_lvl integer := least(greatest(coalesce(p_level, 1), 1), 20);
  v_full integer[][] := array[
    array[2,0,0,0,0,0,0,0,0], array[3,0,0,0,0,0,0,0,0],
    array[4,2,0,0,0,0,0,0,0], array[4,3,0,0,0,0,0,0,0],
    array[4,3,2,0,0,0,0,0,0], array[4,3,3,0,0,0,0,0,0],
    array[4,3,3,1,0,0,0,0,0], array[4,3,3,2,0,0,0,0,0],
    array[4,3,3,3,1,0,0,0,0], array[4,3,3,3,2,0,0,0,0],
    array[4,3,3,3,2,1,0,0,0], array[4,3,3,3,2,1,0,0,0],
    array[4,3,3,3,2,1,1,0,0], array[4,3,3,3,2,1,1,0,0],
    array[4,3,3,3,2,1,1,1,0], array[4,3,3,3,2,1,1,1,0],
    array[4,3,3,3,2,1,1,1,1], array[4,3,3,3,3,1,1,1,1],
    array[4,3,3,3,3,2,1,1,1], array[4,3,3,3,3,2,2,1,1]
  ];
  v_half integer[][] := array[
    array[0,0,0,0,0], array[2,0,0,0,0], array[3,0,0,0,0],
    array[3,0,0,0,0], array[4,2,0,0,0], array[4,2,0,0,0],
    array[4,3,0,0,0], array[4,3,0,0,0], array[4,3,2,0,0],
    array[4,3,2,0,0], array[4,3,3,0,0], array[4,3,3,0,0],
    array[4,3,3,1,0], array[4,3,3,1,0], array[4,3,3,2,0],
    array[4,3,3,2,0], array[4,3,3,3,1], array[4,3,3,3,1],
    array[4,3,3,3,2], array[4,3,3,3,2]
  ];
  v_pact_level integer;
  v_pact_count integer;
  v_total integer;
begin
  if p_slot_level is null or p_slot_level < 1 or p_slot_level > 9 then
    return null;
  end if;
  if v_key = 'warlock' then
    v_pact_level := case when v_lvl < 3 then 1 when v_lvl < 5 then 2 when v_lvl < 7 then 3 when v_lvl < 9 then 4 else 5 end;
    v_pact_count := case when v_lvl < 2 then 1 when v_lvl < 11 then 2 when v_lvl < 17 then 3 else 4 end;
    if p_slot_level = v_pact_level then
      return v_pact_count;
    end if;
    return null;
  end if;
  if v_key in ('bard', 'cleric', 'druid', 'sorcerer', 'wizard') then
    v_total := v_full[v_lvl][p_slot_level];
    return case when v_total > 0 then v_total else null end;
  end if;
  if v_key in ('paladin', 'ranger') then
    v_total := v_half[v_lvl][p_slot_level];
    return case when v_total > 0 then v_total else null end;
  end if;
  return null;
end;
$$;

-- spend_spell_slot (step-3 definition, flag changed to the narrow
-- slot flag):
create or replace function public.spend_spell_slot(
  p_character_id uuid,
  p_level integer,
  p_total integer,
  p_spell text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_char record;
  v_campaign uuid;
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

  select id, campaign_id, user_id, slots_used, class, level
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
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
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'slot',
      'Cast ' || p_spell || ' (' || p_level::text || v_ord || '-level slot)',
      p_level, 'cast',
      jsonb_build_object('level', p_level, 'spell', p_spell, 'from', v_used, 'to', v_stored_used, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev, 'used', v_stored_used);
end;
$$;

revoke execute on function public.spend_spell_slot(uuid, integer, integer, text) from public, anon;
grant execute on function public.spend_spell_slot(uuid, integer, integer, text) to authenticated;

-- Undo one log entry, atomically: the reversal and the undone flag
-- change together, under row locks, so two undo requests for the same
-- entry cannot both change the character (the second sees undone and
-- is rejected). Rejects an entry whose character is currently in a
-- different campaign, and a stale reversal: the revision guard catches

-- undo_character_change, redefined for 'spell' and 'ritual' and
-- for the per-kind flag:
create or replace function public.undo_character_change(p_change_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_character_id uuid;
  v_ch record;
  v_char record;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_level text;
  v_used integer;
  v_new_rev integer;
  v_flag text;
begin
  -- Learn the character without locking the log, lock the character,
  -- then lock and re-read the log before checking anything about it.
  select character_id into v_character_id
    from public.character_changes where id = p_change_id;
  if not found then
    raise exception 'change not found';
  end if;

  select * into v_char
    from public.characters where id = v_character_id for update;
  if not found then
    raise exception 'character not found';
  end if;

  select * into v_ch
    from public.character_changes where id = p_change_id for update;
  if not found then
    raise exception 'change not found';
  end if;
  if v_ch.undone then
    raise exception 'already undone';
  end if;

  if v_char.campaign_id is distinct from v_ch.campaign_id then
    raise exception 'character has moved campaign; this entry can no longer be undone';
  end if;

  v_member := public.is_campaign_member(v_ch.campaign_id);
  v_dm := public.is_campaign_dm(v_ch.campaign_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  if v_ch.kind in ('hp', 'temp_hp', 'xp', 'gold', 'level') then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and v_dm));
  elsif v_ch.kind in ('item', 'slot', 'cantrip', 'spell', 'ritual') then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and (v_dm or v_owner)));
  else
    raise exception 'unknown kind: %', v_ch.kind;
  end if;
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  if v_ch.kind = 'hp' then
    if not (v_ch.meta ? 'hp_from' and v_ch.meta ? 'hp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    if (v_ch.meta ? 'temp_hp_to') <> (v_ch.meta ? 'temp_hp_from') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'temp_hp' then
    if not (v_ch.meta ? 'temp_hp_from' and v_ch.meta ? 'temp_hp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'xp' then
    if not (v_ch.meta ? 'xp_from' and v_ch.meta ? 'xp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'gold' then
    if not (v_ch.meta ? 'gold_from' and v_ch.meta ? 'gold_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'level' then
    if not (v_ch.meta ? 'level_from' and v_ch.meta ? 'level_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'item' then
    if not (v_ch.meta ? 'inventory_from' and v_ch.meta ? 'inventory_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'slot' then
    if not (v_ch.meta ? 'level' and v_ch.meta ? 'from' and v_ch.meta ? 'to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    if jsonb_typeof(v_ch.meta->'level') <> 'number'
      or (v_ch.meta->>'level')::integer < 1
      or (v_ch.meta->>'level')::integer > 9 then
      raise exception 'malformed undo data';
    end if;
    if jsonb_typeof(v_ch.meta->'from') <> 'number'
      or jsonb_typeof(v_ch.meta->'to') <> 'number'
      or (v_ch.meta->>'from')::integer < 0
      or (v_ch.meta->>'to')::integer < 0
      or (v_ch.meta->>'to')::integer <> (v_ch.meta->>'from')::integer + 1 then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'cantrip' then
    if not (v_ch.meta ? 'spell' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    -- A cantrip changed no character state, so there is nothing to
    -- check or restore beyond the revision below.
  elsif v_ch.kind = 'spell' then
    if not (v_ch.meta ? 'spells_from' and v_ch.meta ? 'spells_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'ritual' then
    if not (v_ch.meta ? 'spell' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    -- A ritual changed no character state (no slot spent), so there
    -- is nothing to check or restore beyond the revision below.
  end if;

  -- Every entry records the revision it was made at. A cantrip records
  -- the current revision, so the same rule covers it: a move away and
  -- back, or any other change since, rejects the undo.
  if (v_ch.meta->>'revision')::integer is distinct from v_char.revision then
    raise exception 'stale: this character has changed since';
  end if;

  -- The slot kind changes slots_used, so it sets the narrow slot
  -- flag; every other kind sets the general character flag.
  v_flag := case when v_ch.kind = 'slot' then 'app.slot_change' else 'app.character_change' end;
  perform set_config(v_flag, '1', true);
  case v_ch.kind
    when 'hp' then
      if v_char.hp is distinct from (v_ch.meta->>'hp_to')::integer then
        raise exception 'stale: HP has changed since';
      end if;
      if v_ch.meta ? 'temp_hp_to'
        and v_char.temp_hp is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      update public.characters set
        hp = (v_ch.meta->>'hp_from')::integer,
        temp_hp = case
          when v_ch.meta ? 'temp_hp_from' then (v_ch.meta->>'temp_hp_from')::integer
          else temp_hp end,
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'temp_hp' then
      if v_char.temp_hp is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      update public.characters set
        temp_hp = (v_ch.meta->>'temp_hp_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'xp' then
      if v_char.xp is distinct from (v_ch.meta->>'xp_to')::integer then
        raise exception 'stale: XP has changed since';
      end if;
      update public.characters set
        xp = (v_ch.meta->>'xp_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'gold' then
      if v_char.gold is distinct from (v_ch.meta->>'gold_to')::integer then
        raise exception 'stale: gold has changed since';
      end if;
      update public.characters set
        gold = (v_ch.meta->>'gold_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'level' then
      if v_char.level is distinct from (v_ch.meta->>'level_to')::integer then
        raise exception 'stale: level has changed since';
      end if;
      update public.characters set
        level = (v_ch.meta->>'level_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'slot' then
      v_level := v_ch.meta->>'level';
      v_used := coalesce((v_char.slots_used->>v_level)::integer, 0);
      if v_used is distinct from (v_ch.meta->>'to')::integer then
        raise exception 'stale: slots have changed since';
      end if;
      update public.characters set
        slots_used = jsonb_set(
          coalesce(slots_used, '{}'::jsonb),
          array[v_level],
          to_jsonb((v_ch.meta->>'from')::integer),
          true
        ),
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'item' then
      if v_char.inventory is distinct from (v_ch.meta->>'inventory_to') then
        raise exception 'stale: inventory has changed since';
      end if;
      update public.characters set
        inventory = v_ch.meta->>'inventory_from', updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'cantrip' then
      -- No character state to restore; the entry is only marked undone.
      null;
    when 'spell' then
      if v_char.spells is distinct from (v_ch.meta->>'spells_to') then
        raise exception 'stale: spells have changed since';
      end if;
      update public.characters set
        spells = v_ch.meta->>'spells_from', updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'ritual' then
      -- No character state to restore; the entry is only marked undone.
      null;
  end case;
  perform set_config(v_flag, '', true);

  select revision into v_new_rev from public.characters where id = v_char.id;
  update public.character_changes set undone = true where id = p_change_id;
  return jsonb_build_object('undone', true, 'revision', v_new_rev);
end;
$$;

revoke execute on function public.undo_character_change(uuid) from public, anon;
grant execute on function public.undo_character_change(uuid) to authenticated;

-- Log a cantrip cast. The signature is deliberately narrow: only a
-- character id and a spell name. Kind, detail, source, and metadata
-- are derived on the server, and the entry records the character's
-- current revision so the move rule applies to it like any other

commit;
