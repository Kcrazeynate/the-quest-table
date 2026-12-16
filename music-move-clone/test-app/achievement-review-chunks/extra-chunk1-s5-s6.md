EXCERPT — chunk 1, §5–§6 (lines 2803–4581 of achievement-tracker-wave1-chunk1.sql).
Sent for the static re-check the sixteenth reviewer offered: dismissed-gold fix,
membership_created write, v_def_new accumulation, two-phase pre-lock, §6 post-check.
Verbatim file text below this header; NOT part of the four-file submission.

-- --- §5b. respond_campaign_invite: membership-created flag + sorted locks
-- ============================================================================
-- Fourth hold review (2026-12-06). This section REPLACES
-- public.respond_campaign_invite(uuid, boolean) from
-- migrations/profile-friends.sql. It is a VERBATIM COPY of that
-- function with exactly three additions, marked CHANGE below:
--   (1) v_party_inserted + GET DIAGNOSTICS after the party_members
--       INSERT, and membership_created on the invite UPDATE — the
--       actual INSERT result the invite trigger reads (§5).
--   (2) Upfront advisory locks for {joiner, inviter} in ascending
--       user_id order, taken after the party + campaign row locks
--       and before any insert — the whole-transaction lock order
--       (see the header LOCK ORDER note).
--   (3) Nothing else. Every other line is profile-friends.sql as
--       it stands on 2026-12-06.
-- DRIFT WARNING: this copy will rot if profile-friends.sql's
-- respond_campaign_invite is ever edited without carrying the
-- CHANGE lines with it. Before this chunk runs, RE-DIFF this
-- function against profile-friends.sql and reconcile any drift
-- first; a stale copy silently reverts a later fix. The re-diff
-- is the capture-and-diff GATE (app-diff Step 0b): it runs
-- BEFORE this chunk, on the refreshed clone, not under
-- 'Apply chunk 1'. The §6
-- post-check asserts the live function definition contains
-- 'membership_created', so a chunk run over a drifted copy that
-- dropped the flag fails loudly instead of silently. Future edits
-- to respond_campaign_invite must be made in BOTH places (or,
-- preferably, the function moved back to a single home and this
-- section deleted — see the open judgment call in the design doc).
create or replace function public.respond_campaign_invite(p_invite_id uuid, p_accept boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_campaign uuid;
  v_to uuid;
  v_from uuid;
  v_created timestamptz;
  v_party uuid;
  v_party_first uuid;
  v_owner uuid;
  v_completed timestamptz;
  v_active uuid;
  -- CHANGE (1): rows actually inserted by the party_members INSERT
  -- below (1 = this acceptance created the membership, 0 = the
  -- joiner was already a member and ON CONFLICT DO NOTHING
  -- inserted nothing).
  v_party_inserted integer := 0;
begin
  if auth.uid() is null then
    raise exception 'respond_campaign_invite requires a signed-in user.';
  end if;
  select campaign_id, to_user_id, from_user_id, created_at into v_campaign, v_to, v_from, v_created
  from public.campaign_invites where id = p_invite_id for update;
  if not found then
    raise exception 'Campaign invite not found.';
  end if;
  if v_to <> auth.uid() then
    raise exception 'Only the player it was sent to can answer it.';
  end if;
  if exists (select 1 from public.campaign_invites where id = p_invite_id and status <> 'pending') then
    raise exception 'That campaign invite was already answered.';
  end if;
  if p_accept then
    -- Re-check everything at accept time. The invite may be old,
    -- the DM role may have moved, or the room may have finished
    -- or changed since it was sent. Any failure raises here, so
    -- nothing is inserted.
    if v_created < now() - interval '14 days' then
      raise exception 'That invite has expired. Ask the host to send a fresh one.';
    end if;
    -- Lock order is party first, then campaign, the same order
    -- join_party uses. Locking the campaign first and the party
    -- after would deadlock against it. Read the party id first
    -- (plain read, just to know which party to lock).
    select party_id into v_party
    from public.campaigns where id = v_campaign;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- Remember which party was locked, so the re-read below can
    -- tell whether the campaign moved to a different party.
    v_party_first := v_party;
    if v_party is not null then
      select active_campaign_id into v_active
      from public.parties where id = v_party for update;
      if not found then
        raise exception 'Party not found.';
      end if;
    end if;
    -- Now lock the campaign row and re-read the room state from
    -- it. The party id is overwritten with the re-read value for
    -- the inserts below.
    select owner_id, party_id, completed_at into v_owner, v_party, v_completed
    from public.campaigns where id = v_campaign for update;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- If the campaign moved to a different party between the two
    -- reads, the active room was read from the old party and is
    -- meaningless. Fail safe and make the caller try again.
    if v_party is distinct from v_party_first then
      raise exception 'The campaign changed. Try again.';
    end if;
    -- The inviter must still have host rights. is_campaign_dm and
    -- is_party_dm check the caller, so the same rule is written
    -- out here for the inviter (v_from): the campaign owner, a
    -- campaign owner/dm role, or the party DM.
    if not (v_owner = v_from
         or exists (select 1 from public.campaign_members
                    where campaign_id = v_campaign and user_id = v_from and role in ('owner', 'dm'))
         or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = v_from and role = 'dm'))) then
      raise exception 'The host no longer runs this campaign. Ask them to send a fresh invite.';
    end if;
    if v_completed is not null then
      raise exception 'That campaign is finished.';
    end if;
    -- The room must still be the one the party is playing. The
    -- active room was read from the locked party row above, so it
    -- cannot have moved between the check and the inserts.
    if v_party is not null then
      if v_active is distinct from v_campaign then
        raise exception 'That campaign is no longer the one the party is playing.';
      end if;
    end if;
    -- CHANGE (2) — whole-transaction advisory lock order. The
    -- emitter lock comes FIRST (sixth hold review, 2026-12-06):
    -- this transaction emits for two users, and the emitter lock
    -- is what orders it against every other multi-recipient
    -- transaction before either per-user lock is taken.
    perform public.achievement_acquire_emitter_lock();
    -- CHANGE (2) — whole-transaction advisory lock order. This
    -- transaction is about to emit for TWO users in a fixed,
    -- unsorted order: the party_members INSERT below fires the
    -- table_joined trigger (locks the JOINER), and the invite
    -- UPDATE after it fires the invite_accepted trigger (locks
    -- the INVITER). When joiner > inviter that is a descending
    -- lock order. Take BOTH advisory locks up front, in ascending
    -- user_id order, HERE — after the party + campaign row locks
    -- above (so the party-first row-lock order shared with
    -- join_party is preserved) and before any insert. The
    -- triggers' recorder calls then re-acquire already-held locks
    -- (advisory xact locks are re-entrant), so the transaction's
    -- lock order is sorted throughout. Same key format as
    -- record_achievement_event ('achievement:<user_id>').
    perform pg_advisory_xact_lock(hashtext('achievement:' || least(v_to, v_from)::text));
    perform pg_advisory_xact_lock(hashtext('achievement:' || greatest(v_to, v_from)::text));
    -- They go right into the campaign AND the party (both). The
    -- character they bring still needs DM approval through the
    -- existing pending flow; nothing here touches characters.
    -- The insert counter is reset here, immediately before the
    -- inserts it measures (sixth hold review, 2026-12-06): the
    -- UPDATE below must only ever write THIS acceptance's result,
    -- never a value left over from an earlier path in the call.
    v_party_inserted := 0;
    insert into public.campaign_members (campaign_id, user_id, role)
    values (v_campaign, auth.uid(), 'player')
    on conflict (campaign_id, user_id) do nothing;
    if v_party is not null then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
      -- CHANGE (1): the actual insert result. 1 = this acceptance
      -- created the membership; 0 = ON CONFLICT DO NOTHING (the
      -- joiner was already a member — e.g. joined by code first).
      get diagnostics v_party_inserted = row_count;
    end if;
    update public.campaign_invites
    set status = 'accepted', responded_at = now(),
        membership_created = (v_party_inserted > 0)
    where id = p_invite_id;
  else
    update public.campaign_invites
    set status = 'declined', responded_at = now(),
        membership_created = false
    where id = p_invite_id;
  end if;
  return true;
