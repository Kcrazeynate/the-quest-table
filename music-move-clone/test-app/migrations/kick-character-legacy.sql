-- Fix kick_character to catch legacy combatants (Nathan, 2026-12-04;
-- substring matching corrected the same day).
--
-- A second Copilot review of kick_character (using the review prompt built
-- from the kick migration's own bugs) found that the function filters its
-- HP lookup and deletion only on combatants.character_id, but that column
-- is nullable and the app matches older combatants by name when it is null
-- (normCombatName, party side only, one match or nothing). A legacy
-- combatant (character_id null, name matching the character) would keep
-- its tracker HP instead of writing it back, and would stay in the battle
-- tracker after the character is moved to the vault.
--
-- This migration collects every combatant row for the character, linked
-- or legacy, locking each as it is read, and the HP write-back, turn
-- recalculation, and deletion all run against that collected set. The
-- legacy match mirrors the app's fallback, which is SUBSTRING matching,
-- not equality: the character's name contains the combatant's normalized
-- name, or the combatant's name contains the character's first word, or
-- "sylvie" when this character belongs to Angela. (Equality-only missed
-- e.g. a combatant named "Wolfmaw" for a character named "Borg
-- Wolfmaw".) It applies only when no other character in the campaign
-- matches the same name by the same substring rule, so the function
-- never guesses between two characters sharing a name. The successor
-- pick is unchanged: it
-- already uses the full ordering (initiative desc, created_at asc, id
-- asc), verified against the live function.
--
-- There are currently no combatants in the live database at all, so this
-- is a latent fix: it bites the next time someone is kicked mid-combat
-- after a legacy combatant was added by name.
--
-- Run: paste this whole file into the Supabase SQL editor and run it as
-- one chunk. Expect "Success. No rows returned". It is a CREATE OR
-- REPLACE, so re-running it updates the function.

-- Kick a character out of a campaign (Nathan, 2026-12-03).
--
-- Rule: as the owner of a campaign, you can kick any character
-- out of it. The kicked character goes back to its owner's
-- vault, not deleted. This is the owner's side of "a character
-- is never stuck in a campaign": the player can leave, and the
-- owner can remove a character. Found when Borg Wolfmaw was
-- accidentally brought into the Nathan & Angela campaign and
-- there was no app path to get him out (the owner cannot move a
-- character out of a campaign they own, and the DM does not get
-- the "Move here" button).
--
-- The kicked character lands in its owner's vault as a clean
-- vault character (status 'approved', join_mode null), the same
-- state as leaving. Its XP, gold, items, level, and stats travel
-- with it untouched; only the campaign seat is lost. The kicked
-- player stays a member of the campaign, so they can bring in
-- another character; only the character is kicked, not the
-- player. Kicking the owner's own character does not remove the
-- owner's membership. There is no membership cleanup here, by
-- design: a member with no character is a normal state (the DM,
-- or a player who has not brought a character in yet).
--
-- The owner check accepts either the campaign_members owner
-- role or campaigns.owner_id, because legacy rows can have a
-- null owner_id. A character already in the vault cannot be
-- kicked. The character_move flag is set around the update so
-- the block_campaign_move trigger allows it.
--
-- Combat fixes (Copilot reviews, 2026-12-03 and 2026-12-04, each
-- verified against the app and schema before fixing):
-- * If the kicked character is in the campaign's battle tracker,
--   their combat HP is written back to the character first (the
--   tracker is the source of truth for HP while a combatant
--   exists; the app's write-back patches HP only, and combatants
--   carry no temp HP). The HP write-back and the campaign move
--   are separate updates under their own flags, because the move
--   flag's allowlist excludes hp: for a caller recognized as
--   owner only by campaigns.owner_id (not a campaign_members
--   owner/dm), a combined update is rejected by the
--   block_character_stat_change trigger, which only lets a
--   campaign_members owner/dm through on is_campaign_dm. The
--   revision bumps on each update via the
--   characters_bump_revision trigger, so a stale app write fails
--   clean and reloads instead of overwriting the write-back.
-- * If a kicked combatant held the current turn, battle_state
--   passes to the next fighter in initiative order, wrapping to
--   the first, or clears when none remain. Otherwise battle_state
--   points at a deleted combatant, no one is highlighted as
--   current, and Next Turn skips the first remaining fighter.
--   The turn order is the shared rule with the app: initiative
--   desc, then created_at asc (added earlier goes first on a
--   tie), then id asc. The app's combatant queries use the same
--   order, so a tied fighter is never skipped and the "next" pick
--   matches what the app displays. Change one, change both.
-- * A character can have more than one combatant row (the app
--   adds by name without preventing duplicates), so every
--   matching combatant row is handled, not just the first: the
--   HP write-back uses the first combatant in the app's turn order
--   (initiative desc, created_at asc, id asc), so it matches what
--   the app displays; the turn is recalculated if any of them held
--   it, and all of them are deleted. That includes legacy rows
--   whose character_id is null: the app matches those by name, so
--   the function collects them by name too, using the app's
--   substring rule (character name contains the combatant name, or
--   combatant name contains the character's first word, or
--   "sylvie" for Angela's character), and only when no other
--   character in the campaign matches the same name.
-- * The kicked character's combatant rows and the battle_state
--   row are locked before they are read, so a concurrent combat
--   update cannot make the write-back or the turn recalculation
--   use stale values.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned". It is a
-- CREATE OR REPLACE, so re-running it updates the function.

create or replace function public.kick_character(p_character_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_campaign uuid;
  v_is_owner boolean;
  v_char_name text;
  v_char_player text;
  v_char_norm text;
  v_char_first text;
  v_cur_cb uuid;
  v_cur_init integer;
  v_cur_created timestamp with time zone;
  v_cb_hp integer;
  v_next_cb uuid;
  v_cb_ids uuid[];
  v_cb record;
begin
  if auth.uid() is null then
    raise exception 'kick_character requires a signed-in user.';
  end if;
  select campaign_id, name, player into v_campaign, v_char_name, v_char_player
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_campaign is null then
    raise exception 'That character is already in the vault.';
  end if;
  -- Only the campaign owner can kick a character out.
  select exists (
    select 1 from public.campaign_members
    where campaign_id = v_campaign and user_id = auth.uid() and role = 'owner'
  ) or exists (
    select 1 from public.campaigns
    where id = v_campaign and owner_id = auth.uid()
  ) into v_is_owner;
  if not v_is_owner then
    raise exception 'Only the campaign owner can kick a character out.';
  end if;
  -- Normalize the character's name the way the app does
  -- (normCombatName: lowercase, trim, strip a trailing number),
  -- plus its first word, for matching legacy combatants by name.
  v_char_norm := lower(trim(regexp_replace(coalesce(v_char_name, ''), '\s+\d+$', '')));
  v_char_first := split_part(lower(trim(coalesce(v_char_name, ''))), ' ', 1);
  -- Combat cleanup. Collect every combatant row for this character
  -- in this campaign, locking each as it is read, so a concurrent
  -- combat update cannot make the write-back or the turn
  -- recalculation use stale values. A character can have more than
  -- one combatant row (the app adds by name without preventing
  -- duplicates), so every matching row is handled, not just the
  -- first. That includes legacy rows: combatants.character_id is
  -- nullable, and the app matches older combatants by name when it
  -- is null (party side only, one match or nothing). A legacy row
  -- matches by the app's substring rule: the character's name
  -- contains the combatant's normalized name, or the combatant's
  -- name contains the character's first word, or it is "sylvie"
  -- and this character belongs to Angela; and only when no other
  -- character in the campaign matches the same name by the same
  -- rule, so the function never guesses between two characters
  -- sharing a name.
  -- The name guard (v_char_norm <> '') applies to the legacy branch
  -- only: linked rows match on character_id regardless of the name.
  v_cb_ids := '{}';
  for v_cb in
    select c.id from public.combatants c
    where c.campaign_id = v_campaign
      and (
        c.character_id = p_character_id
        or (
          c.character_id is null
          and c.side = 'party'
          and v_char_norm <> ''
          and lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) <> ''
          and (
            position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(v_char_name))) > 0
            or position(v_char_first in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
            or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and v_char_player = 'angela')
          )
          and not exists (
            select 1 from public.characters o
            where o.campaign_id = v_campaign
              and o.id <> p_character_id
              and trim(coalesce(o.name, '')) <> ''
              and (
                position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(o.name))) > 0
                or position(split_part(lower(trim(o.name)), ' ', 1) in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
                or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and o.player = 'angela')
              )
          )
        )
      )
    for update
  loop
    v_cb_ids := v_cb_ids || v_cb.id;
  end loop;
  select current_combatant_id into v_cur_cb from public.battle_state
  where campaign_id = v_campaign for update;
  -- HP to write back: the first combatant in the app's turn order
  -- (initiative desc, created_at asc, id asc), so the write-back
  -- picks the same combatant the app considers current.
  -- The tracker is the source of truth for HP while a combatant
  -- exists, so skipping the write-back would lose the damage
  -- taken in combat when the character goes to the vault. Only HP
  -- is written back: combatants carry no temp HP, and the app's
  -- own write-back patches HP only.
  select hp into v_cb_hp from public.combatants
  where id = any(v_cb_ids)
    and hp is not null
  order by initiative desc, created_at asc, id asc limit 1;
  -- Initiative of the combatant holding the current turn, if one
  -- of this character's combatants holds it, plus when it was
  -- added (the tie-break).
  select initiative, created_at into v_cur_init, v_cur_created from public.combatants
  where id = any(v_cb_ids)
    and id = v_cur_cb;
  -- Remove every combatant row for this character in the
  -- campaign. The character row itself is never deleted, so the
  -- history logs (character_changes and dm_events) stay valid.
  delete from public.combatants
  where id = any(v_cb_ids);
  -- If one of them held the current turn, pass it to the next
  -- fighter in initiative order (wrapping to the first), or clear
  -- it when none remain. Otherwise battle_state points at a
  -- deleted combatant, no one is highlighted as current, and Next
  -- Turn skips the first remaining fighter. The turn order is the
  -- shared rule with the app: initiative desc, then created_at
  -- asc (added earlier goes first on a tie), then id asc. The
  -- app's combatant queries use the same order, so a tied fighter
  -- is never skipped and the "next" pick matches what the app
  -- displays. Change one, change both.
  if v_cur_init is not null then
    select id into v_next_cb from public.combatants
    where campaign_id = v_campaign
      and (initiative < v_cur_init
           or (initiative = v_cur_init and created_at > v_cur_created)
           or (initiative = v_cur_init and created_at = v_cur_created and id > v_cur_cb))
    order by initiative desc, created_at asc, id asc limit 1 for update;
    if v_next_cb is null then
      select id into v_next_cb from public.combatants
      where campaign_id = v_campaign
      order by initiative desc, created_at asc, id asc limit 1 for update;
    end if;
    update public.battle_state
    set current_combatant_id = v_next_cb, updated_at = now()
    where campaign_id = v_campaign;
  end if;
  -- Write the combat HP back first, under the character_change
  -- flag (which permits hp). This is a separate update from the
  -- campaign move, because the move flag's allowlist excludes hp:
  -- for a caller recognized as owner only by campaigns.owner_id
  -- (not a campaign_members owner/dm), a combined update would be
  -- rejected by the stat-change trigger. The revision bumps on
  -- each update via the characters_bump_revision trigger, so a
  -- stale app write fails clean and reloads instead of
  -- overwriting the write-back.
  if v_cb_hp is not null then
    perform set_config('app.character_change', '1', true);
    update public.characters set hp = v_cb_hp, updated_at = now()
    where id = p_character_id;
    perform set_config('app.character_change', '', true);
  end if;
  -- The character goes back to its owner's vault, not deleted.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$$;

revoke execute on function public.kick_character(uuid) from public, anon;
grant execute on function public.kick_character(uuid) to authenticated;
