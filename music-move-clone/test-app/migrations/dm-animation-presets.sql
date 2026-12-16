-- DM controls: built-in animation presets (2026-12-09, Nathan's request).
--
-- The DM panel's saved animations start empty for every DM ("No saved
-- animations yet"), but the animation system already has built-in
-- looks for the basic game moments: they fire automatically from
-- character_changes rows (damage, heal, downed, level up, XP, gold,
-- item, spell slot) and the sparkle celebration look ships with the
-- builder. Nathan: "The DM controls should have pre-programmed options
-- to do the ones that we already have set up for basic functions."
--
-- fire_dm_preset lets the campaign's DM fire one of those built-in
-- moments by hand, with the same Send to targeting as a saved
-- animation (whole table, or one character's player). The preset list
-- is a fixed whitelist HERE, server-side: the caller passes only a
-- key, and the words and effect are copied from this function, never
-- taken from the caller — the same rule fire_dm_animation follows
-- when it copies text/effect from the saved row.
--
-- v391 shipped without the turn flash (it has its own button,
-- reflash_dm_turn). Nathan's follow-up 2026-12-09 ~19:02 PT: "It's
-- missing the turn indicator." So 'turn' is a preset too: Re-flash
-- turn stays as is, and the preset lets the DM flash "Your turn!" by
-- hand at the whole table or at one chosen player, which the
-- re-flash button (tied to the current combatant) doesn't do.
--
-- The inserted dm_events row is kind 'custom' with animation_id null,
-- so the existing client playback (playDmEventRow, Realtime + poll)
-- plays it unchanged, targeted or table-wide.
--
-- Run on production 2026-12-09 via the Management API after Nathan
-- directed the feature; verified by read-back of the function body.
-- The 'turn' line was added and the function re-run on production the
-- same evening (Nathan's follow-up), again verified by read-back.

create or replace function public.fire_dm_preset(
  p_campaign_id uuid,
  p_preset_key text,
  p_target_character_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_text text;
  v_effect text;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  case p_preset_key
    when 'levelup' then v_text := 'Level up!';        v_effect := 'levelup';
    when 'treasure' then v_text := 'Treasure found!'; v_effect := 'gold';
    when 'item'    then v_text := 'Item found!';      v_effect := 'item';
    when 'xp'      then v_text := 'XP gained!';       v_effect := 'xp';
    when 'heal'    then v_text := 'Healed!';          v_effect := 'heal';
    when 'damage'  then v_text := 'Damage!';          v_effect := 'damage';
    when 'down'    then v_text := 'Down!';            v_effect := 'down';
    when 'slot'    then v_text := 'Spell slot used!'; v_effect := 'slot';
    when 'victory' then v_text := 'Victory!';         v_effect := 'sparkle';
    when 'turn'    then v_text := 'Your turn!';       v_effect := 'turn';
    else raise exception 'unknown preset';
  end case;
  if p_target_character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = p_target_character_id
        and party_id = (select party_id from public.campaigns where id = p_campaign_id)
    ) then
      raise exception 'target character not found in this campaign';
    end if;
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_text, v_effect, null, p_target_character_id, null, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$$;

revoke execute on function public.fire_dm_preset(uuid, text, uuid) from public, anon;
grant execute on function public.fire_dm_preset(uuid, text, uuid) to authenticated;
