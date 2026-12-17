-- Party / campaign redesign, step 2 of 2: the rules.
-- Run this AFTER party-redesign-split.sql, in the Supabase SQL
-- editor. (Nathan runs it; nothing here runs from the app, and
-- nothing here is deployed.) Run the split first: the rules below
-- assume each party has exactly one unfinished campaign.
--
-- The model (Nathan, 2026-12-03 and 2026-12-04): a campaign is a
-- room; a party is the group of players and characters in that ONE
-- room; a party belongs to ONE campaign at a time; leaving a
-- campaign only removes you from that campaign, never another; a
-- party can move to a new room later (transfer = MOVE, not span).
-- The campaign is the movie brought into the room; the room is the
-- connection between players, where the party is; the party is the
-- collection of characters, companions included.
--
-- What changes here (each function is a full CREATE OR REPLACE;
-- the live definition is replaced, not patched):
--   leave_campaign  -- the core fix. The "That campaign is in a
--     party. Leave the party instead." refusal is gone. It works on
--     ANY campaign, party or not, and touches ONLY that campaign.
--     Owner rules unchanged. New (Q7): if the room left is the
--     party's current room, the leaver also comes off the group's
--     roster; when the party DM leaves the current room and others
--     remain, the DM role auto-passes to the earliest-joined other
--     member (fix 9), and a sole-member DM leaving takes the
--     now-empty party with them.
--   leave_party  -- narrows from "every campaign the party ever
--     had" to the party plus its CURRENT room only. Characters in
--     finished rooms stay. When the party DM leaves and others
--     remain, the DM role auto-passes to the earliest-joined other
--     member (fix 9); a sole-member DM still disbands the party.
--   remove_party_member  -- narrows the same way (current room only).
--   transfer_party_dm  -- the owner sync updates the current room
--     only, not every unfinished campaign. Finished rooms keep
--     their historical owner.
--   join_campaign  -- Q5: joining the group's current room also
--     joins the group, so the room and the group agree. Joining a
--     saved room (in the party but not its current room) or a
--     standalone room stays room-only.
--   create_party_campaign  -- Q4: companions move with the party.
--     When the group starts a new room, the active companions of
--     the old room are copied into the new room as fresh rows, so
--     the party is not rebuilt from scratch. The old room keeps
--     its rows as history (a copy, not a move). Dismissed
--     (benched) companions stay behind; they can be recruited
--     fresh in the new room.
--   move_character  -- the owner check is now a plain per-room
--     check. You cannot move your character out of a room you own
--     into a different room, unless you transfer ownership or
--     delete the room first. The old exception (allowed when both
--     rooms were in the same party) is gone, because a party no
--     longer spans rooms.
--
-- What does NOT change: create_party, join_party,
-- set_party_active_campaign, vote_to_kick, kick_character, the
-- helpers (is_party_member, is_party_dm, is_campaign_member,
-- is_campaign_dm, is_campaign_owner, is_admin, can_be_dm), the
-- triggers, and the RLS policies. kick_character is untouched in
-- particular: its HP write-back, legacy-substring matching, and
-- turn-passing (rewritten 2026-12-04) keep working as they are.
-- The party cap (Q3: 10 as if paid, unenforced for free) is
-- recorded, not enforced: no blocking code is added anywhere.
--
-- NOTE ON THE GUARD INDEX (a deliberate departure from the plan):
-- The plan called for a partial unique index on
-- campaigns(party_id) where completed_at is null, so the database
-- itself would refuse one party linked to two unfinished
-- campaigns. That index is NOT created here, because it conflicts
-- with two things Nathan decided and uses:
--   (a) Q2: the old room KEEPS its party link as history when the
--       party moves on.
--   (b) "Save its place for later": when the DM starts a new
--       campaign and picks Save (not End), the old campaign keeps
--       party_id AND completed_at null, so the party can switch
--       back to it later. That is exactly how "new test" was
--       created while "Nathan & Angela" stayed saved.
-- With the index in place, the very next start-with-Save would
-- fail: the old room (unfinished, still linked) and the new room
-- (unfinished, linked) would be two unfinished campaigns for one
-- party, and the insert would hit a unique violation. The index
-- would break a feature Nathan uses. The bug itself is fixed by
-- the scoping below (leave touches one room / the current room),
-- not by the index, so the index adds no protection the rules do
-- not already give. The source of truth for "which room is the
-- group in right now" is parties.active_campaign_id, which the
-- RPCs already guard with the party-row lock.
-- If Nathan wants the index anyway in code review, the "Save its
-- place for later" option has to change with it (the old room
-- would have to be ended, or its party link cleared). That is his
-- call, not a silent build decision.
--
-- Grants follow the project pattern: execute revoked from public
-- and anon, granted to authenticated, for every function rewritten
-- here. CREATE OR REPLACE preserves existing grants, but the
-- revoke/grant is stated explicitly so the file is the whole truth
-- about who can call what.
--
-- FIXES (2026-12-04, from a Copilot review of this file, verified
-- against the live functions before building):
--   1. remove_party_member now vaults characters as clean vault
--      characters (status 'approved', join_mode null), the same as
--      leave_campaign and leave_party. (leave_party already did.)
--   2. Combat cleanup, the kick_character pattern: leave_campaign,
--      leave_party, and remove_party_member now write back combat
--      HP, delete the vaulted character's combatant rows, and pass
--      the turn, for each character vaulted, before the vault move.
--      The shared logic lives in the internal helper
--      vault_character_combat below (not callable from the app).
--      When leave_campaign deletes the room (sole owner), the HP
--      write-back still runs first; the combatant rows would
--      cascade away, but the HP is kept.
--   3. Party-row lock: leave_campaign and remove_party_member now
--      lock the party row FOR UPDATE before reading
--      active_campaign_id, so a concurrent switch or start cannot
--      change which room is current between the read and the
--      roster cleanup. (leave_party already locked the party row.)
--   4. join_campaign now locks the party row FOR UPDATE and
--      re-reads the current room from the locked row before
--      deciding whether the joiner also joins the group (Q5).
--      (Lock order updated by fix 7 below: party first, then
--      campaign.)
--   5. Stale-start sentinel: p_expected_active_id now defaults to
--      the nil UUID '00000000-0000-0000-0000-000000000000', which
--      can never be a real campaign id (ids are gen_random_uuid)
--      and means "not provided" (legacy clients). An explicit NULL
--      now means "expected no active room", and the check runs for
--      it: a stale request that expected no room but finds one is
--      rejected. The app passes p_expected_active_id explicitly at
--      all four start call sites. The signature is unchanged (same
--      five argument types), so the grants below are unaffected.
--   6. remove_party_member rechecks the caller's DM role AFTER
--      the party lock (same fail-closed pattern
--      create_party_campaign uses): a handover
--      (transfer_party_dm) may have run while this call waited
--      for the lock, and the pre-lock check cannot see it.
--   7. Lock order standardized to party, then campaign, in every
--      function that locks both: leave_campaign and join_campaign
--      now read the party id without a lock, lock the party row,
--      then lock the campaign row and re-read the party id from
--      the locked row (a campaign's party never changes after
--      creation; a mismatch fails cleanly). Before this,
--      leave/join locked campaign then party while
--      create/transfer locked party then campaign, so a leave
--      racing a start that ends the same room could deadlock.
--      leave_party, remove_party_member, move_character, and
--      vault_character_combat never lock a campaign row, so they
--      needed no change.
--   8. remove_party_member rechecks the TARGET's membership after
--      the party lock, too: the target may have left while this
--      call waited for the lock. A plain "still a member" check
--      would miss a leave-and-rejoin, so the joined_at stamp is
--      compared as well (a rejoined member has a new stamp, and
--      joined_at is NOT NULL with default now()). A changed or
--      missing membership fails cleanly instead of vaulting
--      characters from the new membership.
--      (App side, same round: refreshCombatantList now orders by
--      the shared turn order, initiative desc, created_at asc,
--      id asc, because it writes the same global list nextTurn
--      advances through; before, it loaded unordered, so a tied
--      fighter could sit in a different place there than on the
--      battle tab.)
--   9. DM auto-transfer on leave (Nathan, 2026-12-04, live test on
--      his phone: leaving "new test" as DM said "Transfer the DM
--      role first", and he wants the role to auto-pass to the
--      other player instead). When the party DM leaves the party
--      (leave_party) or leaves the party's current room
--      (leave_campaign, Q7), and others remain, the DM role passes
--      to the earliest-joined other member before the leaver's
--      characters vault and the membership is deleted. The
--      earliest-joined rule matches the owner handoff in
--      leave_campaign. A sole-member DM has no one to hand to, so
--      the party still disbands (leave_party) or goes with them
--      (leave_campaign). leave_campaign's roster cleanup now
--      deletes the party only when it is empty (count = 0 after
--      the membership delete), not when the leaver was the DM:
--      before this, the cleanup checked v_party_role, which was
--      read before the transfer, so it would have deleted the
--      party out from under the new DM. The manual
--      transfer_party_dm is unchanged; the auto-transfer is only
--      the fallback when the DM just leaves.
--  10. DM auto-transfer also moves the ROOM's owner (Copilot round 5,
--      P1, verified real 2026-12-04): fix 9 promoted the new party
--      DM but left the current room's campaigns.owner_id and
--      campaign_members.role behind, so the new party DM stayed only
--      a campaign player and the room still pointed at the departing
--      DM. Both leave_party and leave_campaign now do the owner sync
--      transfer_party_dm does, for the current room: campaigns.owner_id
--      moves to the new DM (when the leaver was the owner) and the
--      new DM's campaign_members role becomes 'owner'. In
--      leave_campaign the owner handoff now defers to the party DM
--      transfer: when a new party DM was picked, the owner is already
--      that same person, so the separate earliest-joined promotion is
--      skipped (it could pick a different person, since campaign join
--      dates and party join dates need not agree). When the caller is
--      the owner but not the party DM, the owner handoff runs as
--      before.
--      (Copilot round 5, P2, verified FALSE against the live app:
--      vault_character_combat and the app's loadCombatants both order
--      by initiative desc, created_at asc, id asc; the live v262
--      app.js is byte-identical to local and all four combatant read
--      queries carry the full tie-break. The review looked at a stale
--      repository revision, before the v262 refreshCombatantList fix
--      shipped. Its coordination point is also already met: the
--      starter start call passes p_expected_active_id: expectedActive,
--      initialized to null.)
--  11. DM auto-transfer demotes the leaver FIRST (Nathan, 2026-12-04,
--      live error on his phone: "duplicate key value violates unique
--      constraint party_members_one_dm_idx"). party_members has a
--      partial unique index allowing only one 'dm' row per party, so
--      promoting the new DM while the leaver was still 'dm' violated
--      it. Both leave_party and leave_campaign now set the leaver's
--      role to 'player' before promoting the new DM, the same order
--      transfer_party_dm uses. The leaver's row is deleted later in
--      both functions, so the demotion is only the transient step
--      that lets the promotion land. (campaign_members has no
--      one-owner index, only its (campaign_id, user_id) key, so the
--      owner sync in fix 10 needed no demotion step.)

-- ==================== vault_character_combat (internal helper) ====================
-- Internal only: the combat cleanup shared by the three vault
-- functions below (leave_campaign, leave_party,
-- remove_party_member). It is NOT callable from the app: execute
-- is revoked from public and anon and is NOT granted to
-- authenticated, so only the SECURITY DEFINER functions in this
-- file (which run as the owner) can call it. It mirrors
-- kick_character exactly (same name normalization, same legacy
-- substring matching with the one-match-only guard, same turn
-- order initiative desc / created_at asc / id asc, same
-- character_change flag for the HP write-back): for one character
-- in one campaign, write back its combat HP, delete its combatant
-- rows, and pass the turn if it held it. It does NOT vault the
-- character; the caller does the vault move under the
-- character_move flag, the same split kick_character uses.
create or replace function public.vault_character_combat(p_character_id uuid, p_campaign_id uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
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
  -- Lock the character row and read its name/player for the
  -- legacy name match. The caller passes the campaign; the match
  -- is scoped to that campaign either way.
  select name, player into v_char_name, v_char_player
  from public.characters where id = p_character_id for update;
  if not found then
    return;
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
    where c.campaign_id = p_campaign_id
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
            where o.campaign_id = p_campaign_id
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
  where campaign_id = p_campaign_id for update;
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
    where campaign_id = p_campaign_id
      and (initiative < v_cur_init
           or (initiative = v_cur_init and created_at > v_cur_created)
           or (initiative = v_cur_init and created_at = v_cur_created and id > v_cur_cb))
    order by initiative desc, created_at asc, id asc limit 1 for update;
    if v_next_cb is null then
      select id into v_next_cb from public.combatants
      where campaign_id = p_campaign_id
      order by initiative desc, created_at asc, id asc limit 1 for update;
    end if;
    update public.battle_state
    set current_combatant_id = v_next_cb, updated_at = now()
    where campaign_id = p_campaign_id;
  end if;
  -- Write the combat HP back first, under the character_change
  -- flag (which permits hp). This is a separate update from the
  -- vault move, because the move flag's allowlist excludes hp:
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
end;
$function$;

-- ==================== leave_campaign ====================
-- The core fix. Works on any campaign now; touches only that room.
create or replace function public.leave_campaign(p_campaign_id uuid)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_party uuid;
  v_party_active uuid;
  v_party_locked uuid;
  v_party_role text;
  v_party_count integer;
  v_role text;
  v_member_count integer;
  v_other_owner uuid;
  v_new_owner uuid;
  v_new_party_dm uuid;
  v_room_deleted boolean := false;
  v_char_id uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_campaign requires a signed-in user.';
  end if;
  -- Lock order is party, then campaign: the same order
  -- create_party_campaign and transfer_party_dm use, so a leave
  -- racing a start or a handover cannot deadlock (both sides
  -- take the party lock first, then the campaign lock). Read the
  -- party id without a lock, lock that party row, then lock the
  -- campaign row and re-read the party id from the locked row.
  -- A campaign's party never changes after creation, so the
  -- re-read matches the party locked above; if it ever did not,
  -- the call fails cleanly instead of touching a party it has
  -- not locked. A join landing in the same instant still
  -- serializes: it takes the same party lock first, so it waits
  -- here and then finds the campaign gone when the sole owner
  -- deletes it.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    select active_campaign_id into v_party_active
    from public.parties where id = v_party for update;
  end if;
  select party_id into v_party_locked
  from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party_locked is distinct from v_party then
    raise exception 'The campaign changed. Try leaving again.';
  end if;
  select role into v_role
  from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this campaign.';
  end if;
  -- Q7 (rooms rule, 2026-12-04): leaving the group's current room
  -- also leaves the group. When the party DM leaves the current
  -- room and others remain, the DM role passes to the
  -- earliest-joined other member (Nathan, 2026-12-04: no manual
  -- transfer first, it should auto give the campaign to the other
  -- player). The earliest-joined rule matches the owner handoff
  -- below. A DM who is the sole party member passes here with no
  -- one to hand to; the roster cleanup below takes the empty party
  -- with them. Leaving a saved room (in the party but not its
  -- current room) never touches the roster.
  if v_party is not null then
    -- The party row is already locked above, so v_party_active
    -- (read from the locked row) cannot have changed between
    -- that read and the roster cleanup below.
    if v_party_active = p_campaign_id then
      select role into v_party_role
      from public.party_members
      where party_id = v_party and user_id = auth.uid();
      if v_party_role = 'dm' then
        select count(*) into v_party_count
        from public.party_members where party_id = v_party;
        if v_party_count > 1 then
          select user_id into v_new_party_dm
          from public.party_members
          where party_id = v_party and user_id <> auth.uid()
          order by joined_at asc nulls last, user_id asc
          limit 1;
          if v_new_party_dm is not null then
            -- Demote the leaver FIRST: party_members_one_dm_idx
            -- allows only one DM per party, so promoting the new DM
            -- while the leaver is still 'dm' violates it (the error
            -- Nathan hit live, 2026-12-04). The leaver's row is
            -- deleted in the roster cleanup below; the demotion is
            -- only the transient step that lets the promotion land.
            update public.party_members
            set role = 'player'
            where party_id = v_party and user_id = auth.uid();
            update public.party_members
            set role = 'dm'
            where party_id = v_party and user_id = v_new_party_dm;
            -- Owner sync for this room, the same as
            -- transfer_party_dm: the new party DM is the DM of the
            -- room too, so the room's owner moves with the role.
            -- Without this the new party DM would stay only a
            -- campaign player while campaigns.owner_id still
            -- pointed at the departing DM. (No demotion update for
            -- the leaver: their campaign membership is deleted
            -- below, not kept.)
            update public.campaigns set owner_id = v_new_party_dm
            where id = p_campaign_id and owner_id = auth.uid();
            update public.campaign_members set role = 'owner'
            where user_id = v_new_party_dm and campaign_id = p_campaign_id;
          end if;
        end if;
      end if;
    end if;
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
      -- The party's active_campaign_id nulls itself through its
      -- foreign key (on delete set null) when the room goes.
      -- Combat cleanup first, for every character in the room:
      -- write back each one's combat HP and clear its combatant
      -- rows, the same as kick_character does for one character.
      -- The room is about to be deleted (its combatant rows
      -- cascade away), but the HP write-back still matters: the
      -- characters keep their combat HP in the vault.
      for v_char_id in
        select id from public.characters where campaign_id = p_campaign_id
      loop
        perform public.vault_character_combat(v_char_id, p_campaign_id);
      end loop;
      perform set_config('app.character_move', '1', true);
      update public.characters
      set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
      where campaign_id = p_campaign_id;
      perform set_config('app.character_move', '', true);
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.campaigns where id = p_campaign_id;
      perform set_config('app.campaign_state_change', '', true);
      v_room_deleted := true;
    else
      -- Other members remain. If the party DM transfer above already
      -- picked a new DM, the room's owner is that same person: the
      -- guard moved both campaigns.owner_id and the campaign_members
      -- owner role to them, so nothing more is needed here, and a
      -- separate promotion could pick a different person (the
      -- earliest-joined campaign member need not be the
      -- earliest-joined party member). If the guard did not run,
      -- the caller is the owner but not the party DM, and ownership
      -- drops to the earliest-joined other member as before.
      if v_new_party_dm is null then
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
    end if;
  end if;
  if not v_room_deleted then
    -- Regular leave (and the owner-after-handoff path): the
    -- character goes to the vault as a clean vault character.
    -- Scoped to THIS campaign only; no other room is touched.
    -- Combat cleanup first, for each of the leaver's characters
    -- in this room: HP write-back and combatant removal, the same
    -- as kick_character, so no stale combatant remains in a room
    -- that stays and no tracker HP is lost.
    for v_char_id in
      select id from public.characters
      where user_id = auth.uid() and campaign_id = p_campaign_id
    loop
      perform public.vault_character_combat(v_char_id, p_campaign_id);
    end loop;
    perform set_config('app.character_move', '1', true);
    update public.characters
    set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
    where user_id = auth.uid() and campaign_id = p_campaign_id;
    perform set_config('app.character_move', '', true);
    delete from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid();
    update public.campaign_players set left_at = now()
    where campaign_id = p_campaign_id and user_id = auth.uid();
  end if;
  -- Q7 roster cleanup, shared by both paths above: leaving the
  -- group's current room also leaves the group. Kick votes
  -- involving the leaver go too (same as leave_party: they are
  -- stale once the leaver is out). If the leaver was the party DM
  -- and the party is now empty, the party goes too, and the room
  -- goes standalone through the foreign key (on delete set null).
  if v_party is not null and v_party_active = p_campaign_id then
    delete from public.party_kick_votes
    where party_id = v_party
      and (target_user_id = auth.uid() or voter_user_id = auth.uid());
    delete from public.party_members
    where party_id = v_party and user_id = auth.uid();
    -- The party goes only when it is now empty. A DM who handed
    -- the role to another member above leaves others behind, so
    -- the party survives under the new DM; a sole DM leaves
    -- nobody, so the party goes with them.
    select count(*) into v_party_count
    from public.party_members where party_id = v_party;
    if v_party_count = 0 then
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.parties where id = v_party;
      perform set_config('app.campaign_state_change', '', true);
    end if;
  end if;
  return true;
end;
$function$;

-- ==================== leave_party ====================
-- Narrows from "every campaign the party ever had" to the party
-- plus its CURRENT room only. Characters in finished rooms stay
-- where they are. When the party DM leaves and others remain, the
-- DM role auto-passes to the earliest-joined other member (fix 9
-- in the header); a sole-member DM still disbands the party.
create or replace function public.leave_party(p_party_id uuid)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_role text;
  v_member_count integer;
  v_party uuid;
  v_current uuid;
  v_char_id uuid;
  v_new_dm uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so a join landing in this instant
  -- serializes here instead of slipping in between the member
  -- count and the party delete (which would cascade-delete the
  -- new member). Same pattern as create_party_campaign.
  select id, active_campaign_id into v_party, v_current
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  select role into v_role
  from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this party.';
  end if;
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_role = 'dm' and v_member_count > 1 then
    -- The DM is leaving, so the role passes to the earliest-joined
    -- other member (Nathan, 2026-12-04): no manual transfer first.
    -- The earliest-joined rule matches the owner handoff in
    -- leave_campaign.
    select user_id into v_new_dm
    from public.party_members
    where party_id = p_party_id and user_id <> auth.uid()
    order by joined_at asc nulls last, user_id asc
    limit 1;
    if v_new_dm is not null then
      -- Demote the leaver FIRST: party_members_one_dm_idx allows
      -- only one DM per party, so promoting the new DM while the
      -- leaver is still 'dm' violates it (that is the error Nathan
      -- hit live, 2026-12-04). The leaver's row is deleted below;
      -- the demotion is only the transient step that lets the
      -- promotion land. transfer_party_dm demotes first for the
      -- same reason.
      update public.party_members
      set role = 'player'
      where party_id = p_party_id and user_id = auth.uid();
      update public.party_members
      set role = 'dm'
      where party_id = p_party_id and user_id = v_new_dm;
      -- Owner sync, current room only, the same as
      -- transfer_party_dm: the new party DM is the DM of the room
      -- too, so the room's owner moves with the role. The
      -- departing DM's campaign membership is deleted below, so
      -- their owner row goes with it; but campaigns.owner_id must
      -- move, or it points at a non-member. (No demotion update
      -- for the leaver: their row is deleted, not kept.)
      update public.campaigns set owner_id = v_new_dm
      where id = v_current and owner_id = auth.uid();
      update public.campaign_members set role = 'owner'
      where user_id = v_new_dm and campaign_id = v_current;
    end if;
  end if;
  if v_role = 'dm' and v_member_count = 1 then
    delete from public.party_members
    where party_id = p_party_id and user_id = auth.uid();
    -- Deleting the party nulls campaigns.party_id through the
    -- on delete set null foreign key. The state-change flag lets
    -- the campaigns trigger allow that null, same as
    -- set_campaign_complete does for its own update.
    perform set_config('app.campaign_state_change', '1', true);
    delete from public.parties where id = p_party_id;
    perform set_config('app.campaign_state_change', '', true);
    return true;
  end if;
  -- Characters in the party's CURRENT room go to the vault, and
  -- only that room: the leaver's membership in it ends too. Rooms
  -- the party finished before keep their record, and a saved room
  -- the party set aside is its own room (leave it separately with
  -- Leave campaign if you want out of it). The sanctioned-move
  -- flag lets the character triggers allow the campaign_id
  -- change, same as move_character. A vault character keeps the
  -- default 'approved' status with no join mode (there is no
  -- campaign and no DM to approve it); player keeps its old slot,
  -- a fresh one is assigned when the character is brought back in.
  -- v_current is null when the party has no current room; then
  -- campaign_id = null matches nothing, which is correct.
  -- Combat cleanup first, for each of the leaver's characters in
  -- the current room: HP write-back and combatant removal, the
  -- same as kick_character, so no stale combatant remains in a
  -- room that stays and no tracker HP is lost.
  for v_char_id in
    select id from public.characters
    where user_id = auth.uid() and campaign_id = v_current
  loop
    perform public.vault_character_combat(v_char_id, v_current);
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null,
      status = 'approved',
      join_mode = null,
      updated_at = now()
  where user_id = auth.uid()
    and campaign_id = v_current;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = auth.uid()
    and campaign_id = v_current;
  update public.campaign_players set left_at = now()
  where user_id = auth.uid()
    and campaign_id = v_current;
  -- Kick votes involving this player go too: votes against them,
  -- and votes they cast. Both are stale once they are out.
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = auth.uid() or voter_user_id = auth.uid());
  delete from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  return true;
end;
$function$;

-- ==================== remove_party_member ====================
-- Narrows the same way as leave_party: the DM kicking a player
-- out of the group vaults only their characters in the party's
-- current room, and removes only their membership in that room.
create or replace function public.remove_party_member(p_party_id uuid, p_user_id uuid)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_role text;
  v_current uuid;
  v_char_id uuid;
  v_target_joined timestamptz;
  v_target_joined_now timestamptz;
begin
  if auth.uid() is null then
    raise exception 'remove_party_member requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can remove a member.';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Use leave to step out yourself, or transfer the DM role first.';
  end if;
  select role, joined_at into v_role, v_target_joined
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  -- Lock the party row, so a concurrent switch or start cannot
  -- change which room is current between this read and the vault
  -- below.
  select active_campaign_id into v_current
  from public.parties where id = p_party_id for update;
  -- Recheck the caller's DM role against the locked party state:
  -- a handover (transfer_party_dm) may have run while this call
  -- waited for the lock, and the pre-lock check above cannot see
  -- it. Fail closed, the same pattern create_party_campaign
  -- uses.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can remove a member.';
  end if;
  -- Recheck the target's membership against the locked party
  -- state, too: the target may have left while this call waited
  -- for the lock. A plain "still a member" check would miss a
  -- leave-and-rejoin (the new row is a member again), so compare
  -- the joined_at stamp as well: a rejoined member has a new
  -- stamp, and the stale remove fails cleanly instead of vaulting
  -- characters from the new membership.
  select joined_at into v_target_joined_now
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  if v_target_joined_now is distinct from v_target_joined then
    raise exception 'That player left and rejoined. Remove them again if you still want them out.';
  end if;
  -- Combat cleanup first, for each of the target's characters in
  -- the current room: HP write-back and combatant removal, the
  -- same as kick_character, so no stale combatant remains in a
  -- room that stays and no tracker HP is lost.
  for v_char_id in
    select id from public.characters
    where user_id = p_user_id and campaign_id = v_current
  loop
    perform public.vault_character_combat(v_char_id, v_current);
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where user_id = p_user_id
    and campaign_id = v_current;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = p_user_id
    and campaign_id = v_current;
  update public.campaign_players set left_at = now()
  where user_id = p_user_id
    and campaign_id = v_current;
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = p_user_id or voter_user_id = p_user_id);
  delete from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  return true;
