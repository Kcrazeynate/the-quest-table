-- ===========================================================================
-- Auto-animation completion — character_changes synthesis + Victory/Defeat
-- ===========================================================================
-- Status: CLONE-REHEARSED 2026-12-10 (project yenjnwgshqattyxbsnra; see
-- achievement-rehearsal/2026-12-10-auto-anim/REPORT.md). NOT YET RUN ON
-- PRODUCTION — Nathan's Go gates the production run.
--
-- Two gaps, both found in play 2026-12-10 (Dragon of Icespire Peak,
-- the mimic kill) and investigated the same evening:
--
-- ITEM 1 — Automatic character-change animations only fire off
-- character_changes INSERTs, and only the apply_character_change path
-- writes those rows. Changes applied by server-side writers (the
-- scene-end hook worker, the DM agent applying log effects over REST)
-- PATCH public.characters directly and wrote NO row, so the "+90 XP"
-- animation silently never played even though the sheets were right.
-- Fix B (chosen over writer-side rows: two of the writers are
-- prompt-following agents, and the hook's anon key cannot insert into
-- character_changes at all): an AFTER UPDATE trigger on characters
-- synthesises the missing row when a SERVER-SIDE write (auth.uid()
-- IS NULL — the same trust line block_character_stat_change already
-- draws) actually changes hp / xp / gold / level and no sanctioned
-- RPC flag is set in the transaction. Browser writes (editor saves
-- included) always carry a uid, so they can never synthesise.
--
-- Safety properties, all rehearsed:
--   * No double rows: apply_character_change / undo / the slot and
--     stabilize RPCs set transaction-local flags (app.character_change,
--     app.slot_change, app.stabilize_change) around their UPDATEs;
--     the trigger stands down whenever one is set.
--   * No heal events: the achievement heal trigger reads auth.uid()
--     of the INSERTING transaction and returns early when it is null;
--     a synthesised row is inserted inside the worker's null-uid
--     transaction, so it can never credit a DM heal. (True for both
--     the wave-2 heal trigger live on production and the healing
--     chunk's attribution-aware rewrite.)
--   * Rows are written only at the moment of a live change, never
--     backfilled: the Realtime animation path has no age check, so a
--     historical backfill would replay animations on every open
--     client. Do not backfill. Ever.
--   * Repair sessions (Nathan in the SQL editor) also synthesise —
--     rows carry source 'auto' so they are identifiable, and a
--     session can opt out with
--       select set_config('app.suppress_change_synth', '1', true);
--   * Synthesised rows mirror the RPC contract exactly (campaign =
--     the table's active campaign, party only when no campaign,
--     meta from/to + revision, amount = signed delta except level,
--     where amount is the NEW level), so they are undoable through
--     undo_character_change like any other row.
--   * Scope is the numeric kinds only. temp_hp has no animation
--     mapping; inventory line-diffing is deliberately out of v1, so
--     worker-applied item gains keep today's no-animation behaviour —
--     a documented miss, not a silent one.
--
-- ITEM 2 — Victory! (and Defeat!) fire themselves.
-- v391 built the presets as manual-only. Nathan 2026-12-10 ~19:30 PT:
-- Victory should fire automatically when the party wins, "Victory is
-- victory even if they run away", and a Defeat effect should exist.
-- Locked win/loss definitions (Nathan's amendment supersedes the
-- investigation's kill-keystone proposal):
--   VICTORY: the battle HAD at least one enemy-side combatant, and
--     reaches a state where NO enemy-side combatant stands (0 HP or
--     removed from the tracker — kills, flees, surrenders and
--     removals all count equally; NO kill is required) while at
--     least one party-side combatant stands.
--   DEFEAT: an enemy still stands and every party-side combatant is
--     at 0 HP (a wipe).
--   A tracker that never had enemies never fires either. A wipe
--   never fires Victory. First terminal state wins: one marker per
--   battle, shared by both results, so they can never both fire.
-- The acting DM's client evaluates the tracker snapshot on every
-- combatant load (battleTrackObserve) and calls
-- fire_battle_terminal_once; the RPC is DM-gated, re-verifies the
-- live combatant rows server-side, holds the dedupe marker on
-- battle_state, and inserts the same table-wide dm_events row the
-- manual preset produces. A manual Victory! fired for the same
-- battle first counts as already-celebrated (marker set, no second
-- event). The manual presets stay untouched and additive — and
-- 'defeat' joins fire_dm_preset's whitelist (text "Defeat!",
-- effect 'down': the whole party is down, and 'down' is the set's
-- somber, longer moment — 6s class with its own sound — where
-- 'damage' is a momentary hit flash) so the DM can send by hand
-- what the system can send itself.

begin;

-- ---------------------------------------------------------------------------
-- ITEM 1 — synthesis trigger
-- ---------------------------------------------------------------------------

create or replace function public.synth_character_change_log()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_campaign uuid;
begin
  -- Server-side writers only. Every browser/app write carries a JWT,
  -- so the editor and any future non-RPC browser path are excluded
  -- by construction.
  if auth.uid() is not null then
    return NEW;
  end if;
  -- A sanctioned RPC is logging this change itself in this
  -- transaction (apply_character_change, undo_character_change,
  -- spend_spell_slot, stabilize_character). Stand down.
  if current_setting('app.character_change', true) = '1'
     or current_setting('app.slot_change', true) = '1'
     or current_setting('app.stabilize_change', true) = '1' then
    return NEW;
  end if;
  -- Repair-session opt-out.
  if current_setting('app.suppress_change_synth', true) = '1' then
    return NEW;
  end if;
  -- Vault characters have no table audience; the RPC path cannot
  -- change them either, and undo refuses vault rows.
  if NEW.party_id is null then
    return NEW;
  end if;

  select active_campaign_id into v_campaign
    from public.parties where id = NEW.party_id;

  if NEW.hp is distinct from OLD.hp then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'hp',
       'HP ' || coalesce(OLD.hp::text, '-') || ' -> ' ||
                coalesce(NEW.hp::text, '-') || ' (auto)',
       NEW.hp - OLD.hp,
       'auto',
       jsonb_build_object('hp_from', OLD.hp, 'hp_to', NEW.hp,
                          'revision', NEW.revision));
  end if;

  if NEW.xp is distinct from OLD.xp then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'xp',
       'XP ' || coalesce(OLD.xp::text, '-') || ' -> ' ||
                coalesce(NEW.xp::text, '-') || ' (auto)',
       NEW.xp - OLD.xp,
       'auto',
       jsonb_build_object('xp_from', OLD.xp, 'xp_to', NEW.xp,
                          'revision', NEW.revision));
  end if;

  if NEW.gold is distinct from OLD.gold then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'gold',
       'GP ' || coalesce(OLD.gold::text, '-') || ' -> ' ||
                coalesce(NEW.gold::text, '-') || ' (auto)',
       NEW.gold - OLD.gold,
       'auto',
       jsonb_build_object('gold_from', OLD.gold, 'gold_to', NEW.gold,
                          'revision', NEW.revision));
  end if;

  if NEW.level is distinct from OLD.level then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'level',
       'Level ' || coalesce(OLD.level::text, '-') || ' -> ' ||
                   coalesce(NEW.level::text, '-') || ' (auto)',
       NEW.level,  -- RPC convention: amount is the NEW level
       'auto',
       jsonb_build_object('level_from', OLD.level, 'level_to', NEW.level,
                          'revision', NEW.revision));
  end if;

  return NEW;
