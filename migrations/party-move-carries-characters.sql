-- party-move-carries-characters.sql
-- Next campaign fix (2026-12-04): when a party moves to a new
-- campaign, the characters move with it.
--
-- Root cause: Nathan tapped "Next campaign" on the completed
-- couples campaign. The party moved to Dragon of Icespire Peak,
-- but Milo stayed in the completed campaign. create_party_campaign
-- copied only the NPC companions, not the player characters, and
-- the app's carry-or-new prompt offered only vault characters
-- (Nathan has vault characters, so the vault branch runs; the move
-- branch only fires for a single-character player). There was also
-- no manual path: move_character banned moving out of a room you
-- own, and Nathan owns the couples campaign.
--
-- 1. create_party_campaign: when the old room is finished, the
--    party's player characters are MOVED into the new room (not
--    copied), so there is no duplicate Milo. Only characters whose
--    owner is still in the party move (new-room membership comes
--    from party_members); a character belonging to someone who
--    left the party stays behind. Status and join_mode are left
--    as they are, so an approved character arrives approved and a
--    pending character arrives still pending (no auto-approval).
--    When the old room is NOT finished (the party is starting a
--    side campaign and the old room is only saved), the characters
--    stay behind and each player brings their own character in
--    through the app's carry-or-new prompt, as before.
-- 2. move_character: the owner ban is REMOVED entirely (Nathan,
--    2026-12-04). No one is ever hard locked in a campaign:
--    anyone, including the owner, can always move their own
--    character out of any campaign. The other guards stay: own
--    character only, target exists and is not finished, member of
--    the target, and both campaigns between missions. This gives
--    Nathan a path to move Milo into the already-created Dragon of
--    Icespire Peak campaign via the Characters tab, without a
--    one-off data script. Review fixes (2026-12-04): the
--    membership cleanup at the end is skipped for an owner, so a
--    move can never trip block_last_owner_leave or orphan
--    campaigns.owner_id; a vault character cannot enter through a
--    move (it goes through the vault bring-in for a fresh slot);
--    and a player who already has a character in the target gets
--    a clear error instead of a unique-key failure.
--
-- Run in the Supabase SQL editor. No app change in this file.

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
-- Player carry (2026-12-04, Next campaign fix): when the old room
-- is finished, the party's player characters MOVE into the new
-- room with the party. This is a move, not a copy, so there is no
-- duplicate Milo. Only characters whose owner is still in the
-- party move, and status and join_mode are left as they are, so
-- an approved character arrives approved and a pending character
-- arrives still pending (no auto-approval). When the old room is
-- not finished, the characters stay behind and the prompt handles
-- it, as before.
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
  -- characters are handled by the player carry below: they move
  -- (not copy) when the old room is finished, and stay behind
  -- with the prompt when it is not.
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
  -- Player carry (2026-12-04, Next campaign fix): when the old
  -- room is finished, the party's player characters move into the
  -- new room with the party. This is a MOVE, not a copy, so there
  -- is no duplicate Milo: the character leaves the finished room
  -- and continues in the new one, part of the party, with its
  -- sheet intact. Dismissed (benched) player characters stay
  -- behind, the same as dismissed companions. When the old room
  -- is NOT finished, the characters stay behind and each player
  -- brings their own character in through the app's carry-or-new
  -- prompt, as before.
  -- Only characters whose owner is still in the party move: new
  -- room membership comes from party_members, so a character
  -- belonging to someone who left the party, was kicked, or
  -- joined the old room outside the party stays behind. Moving
  -- it would put it in a room its owner is not a member of, where
  -- the owner could not read it or move it back out.
  -- Status and join_mode are left exactly as they are, so an
  -- approved character arrives approved and a pending character
  -- arrives still pending (no auto-approval: a pending character
  -- is still waiting on a DM decision, and the new room's DM
  -- approves it there). Only campaign_id and updated_at change,
  -- which is inside the app.character_move allow-list.
  -- The old room may have been finished by this very call
  -- (p_old_action = 'end'), so re-read completed_at instead of
  -- trusting the value read at the top of the function.
  if v_old_campaign is not null then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
  end if;
  if v_old_campaign is not null and v_old_completed is not null then
    -- Sanctioned character move: set the flag the update triggers
    -- need (block_campaign_move and block_character_stat_change),
    -- then clear it.
    -- force_character_pending does not fire on UPDATE (it is
    -- INSERT-only), so nothing resets the status.
    perform set_config('app.character_move', '1', true);
    update public.characters
    set campaign_id = v_new_id,
        updated_at = now()
    where campaign_id = v_old_campaign
      and left(player, 4) is distinct from 'npc_'
      and coalesce(dismissed, false) = false
      and user_id in (select user_id from public.party_members where party_id = p_party_id);
    perform set_config('app.character_move', '', true);
  end if;
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$;