end;
$function$;

-- ==================== transfer_party_dm ====================
-- The DM handover itself is unchanged. The owner sync at the end
-- now updates the current room only, not every unfinished
-- campaign: under the rooms rule there is only one current room.
-- Finished (and saved) rooms keep their historical owner.
create or replace function public.transfer_party_dm(p_party_id uuid, p_new_dm_id uuid)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_member_count integer;
  v_party uuid;
  v_current uuid;
begin
  if auth.uid() is null then
    raise exception 'transfer_party_dm requires a signed-in user.';
  end if;
  -- Lock the party row first, the same lock create_party_campaign
  -- takes, so a handover and a start serialize instead of racing.
  select id, active_campaign_id into v_party, v_current
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can hand over the DM role.';
  end if;
  if p_new_dm_id = auth.uid() then
    raise exception 'You are already the DM.';
  end if;
  if not exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = p_new_dm_id
  ) then
    raise exception 'That player is not in this party.';
  end if;
  -- Being DM is a privilege: only a paying subscriber (or a
  -- Founders Pass holder) can be DM of a party with more than two
  -- people. A party of two or fewer is the free tier, so anyone
  -- can be DM there. can_be_dm is a stub until the subscription
  -- system is built; it returns true for everyone for now.
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_member_count > 2 and not public.can_be_dm(p_new_dm_id) then
    raise exception 'Only a paying subscriber can be the DM of a party with more than two players.';
  end if;
  -- Votes against the new DM go: the DM cannot be voted on.
  delete from public.party_kick_votes
  where party_id = p_party_id and target_user_id = p_new_dm_id;
  update public.party_members set role = 'player'
  where party_id = p_party_id and user_id = auth.uid();
  update public.party_members set role = 'dm'
  where party_id = p_party_id and user_id = p_new_dm_id;
  -- Owner sync, current room only (v_current is null when the
  -- party has no current room; then nothing matches, correctly).
  update public.campaigns set owner_id = p_new_dm_id
  where id = v_current and owner_id = auth.uid();
  update public.campaign_members set role = 'player'
  where user_id = auth.uid()
    and role = 'owner'
    and campaign_id = v_current;
  update public.campaign_members set role = 'owner'
  where user_id = p_new_dm_id
    and campaign_id = v_current;
  return true;