end;
$function$;

-- Grants unchanged from profile-friends.sql: authenticated only.
revoke execute on function public.respond_campaign_invite(uuid, boolean) from public, anon;
grant execute on function public.respond_campaign_invite(uuid, boolean) to authenticated;

-- --- §5c. Story-switch pre-lock (seventh hold review, 2026-12-06;
--       TWO PHASES by the eighth, 2026-12-06) ----
-- THE CANONICAL LOCK PROTOCOL for a story switch. One order, across
-- the whole RPC + trigger chain, taken BEFORE the first emitter in
-- the transaction can fire, in TWO PHASES:
--   Phase R (source rows only, NO advisory locks):
--     (1) party row FOR UPDATE (id order when several parties);
--     (2) OLD campaign row FOR UPDATE (even when already completed --
--         the lock is about ORDER, not about the event);
--     (3) NEW campaign row FOR UPDATE when it already exists.
--   Phase E (advisory locks):
--     (4) the emitter lock (achievement_acquire_emitter_lock);
--     (5) every recipient in ascending user_id order.
--   (3b) CHARACTER MIRROR BEFORE PHASE E (twelfth hold review,
--     2026-12-07): the switch RPCs' ONLY character write is the
--     campaign_id mirror UPDATE (seated characters move to the new
--     story). It runs AFTER phase R and BEFORE phase E, in both
--     RPCs — so a switch never holds a recipient advisory lock
--     while waiting on a character row. The mirror changes ONLY
--     campaign_id / updated_at, so the stats trigger fires but
--     emits nothing (level, gold, dismissed, player all
--     unchanged), and it cannot emit before the emitter lock
--     exists. The remaining cycle the eleventh hold left open
--     was exactly this: a direct stat update holds the character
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
  -- PHASE E (§5c (3b)): the campaign_id mirror UPDATE moves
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
-- the unlocked seat read, the parties FOR UPDATE, then the
-- characters FOR UPDATE, in all three) — the missing lock was
-- the CAMPAIGN row, which the trigger used to take after the
-- character was already held. Grants: unchanged (CREATE OR
-- REPLACE preserves them; the authenticated grants live in the
-- ACL manifests, as for §5c/§5d). Behaviour is unchanged apart
-- from lock order: same signatures, same defaults, same errors,
-- same writes, same return values.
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
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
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
$function$;

