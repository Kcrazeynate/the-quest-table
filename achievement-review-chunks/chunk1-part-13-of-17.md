gn_id mirror UPDATE moves
  -- here, after phase R and before phase E, so the switch locks
  -- every seated character row BEFORE taking any recipient
  -- advisory lock. It changes only campaign_id / updated_at
  -- (companions sit at the table, approved Q6: no copy), so the
  -- stats trigger emits nothing for it.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = v_new_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  perform public.achievement_pre_lock_story_switch_emitters(
    v_old_campaign, p_party_id);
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
  insert into public.campaign_members (campaign_id, user_id, role)
  select v_new_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  -- Companions sit at the table (approved Q6): no copy. Seated
  -- characters are already there; the campaign_id mirror moved
  -- above, before phase E (twelfth hold review, 2026-12-07).
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$;

drop function if exists public.set_party_active_campaign(uuid, uuid, text);
-- (Phase B dropped the old 3-arg signature; IF EXISTS keeps this
-- re-runnable on a schema where it is already gone.)

CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  -- Party lock first (the one lock order), then every authority and
  -- destination check under the lock: a DM handoff or story change
  -- while waiting must not let a stale switch through. Earlier draft
  -- checked DM only before the lock; that fix had not landed.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), destination CHECK BEFORE any destination
  -- lock: verify the supplied campaign belongs to this locked
  -- party and is not finished, with a plain read (no row lock).
  -- The seventh-hold helper locked the destination first and
  -- checked it after, so a switch to another party's campaign
  -- took a row lock outside this party's chain.
  perform public.achievement_check_story_switch_destination(
    p_campaign_id, p_party_id);
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase R: lock BOTH campaign rows (old + new).
  perform public.achievement_pre_lock_story_switch_rows(
    v_old_campaign, p_campaign_id);
  -- CHANGE (eighth hold review, 2026-12-06) — destination
  -- RE-CHECK under the lock: the row may have moved or finished
  -- between the plain read above and the lock. The second call
  -- reads the locked row, so a stale check cannot let a moved
  -- campaign through.
  perform public.achievement_check_story_switch_destination(
    p_campaign_id, p_party_id);
  -- CHANGE (twelfth hold review, 2026-12-07) — MIRROR BEFORE
  -- PHASE E (§5c (3b)): the campaign_id mirror UPDATE moves
  -- here, after phase R + the destination re-check and before
  -- phase E, so the switch locks every seated character row
  -- BEFORE taking any recipient advisory lock. It changes only
  -- campaign_id / updated_at, so the stats trigger emits
  -- nothing for it. (A later raise in this RPC rolls the whole
  -- transaction back, so a doomed mirror persists nothing.)
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_campaign_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase E: emitter lock + the full recipient
  -- union BEFORE the completed_at UPDATE below (the first emitter
  -- in this transaction) and before the parties UPDATE at the end
  -- (the activation emitter). The new campaign row is locked by
  -- phase R above, so the activation trigger's first_started_at
  -- UPDATE runs on an already-locked row.
  perform public.achievement_pre_lock_story_switch_emitters(
    v_old_campaign, p_party_id);
  -- An 'end' confirmation must name the story it expected to end,
  -- same stale-check shape as create_party_campaign, so an old
  -- confirmation cannot end a newer story. The argument is required
  -- for 'end': omitting it (nil UUID default) is an error, not a
  -- skip; explicit NULL means the confirmation expected no active
  -- story. Phase B already blocks old writers, so no exception.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_old_action = 'end'
     and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null and v_old_campaign is distinct from p_campaign_id then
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
  update public.parties set active_campaign_id = p_campaign_id where id = p_party_id;
  -- Bring the party into the room it is now in. A member who joined
  -- while the party had no current room is in the party but in no
  -- room; without this they would stay out of the saved room.
  insert into public.campaign_members (campaign_id, user_id, role)
  select p_campaign_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$;