end;
$function$;

-- ==================== join_campaign ====================
-- Q5 (rooms rule, 2026-12-04): joining the group's current room
-- also joins the group, so the room and the group agree. Joining a
-- saved room (in the party but not its current room) or a
-- standalone room stays room-only. The campaign's own access check
-- (public, or the campaign join code) is the gate; there is no
-- separate party code check, because the user is joining through
-- the campaign.
create or replace function public.join_campaign(p_campaign_id uuid, p_code text)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_is_public boolean;
  v_code text;
  v_completed timestamptz;
  v_party uuid;
  v_party_active uuid;
  v_party_locked uuid;
  v_allowed boolean;
  v_inserted uuid;
begin
  if auth.uid() is null then
    raise exception 'join_campaign requires a signed-in user.';
  end if;
  -- Lock order is party, then campaign: the same order
  -- create_party_campaign and transfer_party_dm use, so a join
  -- racing a leave or a start cannot deadlock. Read the party id
  -- without a lock, lock that party row, then lock the campaign
  -- row and re-read its fields from the locked row. A campaign's
  -- party never changes after creation, so the re-read matches
  -- the party locked above; if it ever did not, the call fails
  -- cleanly instead of touching a party it has not locked.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    select active_campaign_id into v_party_active
    from public.parties where id = v_party for update;
  end if;
  select is_public, join_code, completed_at, party_id
    into v_is_public, v_code, v_completed, v_party_locked
    from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party_locked is distinct from v_party then
    raise exception 'The campaign changed. Try joining again.';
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
  -- Q5: this campaign is the party's current room, so the joiner
  -- joins the group too. The party row is already locked above,
  -- so v_party_active (read from the locked row) cannot have
  -- changed between that read and the roster insert. A saved room
  -- or a standalone room inserts nothing. on conflict covers
  -- someone already on the roster (in the party but not yet in
  -- the room).
  if v_party is not null then
    if v_party_active = p_campaign_id then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
  end if;
  return true;