CREATE OR REPLACE FUNCTION public.log_cantrip_cast(p_character_id uuid, p_spell text)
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
  v_change_id uuid;
begin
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
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select id, party_id, user_id, revision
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

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'cantrip',
      'Cast ' || p_spell || ' (cantrip)',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$;

CREATE OR REPLACE FUNCTION public.log_ritual_cast(p_character_id uuid, p_spell text)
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
  v_change_id uuid;
begin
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
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select id, party_id, user_id, revision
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

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'ritual',
      'Cast ' || p_spell || ' as a ritual',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$;

-- --- Ratings / reviews -------------------------------------------------------
-- campaign_ratings: review only (five_star_story is about stories).
-- story_ratings: review for the rater + rating_received for the author,
-- emitted ONLY for a first QUALIFYING five-star (rating = 5). A rating
-- later lowered 5 -> 4 does NOT retract the award: awards are
-- permanent. Played / non-author enforcement lives at the write path
-- (the rate_story RPC + can_rate_story); the trigger inherits it and
-- does not re-check it here.
create or replace function public.trg_achievement_campaign_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    new.campaign_id, null, null,
    jsonb_build_object('campaign_id', new.campaign_id, 'rating', new.rating),
    'review-campaign:' || new.campaign_id::text || ':' || new.user_id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_campaign_rating
  on public.campaign_ratings;
create trigger achievements_campaign_rating
  after insert on public.campaign_ratings
  for each row execute function public.trg_achievement_campaign_rating();

create or replace function public.trg_achievement_story_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
  v_author_event boolean := false;
begin
  -- rating_received only for a five-star. The insert consumed no
  -- five-star key when the rating was not 5, so a later 4 -> 5
  -- upgrade is caught by the UPDATE trigger below with the same key.
  if new.rating = 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    v_author_event := v_author is not null and v_author <> new.user_id;
  end if;
  -- LOCK ORDER (third hold review, 2026-12-06; emitter lock by the
  -- sixth, 2026-12-06): this trigger emits for TWO users in one
  -- transaction (rater + author), so the pair is locked in full,
  -- in ascending user_id order, BEFORE the first event is
  -- recorded -- the emitter lock first, then both recipients.
  -- A concurrent reciprocal rating -- the author rating the
  -- rater's story at the same time -- takes the same two advisory
  -- locks in the same order instead of deadlocking. The events
  -- themselves are unchanged; only their order is sorted.
  perform public.achievement_lock_recipients(array[v_author, new.user_id]);
  if v_author_event and v_author < new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    null, null, null,
    jsonb_build_object('story_id', new.story_id, 'rating', new.rating),
    'review-story:' || new.story_id::text || ':' || new.user_id::text);
  if v_author_event and v_author > new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_story_rating
  on public.story_ratings;
create trigger achievements_story_rating
  after insert on public.story_ratings
  for each row execute function public.trg_achievement_story_rating();

-- A 4 -> 5 upgrade earns five_star_story (same idempotency key as the
-- insert path, so it can only ever fire once per story + rater).
-- review_submitted stays insert-only: any rating counts for
-- first_review, and it was already recorded at insert time.
create or replace function public.trg_achievement_story_rating_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
begin
  if new.rating = 5 and old.rating is distinct from 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    if v_author is not null and v_author <> new.user_id then
      perform public.record_achievement_event(
        v_author, 'rating_received',
        null, null, null,
        jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                           'rater_id', new.user_id::text),
        'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_story_rating_update
  on public.story_ratings;
create trigger achievements_story_rating_update
  after update of rating on public.story_ratings
  for each row execute function public.trg_achievement_story_rating_update();

-- ============================================================================
-- 6. Post-checks (fail the migration if the registry is wrong)
-- ============================================================================

do $do$
declare
  v_total integer;
  v_active integer;
  -- Declared explicitly (third hold review, 2026-12-06): the
  -- privilege loop below uses v_fn, and the §4 revoke loop already
  -- declares it the same way. (PL/pgSQL auto-declares FOR-loop
  -- variables, so this is defensive, not load-bearing — but the
  -- undeclared name read as a compile risk, and matching §4 costs
  -- nothing.)
  v_fn record;