-- --- §5e. set_campaign_complete: party-first lock (tenth hold review,
--       2026-12-07) ---------------------------------------------------
-- set_campaign_complete, replaced VERBATIM from
-- migrations/phase4-parties.sql (the deployed body, including its
-- comments) plus the CHANGE below — and ONLY that change. The
-- delimiter changed from $$ to $function$ for consistency with
-- the rest of this file (a delimiter is not part of the function
-- body — pg_get_functiondef never shows it — so the Step 0b diff
-- ignores it). Re-diff this section against phase4-parties.sql
-- before running — the copy drifts, and a drifted line elsewhere
-- in the body is exactly what the §6 post-check cannot see (same
-- lesson as §5b / profile-friends.sql). The capture-and-diff is a
-- GATE BEFORE this chunk runs on the clone (app-diff Step 0b).
-- EXPECTED DIFF — anything else is drift: (a) the declare block
-- gains v_party / v_locked_party; (b) the party-first lock block
-- (plain party read, party FOR UPDATE, party re-read under the
-- lock, fail closed on a move) before the completed_at UPDATE;
-- (c) the completed_at UPDATE gains coalesce(completed_at,
-- now()) so a repeat completion preserves the original
-- timestamp (fourteenth hold review, 2026-12-07).
-- Grants: unchanged (CREATE OR REPLACE preserves them; the
-- authenticated grant lives in the ACL manifests, as for §5c/§5d).
-- Behaviour is unchanged apart from lock order and ONE timestamp
-- rule (fourteenth hold review, 2026-12-07): a repeat completion
-- (p_complete true on an already-completed campaign) PRESERVES
-- the original completed_at instead of stamping now() again.
-- The completion trigger already returns early on an already-set
-- value, so no second event or snapshot fires either way — but
-- re-stamping the timestamp while suppressing the event was a
-- lie in the stored data, and the switch-wins probe's "losing
-- manual completion is a no-op" expectation was false against
-- the deployed body. Un-completing (p_complete false) still
-- clears completed_at to null, as before.
-- Other completion paths, for the record (tenth hold review):
-- auto-complete is party-first already — set_quest_status locks
-- party, then campaign, then quest before the UPDATE that fires
-- the quest trigger, and the quest trigger chain-locks before
-- any emitter; maybe_auto_complete_campaign's campaign FOR UPDATE
-- is a re-entrant upgrade on that already-locked row. The switch
-- RPCs' end flow is phase-R locked (§5c/§5d). A direct
-- privileged/SQL-editor UPDATE of completed_at is NOT a
-- supported app path: the operator must lock the party first,
-- manually — the migration cannot order a write it never sees.
create or replace function public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_locked_party uuid;
begin
  if auth.uid() is null then
    raise exception 'set_campaign_complete requires a signed-in user.';
  end if;
  if not public.is_campaign_owner(p_campaign_id)
     and not public.is_admin()
     and not exists (
       select 1 from public.campaigns
       where id = p_campaign_id and owner_id = auth.uid()
     ) then
    raise exception 'Only the campaign owner can change this.';
  end if;
  -- CHANGE (tenth hold review, 2026-12-07) — PARTY-FIRST lock
  -- order before the completed_at UPDATE: the deployed body
  -- updated the campaign row with no party lock at all, so the
  -- campaign_completed trigger (which calls
  -- achievement_pre_lock_campaign_chain() AFTER the update)
  -- asked for the party row while already holding the campaign
  -- row — the reverse of the switch RPCs, which take party
  -- first, then campaign. Lock the party FOR UPDATE here, then
  -- re-read the campaign's party under the lock (a move between
  -- the plain read and the lock fails closed); the UPDATE below
  -- then runs on an already party-locked campaign, and the
  -- trigger's chain-helper call is a re-entrant no-op. A
  -- campaign with no party (v_party null) has no party row to
  -- lock and updates as before. The post-UPDATE 'Campaign not
  -- found' check from the deployed body is kept.
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
    select party_id into v_locked_party from public.campaigns where id = p_campaign_id;
    if v_locked_party is distinct from v_party then
      raise exception 'That campaign just moved. Try again.';
    end if;
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns
  set completed_at = case when p_complete then coalesce(completed_at, now()) else null end
  where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$;

-- --- §5f. Spell RPCs: campaign lock before the character lock
--       (tenth hold review, 2026-12-07) ------------------------------
-- spend_spell_slot + log_cantrip_cast + log_ritual_cast, replaced
-- VERBATIM from migrations/table-model-phase-b.sql (the deployed
-- bodies, including their comments) plus the CHANGE below in each
-- — and ONLY that change. Re-diff this section against
-- table-model-phase-b.sql before running — the copy drifts, and a
-- drifted line elsewhere in a body is exactly what the §6
-- post-check cannot see (same lesson as §5b / profile-friends.sql).
-- The capture-and-diff is a GATE BEFORE this chunk runs on the
-- clone (app-diff Step 0b).
-- EXPECTED DIFF (all three) — anything else is drift: (a) the
-- campaign FOR UPDATE block (guarded on v_campaign not null)
-- between the party lock and the character lock. The deployed
-- bodies already lock party FOR UPDATE before the character
-- FOR UPDATE (verified in table-model-phase-b.sql, 2026-12-07:
-- the unloc