end;
$function$;

-- ==================== create_party_campaign ====================
-- Starts a new campaign (a new room) for a party. Unchanged in
-- shape, plus Q4: companions move with the party. When the group
-- starts a new room, the active companions of the old room are
-- copied into the new room as fresh rows, so the party (the
-- collection of characters) is not rebuilt from scratch. The old
-- room keeps its rows as history; this is a copy, not a move.
-- Dismissed (benched) companions stay behind: they can be
-- recruited fresh in the new room, and the dismiss message
-- already says they can come back in a new campaign.
-- The copy runs after the campaign_members insert, so the caller
-- (the party DM, added to the new room as owner) passes the
-- force_character_pending trigger's DM check and the copies keep
-- their 'approved' status. The update-only character triggers do
-- not fire on an insert. The copies keep their stats, HP, and
-- join mode as-is, the same as a player character carried over
-- keeps its sheet.
create or replace function public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL::text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_id uuid;
  v_starter_id text;
begin
  if auth.uid() is null then
    raise exception 'create_party_campaign requires a signed-in user.';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'Give the campaign a name.';
  end if;
  -- Lock the party row first, so two double-clicks from the DM
  -- serialize here instead of creating two campaigns.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  -- Authorization after the lock, fail closed: a NULL result cannot
  -- pass, and the check sees the locked state, not a pre-lock one.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  -- Stale-start check: reject a request whose view of the active
  -- campaign no longer matches the locked row. The default for
  -- p_expected_active_id is the nil UUID
  -- '00000000-0000-0000-0000-000000000000', which can never be a
  -- real campaign id (ids are gen_random_uuid) and means "not
  -- provided" (old clients that omit it get no protection during
  -- the transition). An explicit NULL means "expected no active
  -- room", and the check runs for it: a stale request that
  -- expected no room but finds one is rejected, instead of
  -- silently replacing the newer active room. The app passes
  -- p_expected_active_id explicitly at all four start call sites.
  if p_expected_active_id is distinct from '00000000-0000-0000-0000-000000000000'::uuid and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  -- Starter attribution is server-owned: the id must be in the
  -- catalog. A valid id proves selection, not actual play; play is
  -- what can_rate_starter checks.
  v_starter_id := nullif(btrim(coalesce(p_starter_id, '')), '');
  if v_starter_id is not null and not exists (select 1 from public.starters where id = v_starter_id) then
    raise exception 'Unknown starter.';
  end if;
  -- Sanctioned campaign-state changes (the guard trigger in phase 4
  -- rejects direct completed_at / party_id writes). Set the flag for
  -- the rest of this call and clear it before returning.
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null then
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
  insert into public.campaigns (name, owner_id, party_id, starter_id)
  values (btrim(p_name), auth.uid(), p_party_id, v_starter_id)
  returning id into v_new_id;
  insert into public.campaign_members (campaign_id, user_id, role)
  select v_new_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  -- Q4 companion carry (see the header of this function): copy the
  -- old room's active companions into the new room. Player
  -- characters are NOT copied here; each player brings their own
  -- character in through the app's carry-or-new prompt, as before.
  if v_old_campaign is not null then
    insert into public.characters (
      campaign_id, player, name, race, class, background, skills,
      level, hp, max_hp, ac, str, dex, con, int, wis, cha,
      gold, inventory, notes, image_url, attacks, spells, features,
      personality_traits, ideals, bonds, flaws, xp, alignment,
      temp_hp, hit_dice_used, death_save_successes, death_save_failures,
      dismissed, join_mode, user_id, status, slots_used, revision, spellbook,
      updated_at
    )
    select
      v_new_id, player, name, race, class, background, skills,
      level, hp, max_hp, ac, str, dex, con, int, wis, cha,
      gold, inventory, notes, image_url, attacks, spells, features,
      personality_traits, ideals, bonds, flaws, xp, alignment,
      temp_hp, hit_dice_used, death_save_successes, death_save_failures,
      false, join_mode, user_id, status, slots_used, revision, spellbook,
      now()
    from public.characters
    where campaign_id = v_old_campaign
      and left(player, 4) = 'npc_'
      and coalesce(dismissed, false) = false;
  end if;
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$;

