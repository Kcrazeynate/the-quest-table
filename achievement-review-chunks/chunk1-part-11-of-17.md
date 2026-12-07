new;
end;
$function$;

drop trigger if exists achievements_table_joined on public.party_members;
create trigger achievements_table_joined
  after insert on public.party_members
  for each row execute function public.trg_achievement_table_joined();

-- --- Invites -----------------------------------------------------------------
-- Earner is the INVITER (from_user_id); the joiner is in the payload.
-- Join-code joins have no inviter and correctly earn nobody this badge.
create or replace function public.trg_achievement_invite_accepted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
begin
  if new.status is distinct from 'accepted' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'accepted' then
    return new;
  end if;
  if new.from_user_id = new.to_user_id then
    return new;
  end if;
  select party_id into v_party
    from public.campaigns where id = new.campaign_id;
  -- Membership proof (fourth hold review, 2026-12-06): the
  -- ACTUAL INSERT RESULT, not a timestamp comparison. The old
  -- joined_at >= responded_at check inferred "created by this
  -- acceptance" from two timestamps that happen to be equal
  -- inside one transaction (now() is the transaction start) —
  -- an inference a manually-set joined_at, a clock step, or a
  -- backdated row could all defeat, and one the trigger cannot
  -- distinguish from a real insert. respond_campaign_invite (§5b)
  -- now captures the party_members INSERT's row count with GET
  -- DIAGNOSTICS (ON CONFLICT DO NOTHING inserts 0 rows when the
  -- joiner was already a member) into
  -- campaign_invites.membership_created, and this trigger reads
  -- that flag: TRUE = this acceptance inserted the membership,
  -- FALSE/NULL = it did not (already a member, joined by code
  -- first, no party on the campaign, or an answer that bypassed
  -- the RPC). No flag, no award — fail closed. A party_members
  -- row merely existing proves nothing on its own; the flag is
  -- the proof. The backfill requires the same flag.
  if v_party is null
     or new.membership_created is not true then
    return new;
  end if;
  perform public.record_achievement_event(
    new.from_user_id, 'invite_accepted',
    new.campaign_id, v_party, null,
    jsonb_build_object(
      'joiner_id', new.to_user_id::text,
      'campaign_id', new.campaign_id,
      'party_id', v_party),
    'invite-accepted:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_invite_accepted
  on public.campaign_invites;
create trigger achievements_invite_accepted
  after insert or update of status on public.campaign_invites
  for each row execute function public.trg_achievement_invite_accepted();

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
--     was exactly this: a direct stat update holds the 