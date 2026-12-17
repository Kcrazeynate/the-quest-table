-- Production fix (Nathan's Go, 2026-12-11 ~16:10 PT): spell_slot_total
-- subclass fix, extracted verbatim from the level-up Stage 1 schema
-- (002-levelup-schema.sql) where it was rehearsed on the clone.
-- The live function compared the full class string exactly, so any
-- subclassed caster ("Bard (College of Lore)") got null slot totals
-- and spend_spell_slot refused. Fix: derive the key with
-- class_key_of(), exactly as the app does. Body otherwise verbatim.
-- ONLY these two functions are run here; the rest of Stage 1 stays
-- staged for the level-up ship.

create or replace function public.class_key_of(p_class text)
returns text
language plpgsql
immutable
set search_path to ''
as $function$
declare
  v text := btrim(regexp_replace(coalesce(p_class, ''), '\s*\([^)]*\)', '', 'g'));
  v_tokens text[];
begin
  if v = '' then
    return '';
  end if;
  v_tokens := string_to_array(v, ' ');
  return lower(v_tokens[array_upper(v_tokens, 1)]);
end;
$function$;

-- ----------------------------------------------------------------
-- spell_slot_total: settle the recon section 3 flag. The live
-- function lowercases the class string and compares it EXACTLY, so
-- "Bard (College of Lore)" matches nothing and returns null, which
-- makes spend_spell_slot raise "this character has no slots at this
-- level" for every subclassed caster. Fix: derive the key with
-- class_key_of(), exactly as the app does. Body otherwise verbatim.
-- ----------------------------------------------------------------
create or replace function public.spell_slot_total(p_class text, p_level integer, p_slot_level integer)
returns integer
language plpgsql
immutable
set search_path to ''
as $function$
declare
  v_key text := public.class_key_of(p_class);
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
$function$;
