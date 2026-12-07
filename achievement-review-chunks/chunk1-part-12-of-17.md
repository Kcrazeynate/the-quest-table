character
--     row and waits for the recipient lock, while the switch
--     held the recipient lock (phase E) and waited on the
--     character (its mirror UPDATE, then after phase E). With
--     the mirror before phase E the two serialize on the
--     character row instead: whichever transaction locks the
--     character first wins it, the other waits, and no advisory
--     lock is ever held across a character wait.
-- The phases are separate because create_party_campaign's new row
-- does not exist when the transaction starts: the seventh-hold
-- single helper took the emitter lock + recipient locks with a
-- NULL destination, before the INSERT created (and locked) the new
-- row — emitter locks before the source row existed. Now phase R
-- locks the old row, the INSERT creates and locks the new row,
-- phase E follows, and only then does the old campaign's
-- completed_at UPDATE fire the completion emitter. In
-- set_party_active_campaign the destination is VERIFIED before
-- phase R locks it (check, lock, re-check under lock — see
-- achievement_check_story_switch_destination): locking a
-- destination that belongs to another party would take a row
-- lock outside this party's chain.
-- The two start RPCs (§5c/§5d) call the phase helpers at the
-- points the protocol names, BEFORE any write that can emit:
-- the old campaign's completion emitter fires from the
-- completed_at UPDATE, and the activation emitter fires from the
-- parties UPDATE -- both AFTER the pre-lock. A concurrent
-- end-and-switch in another transaction takes the same rows in the
-- same order, so the two cannot deadlock, and no transaction can
-- reach a single-recipient emitter first: every emitter in the
-- chain re-acquires locks these helpers already hold (advisory
-- xact locks are re-entrant; row locks are held to commit).
-- Quest chain, for the record: set_quest_status UPDATEs the quest
-- row, the quest trigger locks the campaign row FOR UPDATE
-- (eighth hold review, 2026-12-06), and only then do the
-- quest_done / campaign_completed triggers emit (emitter lock,
-- then recipients ascending) — source-row locks first, emitters
-- after, in every chain. The nested auto-complete UPDATE re-locks
-- the already-locked campaign row.
-- The seventh-hold single helper achievement_pre_lock_story_switch
-- (uuid, uuid, uuid) is RETIRED by the eighth hold review: it
-- took phase R and phase E together, which is exactly what put
-- emitter locks before the new row in create. It is dropped below
-- so a stale copy can never be called; the §6 post-check asserts
-- it does not exist and that both RPCs call the two phase helpers.
-- Phase R: source-row locks only. No advisory lock is taken here,
-- so this phase can run before the new campaign row exists.
create or replace function public.achievement_pre_lock_story_switch_rows(
  p_old_campaign uuid, p_new_campaign uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- (2) old campaign row, even when already completed.
  if p_old_campaign is not null then
    perform 1 from public.campaigns where id = p_old_campaign for update;
  end if;
  -- (3) new campaign row, when it already exists (set path, or the
  -- row create just inserted — the INSERT already locked it, and
  -- this re-acquires the same lock in the same transaction).
  if p_new_campaign is not null then
    perform 1 from public.campaigns where id = p_new_campaign for update;
  end if;
end;
$function$;

-- Phase E: emitter lock, then the full recipient union: old
-- campaign members (completion recipients) + party members
-- (activation roster), ascending. achievement_lock_recipients
-- takes the emitter lock first, then each recipient. Call only
-- AFTER phase R has locked every source row the emitters touch —
-- in create, after the INSERT; in set, after the destination has
-- been verified and locked.
create or replace function public.achievement_pre_lock_story_switch_emitters(
  p_old_campaign uuid, p_party_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.achievement_lock_recipients(
    array(select user_id from (
      select user_id from public.campaign_members
       where campaign_id = p_old_campaign
      union
      select user_id from public.party_members
       where party_id = p_party_id
    ) s order by user_id));
end;
$function$;

-- Destination verification for set_party_active_campaign (eighth
-- hold review, 2026-12-06). Plain read, NO row lock: the caller
-- runs this BEFORE phase R locks the destination, then runs it
-- AGAIN after phase R (the second read sees the locked row, so a
-- move or completion between the plain read and the lock is
-- caught). Raises unless the campaign exists, belongs to the
-- locked party, and is not finished. The RPC keeps no other copy
-- of these checks: this helper is the check, called twice.
create or replace function public.achievement_check_story_switch_destination(
  p_campaign_id uuid, p_party_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_completed timestamptz;
begin
  select party_id, completed_at into v_party, v_completed
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is distinct from p_party_id then
    raise exception 'That campaign is not in this party.';
  end if;
  if v_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
end;
$function$;

drop function if exists public.achievement_pre_lock_story_switch(uuid, uuid, uuid);

revoke all on function public.achievement_pre_lock_story_switch_rows(uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.achievement_pre_lock_story_switch_emitters(uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.achievement_check_story_switch_destination(uuid, uuid)
  from public, anon, authenticated;

-- --- §5d. Start RPCs, rewritten (seventh hold review, 2026-12-06;
--       two-phase pre-lock + reorder by the eighth, 2026-12-06) --------
-- create_party_campaign + set_party_active_campaign, replaced
-- VERBATIM from migrations/table-model-phase-b.sql (the deployed
-- bodies, including their comments) plus the CHANGEs below — and
-- ONLY those changes. Re-diff this section against
-- table-model-phase-b.sql before running — the copy drifts, and a
-- drifted line elsewhere in the body is exactly what the §6
-- post-check cannot see (same lesson as §5b / profile-friends.sql).
-- The capture-and-diff is a GATE BEFORE this chunk runs on the
-- clone (app-diff Step 0b), not a check under 'Apply chunk 1'.
-- EXPECTED DIFF (eighth hold review, 2026-12-06) — anything else
-- in the diff is drift, not a CHANGE:
--   create_party_campaign: (a) the phase-R pre-lock call after the
--     party lock + DM check (old campaign row only — the new row
--     does not exist yet); (b) the INSERT of the new campaign
--     MOVED ABOVE the old campaign's completed_at block, so the
--     new row exists and is locked before any emitter fires;
--     (c) the phase-R re-lock of the new row + the phase-E call
--     between the INSERT and the completed_at block; (d) the
--     campaign_id mirror UPDATE moved to between the phase-R
--     re-lock and the phase-E call (twelfth hold review,
--     2026-12-07) — it was after the campaign_members insert.
--   set_party_active_campaign: (a) the destination check
--     (achievement_check_story_switch_destination) BEFORE the
--     phase-R lock; (b) the phase-R call; (c) the destination
--     re-check under the lock; (c2) the campaign_id mirror UPDATE
--     moved to between the re-check and the phase-E call
--     (twelfth hold review, 2026-12-07) — it was after the
--     campaign_members insert; (d) the phase-E call. The
--     destination read + its three checks now live ONLY in the
--     check helper, called twice — the inline read/check block
--     from Phase B is gone, not duplicated.
-- Grants: unchanged from Phase B (see the end of each function).
-- Behaviour is unchanged apart from lock order: same signatures,
-- same defaults, same errors, same writes, same return values.
CREATE OR REPLACE FUNCTION public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL::text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- Recheck DM after the lock: a handover may have run while waiting.
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  -- Authorization after the lock, fail closed: a NULL result cannot
  -- pass, and the check sees the locked state, not a pre-lock one.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  -- CHANGE (seventh hold review, 2026-12-06; TWO PHASES by the
  -- eighth, 2026-12-06) — canonical lock protocol (§5c), phase R:
  -- lock the OLD campaign row only, BEFORE any write that can
  -- emit. NO advisory lock is taken here: the new campaign row
  -- does not exist yet, so phase E (emitter lock + recipients)
  -- cannot run until after the INSERT below. The old single
  -- helper took phase E here with a NULL destination — emitter
  -- locks before the new row existed.
  perform public.achievement_pre_lock_story_switch_rows(
    v_old_campaign, null);
  -- Stale-start check: reject a request whose view of the active
  -- campaign no longer matches the locked row. The default for
  -- p_expected_active_id is the nil UUID
  -- '00000000-0000-0000-0000-000000000000', which can never be a
  -- real campaign id (ids are gen_random_uuid) and means "not
  -- provided". For p_old_action='end' omission now raises (same
  -- mandatory-confirmation rule as set_party_active_campaign; Phase
  -- B blocks old writers at cutover, so no exception). An explicit
  -- NULL means "expected no active
  -- room", and the check runs for it: a stale request that
  -- expected no room but finds one is rejected, instead of
  -- silently replacing the newer active room. The app passes
  -- p_expected_active_id explicitly at all four start call sites.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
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
  -- CHANGE (eighth hold review, 2026-12-06) — MOVED: the INSERT
  -- runs BEFORE the old campaign's completed_at block below. In
  -- Phase B the completion UPDATE came first, so the completion
  -- emitter fired before the new campaign row existed. The INSERT
  -- takes the new row's lock, and the phase-R re-lock + phase-E
  -- calls below complete the canonical order before any emitter
  -- fires. (An exception in the block below rolls the whole
  -- transaction back, so the early INSERT persists nothing on
  -- failure.)
  insert into public.campaigns (name, owner_id, party_id, starter_id)
  values (btrim(p_name), auth.uid(), p_party_id, v_starter_id)
  returning id into v_new_id;
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase R for the new row + phase E: the new row
  -- now exists and is locked (this re-acquires its lock); then the
  -- emitter lock + the full recipient union (old campaign members
  -- + party members, ascending) BEFORE the completed_at UPDATE
  -- below (the first emitter in this transaction) and before the
  -- parties UPDATE at the end (the activation emitter).
  perform public.achievement_pre_lock_story_switch_rows(
    null, v_new_id);
  -- CHANGE (twelfth hold review, 2026-12-07) — MIRROR BEFORE
  -- PHASE E (§5c (3b)): the campai