begin
  -- Registry validation runs at migration time, not per event: a
  -- malformed definition fails this migration before any event is
  -- recorded, so it can never abort a gameplay write.
  perform public.validate_achievement_definitions();
  select count(*), count(*) filter (where active)
    into v_total, v_active
    from public.achievement_definitions;
  if v_total <> 22 then
    raise exception 'achievement_definitions has % rows, expected 22.', v_total;
  end if;
  if v_active <> 14 then
    raise exception 'achievement_definitions has % active rows, expected 14 (wave 1).', v_active;
  end if;
  if not exists (
    select 1 from public.achievement_definitions
     where key = 'treasure_hunter'
       and rule_type = 'threshold'
       and value_source = 'payload'
       and value_field = 'gold_to'
       and threshold = 500 and tier_step = 500 and tier_cap = 10000) then
    raise exception 'treasure_hunter rule is not the locked 500 GP tiered rule.';
  end if;
  -- value_source 'max_gold_on_hand' is retired (third hold review,
  -- 2026-12-06): the evaluator must never read live balances, so no
  -- definition may use it. Recheck is strictly event-only.
  if exists (
    select 1 from public.achievement_definitions
     where value_source = 'max_gold_on_hand') then
    raise exception 'value_source ''max_gold_on_hand'' is retired; use a payload value_field.';
  end if;
  if not exists (
    select 1 from public.achievement_tracker_launch where id = 1) then
    raise exception 'achievement_tracker_launch row is missing.';
  end if;
  -- a_story_worth_playing is DEFERRED (seventh hold review,
  -- 2026-12-06): inactive, and no author event can be emitted
  -- for it — the copy trigger is gone and the activation trigger
  -- emits roster events only.
  if exists (
    select 1 from public.achievement_definitions
     where key = 'a_story_worth_playing' and active is true) then
    raise exception 'a_story_worth_playing must be inactive (deferred, seventh hold review).';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'trg_achievement_story_copied') then
    raise exception 'trg_achievement_story_copied must not exist (removed, seventh hold review).';
  end if;
  -- The author-event check must verify BEHAVIOUR, not a comment
  -- literal (fourteenth hold review, 2026-12-07): the old check
  -- searched the trigger body for 'story-copy:' — a literal that
  -- also appears in OTHER functions' comments (the evaluator's
  -- story_worth_playing branch), so any future comment mentioning
  -- it inside THIS trigger would false-fail the migration.
  -- Reconciliation (fourteenth hold review): the raw trigger body
  -- contains ZERO occurrences of that literal (verified
  -- 2026-12-07), so the old check did not self-reject on the
  -- current body — but it was one comment away from doing so.
  -- What matters is what the trigger DOES: it emits exactly ONE
  -- event per roster member, keyed 'story-start:...', with
  -- author_id NULL in the payload — no author event at all.
  if (length(pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure))
      - length(replace(pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure), 'record_achievement_event', '')))
     / length('record_achievement_event') <> 1
     or position('''story-start:'' ||' in pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)) = 0
     or position('''author_id'', null::text' in pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)) = 0 then
    raise exception 'trg_achievement_story_started must emit roster events only: exactly one record_achievement_event call, keyed story-start:, with author_id NULL (deferred, seventh hold review; behaviour check, fourteenth hold review).';
  end if;
  -- Start RPCs carry the two-phase pre-lock (seventh hold review,
  -- 2026-12-06; TWO PHASES by the eighth, 2026-12-06): phase R
  -- (source rows) and phase E (emitter lock + recipients) are both
  -- called in each RPC, before the first emitter. The retired
  -- single helper must not exist any more — it took phase E before
  -- the new row in create.
  if position('achievement_pre_lock_story_switch_rows' in pg_get_functiondef('public.create_party_campaign(uuid, text, text, text, uuid)'::regprocedure)) = 0
     or position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef('public.create_party_campaign(uuid, text, text, text, uuid)'::regprocedure)) = 0
     or position('achievement_pre_lock_story_switch_rows' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) = 0
     or position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) = 0 then
    raise exception 'start RPCs must call both pre-lock phases (achievement_pre_lock_story_switch_rows + _emitters, eighth hold review).';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'achievement_pre_lock_story_switch') then
    raise exception 'achievement_pre_lock_story_switch (single helper) must not exist (retired, eighth hold review); use the two phase helpers.';
  end if;
  -- Destination check before destination lock (eighth hold review,
  -- 2026-12-06): set_party_active_campaign must call the
  -- destination check BEFORE the phase-R row lock, and call it
  -- twice (before the lock and under the lock).
  if position('achievement_check_story_switch_destination' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) = 0
     or position('achievement_check_story_switch_destination' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure))
       > position('achievement_pre_lock_story_switch_rows' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) then
    raise exception 'set_party_active_campaign must verify the destination before locking it (eighth hold review).';
  end if;
  if (length(pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure))
      - length(replace(pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure),
                       'achievement_check_story_switch_destination', '')))
     / length('achievement_check_story_switch_destination') <> 2 then
    raise exception 'set_party_active_campaign must call the destination check twice: before the lock and under the lock (eighth hold review).';
  end if;
  -- Quest chain order (eighth hold review, 2026-12-06; party +
  -- NO KEY UPDATE by the ninth, 2026-12-06): the quest trigger
  -- must call the chain helper (party, then campaign, FOR NO KEY
  -- UPDATE) before taking any achievement lock — the helper call
  -- must come before the first achievement_lock_recipients call
  -- in its body. A bare 'for update' on the campaign row alone
  -- is NOT enough any more: the nested completion's snapshot
  -- needs a KEY SHARE on the party row, which conflicts with a
  -- switch holding the party FOR UPDATE.
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_quest_done()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_quest_done()'::regprocedure))
       > position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_quest_done()'::regprocedure)) then
    raise exception 'trg_achievement_quest_done must pre-lock the party+campaign chain before taking achievement locks (ninth hold review).';
  end if;
  -- Completion trigger (ninth hold review, 2026-12-06; BOTH
  -- anchors by the fifteenth, 2026-12-07): the chain helper
  -- must come before the snapshot INSERT (which needs the party
  -- KEY SHARE) AND before the first lock_recipients call (the
  -- first recipient advisory lock). The fourteenth-hold text
  -- claimed both orderings but its predicate only checked the
  -- snapshot anchor. Every anchor must exist: a missing
  -- lock_recipients call (position 0) would otherwise make
  -- "chain pos > 0" false and pass a trigger that takes no
  -- ordered lock at all.
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
       > position('campaign_completion_snapshots' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
     or position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
       > position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) then
    raise exception 'trg_achievement_campaign_completed must pre-lock the party+campaign chain before its snapshot insert AND before its first recipient lock (ninth hold review; both anchors by the fifteenth, 2026-12-07).';
  end if;
  -- Single-recipient chains (ninth hold review, 2026-12-06):
  -- spell_cast and story_published must call the chain helper
  -- before their first record_achievement_event call (the
  -- recorder takes the per-user advisory lock before the INSERT
  -- that needs the campaign KEY SHARE).
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure))
       > position('record_achievement_event' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure)) then
    raise exception 'trg_achievement_spell_cast must pre-lock the chain before recording (ninth hold review).';
  end if;
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure))
       > position('record_achievement_event' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure)) then
    raise exception 'trg_achievement_story_published must pre-lock the chain before recording (ninth hold review).';
  end if;
  -- TENTH HOLD REVIEW (2026-12-07): manual completion and the
  -- spell RPCs take their parent locks BEFORE the write that can
  -- emit — the trigger-local chain call cannot fix an order the
  -- caller already broke.
  -- (a) set_campaign_complete (§5e) must lock the party row
  -- FOR UPDATE before the completed_at UPDATE.
  if position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) = 0
     or position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure))
       > position('update public.campaigns' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) then
    raise exception 'set_campaign_complete must lock the party row FOR UPDATE before the completed_at UPDATE (tenth hold review).';
  end if;
  -- (b) set_quest_status (deployed, not rewritten) must lock
  -- party before campaign: the auto-complete path's party-first
  -- claim rests on it, and the quest trigger's chain call runs
  -- after this RPC's UPDATE.
  if position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure)) = 0
     or position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure))
       > position('from public.campaigns where id = v_campaign for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure)) then
    raise exception 'set_quest_status must lock the party row before the campaign row (tenth hold review).';
  end if;
  -- (c) Each spell RPC (§5f) must lock the campaign row before
  -- the character row, and the party row before the campaign row.
  -- The anchor after the character lock is the seat recheck
  -- ('if v_char.party_id is distinct from v_party then'), which
  -- sits immediately after the character FOR UPDATE in all three.
  for v_fn in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('spend_spell_slot', 'log_cantrip_cast', 'log_ritual_cast')
  loop
    if position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid)) = 0
       or position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid))
         > position('if v_char.party_id is distinct from v_party then' in pg_get_functiondef(v_fn.oid))
       or position('from public.parties where id = v_party for update' in pg_get_functiondef(v_fn.oid)) = 0
       or position('from public.parties where id = v_party for update' in pg_get_functiondef(v_fn.oid))
         > position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid)) then
      raise exception 'spell RPC % must lock party, then campaign, before the character row (tenth hold review; party-lock existence by the fifteenth, 2026-12-07 — position() returns 0 for a missing lock, and 0 is not greater than the campaign-lock position, so a missing party lock used to pass).', v_fn.oid::regprocedure;
    end if;
  end loop;
  -- (d) The chain helper must recheck the campaign's party
  -- UNCONDITIONALLY after locking the campaign row — including
  -- when the first read saw no party (null -> party is a move
  -- the old guarded recheck missed) — and must fail closed on
  -- a missing campaign row instead of locking nothing and
  -- emitting against a ghost.
  if pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)
       not like '%campaign % not found%' then
    raise exception 'achievement_pre_lock_campaign_chain must fail closed on a missing campaign row (tenth hold review).';
  end if;
  if pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)
       ~ 'if v_party is not null then\s+select party_id into v_party_under_lock' then
    raise exception 'achievement_pre_lock_campaign_chain must recheck the party unconditionally, even when the first read saw null (tenth hold review).';
  end if;
  -- The chain helper itself must use FOR NO KEY UPDATE, not FOR
  -- UPDATE (ninth hold review, 2026-12-06): FOR UPDATE would
  -- block other chains' FK inserts and could deadlock two chains
  -- upgrading KEY SHARE to FOR UPDATE against each other.
  if position('for no key update' in pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)) = 0 then
    raise exception 'achievement_pre_lock_campaign_chain must lock FOR NO KEY UPDATE (ninth hold review).';
  end if;
  if has_function_privilege('authenticated',
       'public.achievement_pre_lock_campaign_chain(uuid)', 'execute') then
    raise exception 'achievement_pre_lock_campaign_chain must be revoked from authenticated.';
  end if;
  -- (e) Recorder payload-carry (§5g, eleventh hold review,
  -- 2026-12-07): the event INSERT must carry NO parent FK
  -- columns — campaign_id / party_id are NULL in the values
  -- list — and the payload merge that carries the ids must be
  -- present. A recorder that still inserts the FKs reopens
  -- the stat-update deadlock on direct browser UPDATEs.
  if position('(p_user_id, p_event_type, p_campaign_id, p_party_id, p_character_id,' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) > 0 then
    raise exception 'record_achievement_event must not insert campaign_id/party_id as FK values (eleventh hold review, §5g).';
  end if;
  if position('(p_user_id, p_event_type, null, null, p_character_id,' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('jsonb_build_object(''campaign_id'', p_campaign_id)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('jsonb_build_object(''party_id'', p_party_id)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0 then
    raise exception 'record_achievement_event must insert parent ids as NULL columns and merge them into the payload (eleventh hold review, §5g).';
  end if;
  -- (f) TWELFTH HOLD REVIEW (2026-12-07): the switch RPCs
  -- must take their ONLY character lock BEFORE phase E. Each
  -- body must contain exactly one 'update public.characters'
  -- (the campaign_id mirror) and it must come before the
  -- phase-E call — this is the Step 0b proof the reviewer
  -- asked for (whether either switch locks or updates a shared
  -- character AFTER phase E), not the event insert's FKs.
  -- A second characters UPDATE, or one after phase E, means
  -- the switch can hold a recipient advisory lock while
  -- waiting on a character row — the stat-update cycle.
  for v_fn in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('create_party_campaign', 'set_party_active_campaign')
  loop
    if (length(pg_get_functiondef(v_fn.oid))
        - length(replace(pg_get_functiondef(v_fn.oid), 'update public.characters', '')))
       / length('update public.characters') <> 1
       or position('update public.characters' in pg_get_functiondef(v_fn.oid))
         > position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef(v_fn.oid)) then
      raise exception 'switch RPC % must update characters exactly once, and before phase E (twelfth hold review).', v_fn.oid::regprocedure;
    end if;
  end loop;
  -- (g) THIRTEENTH HOLD REVIEW (2026-12-07): strict evaluation
  -- mode exists on the evaluator and the recorder, and the
  -- recorder passes it through. Without it the backfill could
  -- finish clean while an eligible event went unevaluated.
  if position('p_strict boolean' in pg_get_functiondef('public.evaluate_achievements(uuid, boolean)'::regprocedure)) = 0
     or position('p_strict boolean' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('evaluate_achievements(v_event_id, p_strict)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0 then
    raise exception 'strict evaluation mode (p_strict) must exist on evaluate_achievements and record_achievement_event, and the recorder must pass it through (thirteenth hold review).';
  end if;
  -- (h) FOURTEENTH HOLD REVIEW (2026-12-07): a repeat
  -- completion must preserve the original completed_at, not
  -- re-stamp now() — the switch-wins probe asserts the stored
  -- timestamp and the snapshot are unchanged by the loser.
  if position('coalesce(completed_at, now())' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) = 0 then
    raise exception 'set_campaign_complete must preserve completed_at on repeat completion (fourteenth hold review).';
  end if;
  -- Phase helpers exist and are server-only.
  if has_function_privilege('authenticated',
       'public.achievement_pre_lock_story_switch_rows(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated',
       'public.achievement_pre_lock_story_switch_emitters(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated',
       'public.achievement_check_story_switch_destination(uuid, uuid)', 'execute') then
    raise exception 'story-switch pre-lock helpers must be revoked from authenticated.';
  end if;
  -- Privilege asserts: the server-only entry points must not be
  -- callable by authenticated users, on ANY overload; the only
  -- self-heal entry point (recheck) must be. reconcile_achievements
  -- no longer exists (second hold review, 2026-12-06).
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    if has_function_privilege('authenticated', v_fn.oid, 'execute') then
      raise exception 'server-only function % must be revoked from authenticated (all overloads).',
        v_fn.oid::regprocedure;
    end if;
  end loop;
  if not has_function_privilege('authenticated',
       'public.recheck_achievements(integer)', 'execute') then
    raise exception 'recheck_achievements must be granted to authenticated.';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'reconcile_achievements') then
    raise exception 'reconcile_achievements must not exist (removed 2026-12-06).';
  end if;
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'campaign_completion_snapshots') then
    raise exception 'campaign_completion_snapshots table is missing.';
  end if;
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaigns'
       and column_name = 'first_started_at') then
    raise exception 'campaigns.first_started_at column is missing.';
  end if;
  if not exists (
    select 1 from information_schema.triggers
     where trigger_schema = 'public'
       and event_object_table = 'achievement_definitions'
       and trigger_name = 'validate_achievement_definition') then
    raise exception 'achievement_definitions validation trigger is missing.';
  end if;
  -- Fourth hold review (2026-12-06): the invite proof is the
  -- membership_created flag, set by respond_campaign_invite from
  -- the party_members INSERT's row count. Assert the column exists
  -- AND the live function body actually sets it — a drifted copy
  -- of the RPC (§5b) that dropped the flag must fail the migration
  -- loudly, not silently stop awarding Welcoming Table.
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaign_invites'
       and column_name = 'membership_created') then
    raise exception 'campaign_invites.membership_created column is missing.';
  end if;
  -- Sixth hold review (2026-12-06): a column-NAME check is not a
  -- diff. The old assert passed whenever the string
  -- 'membership_created' appeared anywhere in the body -- including
  -- a comment, or a read that never wrote the flag. These asserts
  -- check the actual WRITES, in the exact forms §5b must have:
  --   * the accept UPDATE sets membership_created from THIS
  --     acceptance's insert result: (v_party_inserted > 0);
  --   * the decline UPDATE sets it false;
  --   * the counter comes from GET DIAGNOSTICS after the
  --     party_members INSERT (the actual row count, not a
  --     timestamp and not a value carried in from elsewhere);
  --   * the emitter lock is taken before the sorted pair locks.
  -- A drifted copy that drops any of these fails the migration
  -- loudly. The full body diff against profile-friends.sql is a
  -- separate, manual clone-plan step (app-diff §2) -- these asserts
  -- are the in-migration backstop, not a substitute for it.
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%membership_created = (v_party_inserted > 0)%' then
    raise exception 'respond_campaign_invite does not set membership_created from the insert result; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%membership_created = false%' then
    raise exception 'respond_campaign_invite decline path does not clear membership_created; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%get diagnostics v_party_inserted = row_count%' then
    raise exception 'respond_campaign_invite does not capture the party_members insert row count; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%achievement_acquire_emitter_lock()%' then
    raise exception 'respond_campaign_invite does not take the emitter lock before the recipient locks.';
  end if;
  -- Write boundary for the flag (sixth hold review, 2026-12-06):
  -- exactly TWO functions may mention membership_created at all --
  -- respond_campaign_invite (the only writer) and the invite
  -- trigger (the only reader). If any other function -- a copy,
  -- a helper, a later edit -- writes or reads it, the migration
  -- fails here instead of silently widening the write boundary.
  -- send_campaign_invite in particular must never set it: a new
  -- invite row must start NULL, so a TRUE can never be carried
  -- into a later acceptance from the send path.
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and pg_get_functiondef(p.oid) like '%membership_created%'
      and p.proname not in ('respond_campaign_invite',
                            'trg_achievement_invite_accepted')) then
    raise exception 'membership_created is mentioned by a function other than respond_campaign_invite / trg_achievement_invite_accepted; the flag write boundary has widened.';
  end if;
  if pg_get_functiondef('public.send_campaign_invite(uuid, uuid)'::regprocedure)
     like '%membership_created%' then
    raise exception 'send_campaign_invite must never set membership_created; a new invite must start NULL.';
  end if;
  -- Effective browser privilege (sixth hold review, 2026-12-06):
  -- a table GRANT is not the effective privilege under RLS. The
  -- clone dump carries broad grants on campaign_invites, so this
  -- assert does NOT check grants -- it checks POLICIES. There must
  -- be no INSERT / UPDATE / DELETE policy on campaign_invites at
  -- all (only the SELECT "Own invites read" policy): with RLS
  -- enabled and no write policy, a browser UPDATE that sets
  -- membership_created = true -- or a direct status = 'accepted'
  -- write -- is denied by RLS whatever the grant says. The
  -- behavioural probe (a signed-in session actually attempting
  -- the write and being denied) is in the clone plan, app-diff
  -- Step 2 probe 9; this assert is the migration-time half.
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'campaign_invites'
       and cmd in ('INSERT', 'UPDATE', 'DELETE')) then
    raise exception 'campaign_invites has a write policy; the browser must not be able to write membership_created (or status) directly.';
  end if;
  -- Ninth hold review (2026-12-06): the predicate above only
  -- rejects explicit INSERT / UPDATE / DELETE policies — a
  -- single FOR ALL policy would pass it while permitting every
  -- write. Reject FOR ALL outright, and require RLS to be
  -- enabled on the table at all (with RLS off, no policy
  -- predicate means anything, and the browser could write the
  -- flag directly whatever the policies say).
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'campaign_invites'
      and c.relrowsecurity) then
    raise exception 'campaign_invites must have RLS enabled; the flag write boundary depends on it.';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'campaign_invites'
       and cmd = 'ALL') then
    raise exception 'campaign_invites has a FOR ALL policy; the browser must not be able to write membership_created (or status) directly.';
  end if;
  -- Server-recorded activation table (sixth hold review, 2026-12-06).
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'achievement_story_activations') then
    raise exception 'achievement_story_activations table is missing.';
  end if;
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'achievement_story_activations'
      and c.relrowsecurity) then
    raise exception 'achievement_story_activations must have RLS enabled.';
  end if;
  -- No unordered copy pick in the activation trigger (sixth hold
  -- review, 2026-12-06): a SELECT ... LIMIT 1 anywhere in
  -- trg_achievement_story_started is a fail -- the source must
  -- come from the exactly-one-copy count check. (The trigger's
  -- comments mention LIMIT 1 as the removed pattern, so the
  -- check is a regex over SELECT ... LIMIT 1, not a plain
  -- substring search.)
  if pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)
     ~* 'select[^;]*limit\s+1' then
    raise exception 'trg_achievement_story_started must not pick a copy with LIMIT 1; use the exactly-one-copy check.';
  end if;
  if pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)
     not like '%achievement_story_activations%' then
    raise exception 'trg_achievement_story_started does not write the server-recorded activation row.';
  end if;
  -- Emitter-lock helpers exist and are server-only.
  if has_function_privilege('authenticated',
       'public.achievement_lock_recipients(uuid[])', 'execute') then
    raise exception 'achievement_lock_recipients must be revoked from authenticated.';
  end if;
  if has_function_privilege('authenticated',
       'public.achievement_acquire_emitter_lock()', 'execute') then
    raise exception 'achievement_acquire_emitter_lock must be revoked from authenticated.';
  end if;