-- ==================== move_character ====================
-- No hard lock (Nathan, 2026-12-04): anyone, including the owner,
-- can always move their own character out of any campaign. The
-- owner ban ("You own this campaign, so you cannot abandon it.
-- Transfer ownership or delete the campaign first.") is REMOVED
-- entirely, not merely relaxed for finished rooms. A finished room
-- has nothing to abandon, and an unfinished room keeps its owner:
-- moving a character does not remove the owner's campaign
-- membership or owner_id. The membership cleanup at the end is
-- skipped for an owner (campaigns.owner_id or the owner role in
-- campaign_members; the two can drift, so both are checked), so
-- the room is never left ownerless by a move and the cleanup can
-- never trip block_last_owner_leave. Everything else is
-- unchanged: own character only, target exists and is not
-- finished, member of the target, and both campaigns between
-- missions. Two more guards, both from the 2026-12-04 review:
-- a vault character (no campaign) cannot enter through a move,
-- it goes through the vault bring-in so it gets a fresh player
-- slot; and a player who already has a character in the target
-- cannot move another one in (one character per campaign, and the
-- slot would collide with the unique (campaign_id, player) key).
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
  if v_old_campaign is null then
    raise exception 'Use the vault to bring that character in.';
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
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  if exists (select 1 from public.quests where campaign_id = p_target_campaign_id and status = 'Active') then
    raise exception 'That campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  if exists (select 1 from public.quests where campaign_id = v_old_campaign and status = 'Active') then
    raise exception 'Your current campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  if exists (select 1 from public.characters where campaign_id = p_target_campaign_id and user_id = auth.uid()) then
    raise exception 'You already have a character in that campaign.';
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
      join_mode = 'pending',
      status = 'pending',
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  -- Membership cleanup. If the mover has no other character left
  -- in the old campaign and is not staying via the party, their
  -- campaign membership ends. But never for an owner: deleting an
  -- owner's membership would trip block_last_owner_leave when
  -- they are the sole owner (and the whole move would roll back),
  -- or orphan campaigns.owner_id when another owner exists.
  -- Moving a character never removes the owner's membership or
  -- owner_id. Owner means campaigns.owner_id or the owner role in
  -- campaign_members; the two can drift, so both are checked.
  if not public.is_campaign_owner(v_old_campaign)
    and not exists (select 1 from public.campaigns where id = v_old_campaign and owner_id = auth.uid()) then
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
  end if;
end;
$function$;

-- ==================== grants ====================
-- Project pattern: execute revoked from public and anon, granted
-- to authenticated, for every function rewritten above. CREATE OR
-- REPLACE preserves existing grants; this states them explicitly.
revoke execute on function public.create_party_campaign(uuid, text, text, text, uuid) from public, anon;
grant execute on function public.create_party_campaign(uuid, text, text, text, uuid) to authenticated;
revoke execute on function public.move_character(uuid, uuid) from public, anon;
grant execute on function public.move_character(uuid, uuid) to authenticated;

-- Verification (read-only; run after this file, before the app
-- deploy, and stop if any check fails):
--
-- 1. The functions are the new versions:
--    select proname, md5(pg_get_functiondef(oid)) from pg_proc
--    where proname in ('create_party_campaign', 'move_character')
--    order by proname;
--    (Compare the hashes against the build report; kick_character
--    must be UNCHANGED: md5 2e0ad593ee2c0b5ac8f52144fd3dc46b.)
--
-- 2. The owner ban is gone from move_character (the raise is gone;
--    is_campaign_owner is still used, but only in the cleanup
--    guard that SKIPS an owner, never to block a move):
--    select pg_get_functiondef(oid) like '%cannot abandon it%'
--    from pg_proc where proname = 'move_character';
--    (Must return false.)
--
-- 3. The player carry is in create_party_campaign, with the
--    party-members filter and no unconditional approval:
--    select pg_get_functiondef(oid) like '%Player carry%'
--    from pg_proc where proname = 'create_party_campaign';
--    (Must return true.)
--    select pg_get_functiondef(oid) like '%party_members where party_id = p_party_id%'
--    from pg_proc where proname = 'create_party_campaign';
--    (Must return true.)
--    select pg_get_functiondef(oid) like '%status = ''approved''%'
--    from pg_proc where proname = 'create_party_campaign';
--    (Must return false: status is left as-is, no auto-approval.)
--
-- 4. The move guards are in move_character:
--    select pg_get_functiondef(oid) like '%Use the vault to bring that character in.%'
--    from pg_proc where proname = 'move_character';
--    (Must return true: vault characters cannot enter via a move.)
--    select pg_get_functiondef(oid) like '%You already have a character in that campaign.%'
--    from pg_proc where proname = 'move_character';
--    (Must return true.)
--
-- 5. No stale overloads (one row each; a second overload would
--    make a four-argument create_party_campaign call ambiguous):
--    select oid::regprocedure from pg_proc where proname = 'create_party_campaign';
--    select oid::regprocedure from pg_proc where proname = 'move_character';
--
-- 6. The party is still split correctly (each party, one
--    unfinished campaign) and Milo is still in the completed
--    couples campaign until Nathan moves him:
--    select c.name, c.completed_at from public.campaigns c
--    order by c.created_at desc limit 5;
--    select name, campaign_id, status from public.characters
--    where name = 'Milo Thornwhistle';