end;
$$;

drop trigger if exists characters_synth_change_log on public.characters;
create trigger characters_synth_change_log
  after update on public.characters
  for each row execute function public.synth_character_change_log();

-- ---------------------------------------------------------------------------
-- ITEM 2a — terminal marker on battle_state
-- ---------------------------------------------------------------------------

alter table public.battle_state
  add column if not exists terminal_battle_key text,
  add column if not exists terminal_result text;

-- ---------------------------------------------------------------------------
-- ITEM 2b — fire_dm_preset, with 'defeat' added to the whitelist.
-- Body is the production function (migrations/dm-animation-presets.sql)
-- plus the one new case; everything else is byte-identical in behaviour.
-- ---------------------------------------------------------------------------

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
    when 'defeat'  then v_text := 'Defeat!';          v_effect := 'down';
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

-- ---------------------------------------------------------------------------
-- ITEM 2c — fire_battle_terminal_once: the dedupe + re-verify gate.
-- Called by the acting DM's client when its tracker snapshot first
-- satisfies the victory or defeat definition. Returns the dm_events
-- id when it fired, NULL when the battle was already celebrated or
-- the live rows do not actually satisfy the claimed result.
-- p_enemies_seen / p_party_down_seen carry the two facts a bare
-- snapshot cannot prove after removals (the battle HAD enemies; a
-- party member WAS seen down) from the client's per-battle tracker —
-- the same division of trust as record_combat_outcome.
-- ---------------------------------------------------------------------------