end
$do$;

-- ============================================================================
-- 7. Pre-launch campaign start marks (first_started_at backfill)
-- ============================================================================
-- campaigns.first_started_at starts NULL for every pre-existing
-- campaign. The story_started trigger treats a NULL mark as "never
-- started", so the first post-launch activation of a saved pre-launch
-- campaign would be misread as a genuine start. Mark the campaigns
-- that provably already started, from evidence that only exists if
-- the campaign was activated:
--   * completed_at is not null — a finished campaign was started.
--   * characters currently point at the campaign —
--     create_party_campaign and set_party_active_campaign both move
--     every party character's campaign_id to the newly active
--     campaign, so a character pointing at it proves it was active
--     (timestamp: the earliest such character's updated_at).
--   * the campaign is a party's active_campaign_id right now — it is
--     active, so it started (timestamp: the campaign's created_at;
--     only null-ness is load-bearing).
-- Anything else stays NULL: its first post-launch activation is
-- AMBIGUOUS (third hold review, 2026-12-06) — the story_started
-- trigger records the start but with no predecessor and no
-- author_id, so neither the_story_continues nor
-- a_story_worth_playing can fire from it (fourth hold review,
-- 2026-12-06). Only a campaign created after launch, whose first
-- activation the trigger itself witnesses, gets a predecessor or
-- an author. NOTE: a §7 mark is pre-launch evidence only — it
-- does NOT qualify a story copy for a_story_worth_playing in the
-- backfill either (the backfill requires the copy's campaign to
-- have been created after launch; see
-- achievement-backfill-wave1.sql §7). Verified on prod 2026-12-06
-- (read-only):
-- the couples table's be05183e (active now, 2 characters point at
-- it) and the new-test campaign a3b87b1a (active now, 1 character)
-- both get marked, as does Rick's d322193f (active now). The
-- completed couples campaign gets its completed_at.
do $do$
declare
  v_marked integer := 0;