-- ==================== move_character ====================
-- The owner check is now a plain per-room check (rooms rule,
-- 2026-12-04). You cannot move your character out of a room you
-- own into a different room, unless you transfer ownership or
-- delete the room first. The old exception (allowed when both
-- rooms were in the same party) is gone, because a party no
-- longer spans rooms. Everything else is unchanged.
create or replace function public.move_character(p_character_id uuid, p_target_campaign_id uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_owner uuid;
  v_old_campaign uuid;
  v_target_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  select user_id, campaign_id into v_owner, v_old_campaign
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only move your own character.';
  end if;
  if v_old_campaign = p_target_campaign_id then
    raise exception 'Your character is already in that campaign.';
  end if;
  select completed_at into v_target_completed
  from public.campaigns where id = p_target_campaign_id;
  if not found then
    raise exception 'That campaign does not exist.';
  end if;
  if v_target_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  if public.is_campaign_owner(v_old_campaign) then
    raise exception 'You own this campaign, so you cannot abandon it. Transfer ownership or delete the campaign first.';
  end if;
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  if exists (select 1 from public.quests where campaign_id = p_target_campaign_id and status = 'Active') then
    raise exception 'That campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  if exists (select 1 from public.quests where campaign_id = v_old_campaign and status = 'Active') then
    raise exception 'Your current campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
      join_mode = 'pending',
      status = 'pending',
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  if not exists (
    select 1 from public.characters
    where user_id = auth.uid()
      and campaign_id = v_old_campaign
      and id <> p_character_id
  ) then
    if not exists (
      select 1 from public.campaigns c
      where c.id = v_old_campaign
        and c.party_id is not null
        and public.is_party_member(c.party_id)
    ) then
      delete from public.campaign_members
      where campaign_id = v_old_campaign and user_id = auth.uid();
      update public.campaign_players set left_at = now()
      where campaign_id = v_old_campaign and user_id = auth.uid();
    end if;
  end if;
end;
$function$;

-- ==================== grants ====================
-- Project pattern: execute revoked from public and anon, granted
-- to authenticated, for every function rewritten above. CREATE OR
-- REPLACE preserves existing grants; this states them explicitly.
revoke execute on function public.leave_campaign(uuid) from public, anon;
grant execute on function public.leave_campaign(uuid) to authenticated;
revoke execute on function public.leave_party(uuid) from public, anon;
grant execute on function public.leave_party(uuid) to authenticated;
revoke execute on function public.remove_party_member(uuid, uuid) from public, anon;
grant execute on function public.remove_party_member(uuid, uuid) to authenticated;
revoke execute on function public.transfer_party_dm(uuid, uuid) from public, anon;
grant execute on function public.transfer_party_dm(uuid, uuid) to authenticated;
revoke execute on function public.join_campaign(uuid, text) from public, anon;
grant execute on function public.join_campaign(uuid, text) to authenticated;
revoke execute on function public.create_party_campaign(uuid, text, text, text, uuid) from public, anon;
grant execute on function public.create_party_campaign(uuid, text, text, text, uuid) to authenticated;
revoke execute on function public.move_character(uuid, uuid) from public, anon;
grant execute on function public.move_character(uuid, uuid) to authenticated;

-- Internal helper: NOT callable from the app. Execute revoked from
-- public and anon, and deliberately NOT granted to authenticated,
-- so only the SECURITY DEFINER functions in this file (which run
-- as the owner) can call it.
revoke execute on function public.vault_character_combat(uuid, uuid) from public, anon;

-- Verification (read-only; run after this file, before the app
-- deploy, and stop if any check fails):
--
-- 1. The functions are the new versions:
--    select proname, md5(pg_get_functiondef(oid)) from pg_proc
--    where proname in ('leave_campaign','leave_party',
--    'remove_party_member','transfer_party_dm','join_campaign',
--    'create_party_campaign','move_character',
--    'vault_character_combat') order by proname;
--    (Compare the hashes against the build report; kick_character
--    must be UNCHANGED: md5 2e0ad593ee2c0b5ac8f52144fd3dc46b.)
--
-- 2. The split still holds (each party, one unfinished campaign):
--    select p.name, count(c.id) as live_rooms
--    from public.parties p
--    left join public.campaigns c
--      on c.party_id = p.id and c.completed_at is null
--    group by p.id, p.name order by p.name;