create or replace function public.fire_battle_terminal_once(
  p_campaign_id uuid,
  p_battle_key text,
  p_result text,
  p_enemies_seen boolean default false,
  p_party_down_seen boolean default false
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
  v_bs_id integer;
  v_marker text;
  v_enemy_standing integer;
  v_enemy_down integer;
  v_party_standing integer;
  v_party_present integer;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  if p_result = 'victory' then
    v_text := 'Victory!'; v_effect := 'sparkle';
  elsif p_result = 'defeat' then
    v_text := 'Defeat!';  v_effect := 'down';
  else
    raise exception 'unknown result: %', p_result;
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then
    raise exception 'battle key required';
  end if;

  -- The marker lives on the campaign's battle_state row. The client
  -- creates that row when the battle tab loads; create it here too
  -- so a missing row can never silently swallow a result.
  select id, terminal_battle_key into v_bs_id, v_marker
    from public.battle_state
    where campaign_id = p_campaign_id
    for update;
  if not found then
    insert into public.battle_state
      (id, campaign_id, current_combatant_id, round, area_map_url)
    values
      ((select coalesce(max(id), 0) + 1 from public.battle_state),
       p_campaign_id, null, 1, null)
    returning id, terminal_battle_key into v_bs_id, v_marker;
  end if;

  -- First terminal state wins: either result, once per battle.
  if v_marker = p_battle_key then
    return null;
  end if;

  -- Re-verify against the live tracker rows.
  select
    count(*) filter (where side = 'enemy' and hp > 0),
    count(*) filter (where side = 'enemy' and hp <= 0),
    count(*) filter (where side = 'party' and hp > 0),
    count(*) filter (where side = 'party')
    into v_enemy_standing, v_enemy_down, v_party_standing, v_party_present
    from public.combatants
    where campaign_id = p_campaign_id;

  if p_result = 'victory' then
    if v_enemy_standing > 0 then
      return null;  -- an enemy still stands: not a win
    end if;
    if v_enemy_down = 0 and not coalesce(p_enemies_seen, false) then
      return null;  -- no enemy body and none ever seen: not a battle
    end if;
    if v_party_standing = 0 then
      return null;  -- nobody standing to celebrate (a wipe is not a win)
    end if;
    -- A manual Victory! for this battle already celebrated it: take
    -- the marker so the automation never adds a second one.
    if p_battle_key ~ '^\d{4}-\d{2}-\d{2}[T ]'
       and exists (
         select 1 from public.dm_events
          where campaign_id = p_campaign_id
            and kind = 'custom' and effect = 'sparkle' and text = 'Victory!'
            and target_character is null
            and created_at >= p_battle_key::timestamptz
       ) then
      update public.battle_state
         set terminal_battle_key = p_battle_key,
             terminal_result = 'victory'
       where id = v_bs_id;
      return null;
    end if;
  else  -- defeat
    if v_enemy_standing = 0 then
      return null;  -- no enemy standing: not a defeat
    end if;
    if v_party_standing > 0 then
      return null;  -- someone is still up: the fight is not lost
    end if;
    if v_party_present = 0 and not coalesce(p_party_down_seen, false) then
      return null;  -- no party on the tracker and none seen down
    end if;
  end if;

  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_text, v_effect, null, null, null, auth.uid())
  returning id into v_event_id;

  update public.battle_state
     set terminal_battle_key = p_battle_key,
         terminal_result = p_result
   where id = v_bs_id;

  return v_event_id;
end;
$$;

revoke execute on function public.fire_battle_terminal_once(uuid, text, text, boolean, boolean) from public, anon;
grant execute on function public.fire_battle_terminal_once(uuid, text, text, boolean, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- Post-checks
-- ---------------------------------------------------------------------------

do $do$
begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'characters_synth_change_log'
                    and tgrelid = 'public.characters'::regclass) then
    raise exception 'post-check: synthesis trigger missing';
  end if;
  if (select count(*) from information_schema.columns
       where table_schema = 'public' and table_name = 'battle_state'
         and column_name in ('terminal_battle_key', 'terminal_result')) <> 2 then
    raise exception 'post-check: battle_state terminal columns missing';
  end if;
  if pg_get_functiondef('public.fire_dm_preset(uuid, text, uuid)'::regprocedure)
       not like '%defeat%' then
    raise exception 'post-check: fire_dm_preset lacks the defeat preset';
  end if;
  if to_regprocedure('public.fire_battle_terminal_once(uuid, text, text, boolean, boolean)') is null then
    raise exception 'post-check: fire_battle_terminal_once missing';
  end if;
end
$do$;

commit;