begin
  update public.campaigns c
     set first_started_at = coalesce(
           c.completed_at,
           (select min(ch.updated_at) from public.characters ch
             where ch.campaign_id = c.id),
           c.created_at)
   where c.first_started_at is null
     and (c.completed_at is not null
          or exists (select 1 from public.characters ch
                      where ch.campaign_id = c.id)
          or exists (select 1 from public.parties p
                      where p.active_campaign_id = c.id));
  get diagnostics v_marked = row_count;
  raise notice 'first_started_at backfill: % pre-launch campaigns marked as already started', v_marked;
end
$do$;

-- Verification queries (run by hand after the migration, clone first):
--   select key, rule_type, event_type, active
--     from public.achievement_definitions order by key;
--   select count(*) from public.achievement_events;  -- 0 before backfill
--   -- RLS: as anon, select from achievement_events must be DENIED
--   -- (42501), not silently 0 rows — anon holds no grant at all.
--   -- As a signed-in user, select shows only that user's own rows;
--   -- another user's rows read as 0 rows (policy filter), never as
--   -- an error. Direct INSERT into achievement_events /
--   -- user_achievements as authenticated must be denied (42501).
--   -- Grants: select grantee, privilege_type from information_schema...
--   -- Effective EXECUTE: loop pg_proc for record_achievement_event
--   -- and evaluate_achievements and confirm no overload is
--   -- executable by authenticated (the 9-arg signature is not the
--   -- only callable shape — defaults make shorter calls work too).
--   -- See achievement-tracker-wave1-app-diff.md § Clone test plan.
