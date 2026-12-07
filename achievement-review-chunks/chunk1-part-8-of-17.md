
  -- in the table yet, and on UPDATE the stored row is the OLD one.
  perform public.validate_achievement_definition_row(new);
  return new;
end;
$function$;

drop trigger if exists validate_achievement_definition
  on public.achievement_definitions;
create trigger validate_achievement_definition
  before insert or update on public.achievement_definitions
  for each row execute function public.trg_validate_achievement_definition();

-- ============================================================================
-- 5. Emitters — triggers on the tables where the thing already happens
-- ============================================================================

-- --- Characters -----------------------------------------------------------
-- One INSERT trigger covers both creation paths: vault creation (direct
-- browser INSERT, the only browser INSERT Phase B allows) and seated
-- creation (create_character_at_table RPC). Companions (no owner, or
-- player slot npc_*) never earn player achievements.
create or replace function public.trg_achievement_character_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.record_achievement_event(
    new.user_id, 'character_created',
    new.campaign_id, new.party_id, new.id,
    jsonb_build_object(
      'class', new.class, 'gold', coalesce(new.gold, 0),
      'level', coalesce(new.level, 1)),
    'character:' || new.id::text);
  if coalesce(new.gold, 0) >= 500
     and coalesce(new.dismissed, false) = false then
    -- Created already holding 500+ GP: the gold balance counts from now.
    -- Eligibility-gated (fourth hold review, 2026-12-06): a dismissed
    -- character's balance is not an awardable balance. A dismissed
    -- character created holding 600 GP earns nothing until it is
    -- un-dismissed (the eligibility event in the stats trigger).
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', new.gold, 'gold_from', 0, 'gold_to', new.gold),
      'character-gold:' || new.id::text);
  end if;
  if coalesce(new.level, 1) >= 5 then
    -- DECISION (fourth hold review, 2026-12-06): creation at level
    -- 5+ DOES qualify for Seasoned Adventurer. A starting level is
    -- a level reached, not a level about to be reached — so creation
    -- emits a level_changed event (level_from null) under its own
    -- key, and the threshold evaluator awards tier 5 (and 10/15/20
    -- for a higher starting level) at creation. Without this the
    -- badge waited for a later level change that might never come.
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', null, 'level_to', new.level),
      'level-start:' || new.id::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_character_created
  on public.characters;
create trigger achievements_character_created
  after insert on public.characters
  for each row execute function public.trg_achievement_character_created();

-- Level / gold changes arrive through apply_character_change and
-- undo_character_change (seated RPCs — both party-first, party
-- FOR UPDATE then character, so already serialized against the
-- switch RPCs) and through direct sheet UPDATEs: the character
-- editor save (a seated DM/owner can change level/gold/dismissed
-- there) and vault edits (party/campaign null, so the recorder
-- inserts null parents). One UPDATE trigger sees them all — and
-- the direct browser UPDATEs take NO locks at all before the
-- character row, which is the case the tenth-hold spell fix
-- could not close. §5g (eleventh hold review, 2026-12-07)
-- closes it in the recorder instead: the event INSERT carries
-- no parent FKs (ids in the payload), so this trigger needs no
-- pre-lock on ANY writer path, and no pre-lock helper is added
-- here — inside an AFTER UPDATE trigger it would still be too
-- late, the character row is already held. Gold only fires on
-- an increase; the evaluator reads the
-- balance from the event payload (gold_to), never a live re-read
-- (Q1: current gold on hand; third hold review, 2026-12-06).
-- Keys carry the from/to values AND the transaction id
-- (txid_current()): a direct sheet UPDATE may not bump revision, so
-- the key must not depend on it — and a repeated identical
-- transition (100 -> 500, spend to 100, 100 -> 500 again) is a new
-- occurrence, not a duplicate of the first (fourth hold review,
-- 2026-12-06). Two recordings of the SAME transition in the SAME
-- transaction still share one key, so the idempotency still holds
-- where it should.
-- Eligibility flips are covered too: when a character stops being
-- dismissed, or stops being an npc_* companion, a gold event is
-- emitted so a character already holding 500+ GP gets evaluated
-- the moment it becomes eligible. Gold increases WHILE dismissed
-- emit nothing (fourth hold review, 2026-12-06): a dismissed
-- character's balance is not an awardable balance.
-- SIXTH HOLD REVIEW (2026-12-06) -- ONE gold event per update,
-- and the same final-row eligibility check everywhere. The old
-- trigger had two independent gold branches, so ONE update that
-- both restored eligibility (undismiss) AND increased gold fired
-- BOTH a gain event and an eligibility snapshot for the same
-- balance -- two events for one awardable moment. Worse, the
-- npc-slot exit branch had no final-row check at all: a character
-- leaving an npc_* slot while STILL dismissed got an eligibility
-- event, although the creation and increase branches both gate
-- on the final row not being dismissed. The trigger below is now
-- a single gold decision: compute final-row eligibility once
-- (owner, not npc_*, not dismissed), compute whether this update
-- restored eligibility, and emit AT MOST ONE gold_gained event --
-- the eligibility event when eligibility was restored (carrying
-- gold_from = the old balance and gold_to = the new balance, so
-- an increase in the same update is inside that one event),
-- otherwise the gain event when gold increased while eligible.
create or replace function public.trg_achievement_character_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_eligible boolean;
  v_became_eligible boolean;
  v_gold_increased boolean;
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  if new.level is distinct from old.level then
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', old.level, 'level_to', new.level),
      'level:' || new.id::text
        || ':' || coalesce(old.level, 0)::text
        || ':' || coalesce(new.level, 0)::text
        || ':' || txid_current()::text);
  end if;
  -- SINGLE gold decision (sixth hold review, 2026-12-06). Final-row
  -- eligibility, the same check the creation branch and the gain
  -- branch both use: this row is awardable only if it is owned,
  -- not in an npc_* slot, and not dismissed AFTER this update.
  -- (The early returns above already excluded a NULL owner and a
  -- NEW npc_* slot, so v_eligible here is just the dismissed
  -- check -- but it is written out so the npc-exit branch can no
  -- longer silently skip it.) v_became_eligible covers both ways
  -- eligibility is restored: undismissed, or moved out of an
  -- npc_* slot. At most ONE event follows, in this order:
  --   1. eligibility restored and the final row is eligible:
  --      ONE eligibility event, with gold_from = old balance and
  --      gold_to = new balance. An increase in the SAME update is
  --      inside this event (amount = the increase, or 0) -- it
  --      does NOT also fire the gain branch below.
  --   2. otherwise, gold increased while eligible: ONE gain event.
  --   3. otherwise: no gold event (increase while dismissed, or
  --      eligibility restored while the final row is still
  --      ineligible -- e.g. out of an npc_* slot but still
  --      dismissed -- or no increase at all while already eligible).
  -- The key carries the balance and the transaction id, not
  -- revision (fourth hold review, 2026-12-06): revision may not
  -- move on an undismiss, so a revision key could swallow a
  -- second eligibility event after the balance changed while
  -- dismissed (which itself records nothing).
  v_eligible := coalesce(new.dismissed, false) = false;
  v_became_eligible :=
    (coalesce(old.dismissed, false) is true
        and coalesce(new.dismissed, false) is false)
     or (left(coalesce(old.player, ''), 4) = 'npc_'
        and left(coalesce(new.player, ''), 4) <> 'npc_');
  v_gold_increased := coalesce(new.gold, 0) > coalesce(old.gold, 0);
  if v_became_eligible and v_eligible then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', greatest(coalesce(new.gold, 0) - coalesce(old.gold, 0), 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0),
        'snapshot', true),
      'gold-eligibility:' || new.id::text
        || ':' || coalesce(new.gold, 0)::text
        || ':' || txid_current()::text);
  elsif v_gold_increased and v_eligible then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', coalesce(new.gold, 0) - coalesce(old.gold, 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0)),
      'gold:' || new.id::text
        || ':' || coalesce(old.gold, 0)::text
        || ':' || coalesce(new.gold, 0)::text
        || ':' || txid_current()::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_character_stats
  on public.characters;
create trigger achievements_character_stats
  after update of level, gold, dismissed, player on public.characters
  for each row execute function public.trg_achievement_character_stats();

-- --- Spells ----------------------------------------------------------------
-- spend_spell_slot / log_cantrip_cast / log_ritual_cast all log a
-- character_changes row (kinds slot / cantrip / ritual). One trigger
-- on that log sees all three. The RPC bodies ARE rewritten (§5f,
-- tenth hold review, 2026-12-07): they lock the campaign row
-- before the character row, so the chain-helper call in the
-- trigger below is a re-entrant no-op on those paths and a
-- backstop for any other character_changes writer.
create or replace function public.trg_achievement_spell_cast()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user uuid;
  v_player text;
begin
  if new.kind not in ('slot', 'cantrip', 'ritual') then
    return new;
  end if;
  select user_id, player into v_user, v_player
    from public.characters where id = new.character_id;
  if v_user is null then
    return new;
  end if;
  if left(coalesce(v_player, ''), 4) = 'npc_' then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): the
  -- spell_cast event USED TO reference the campaign (KEY SHARE
  -- on the campaign row at the recorder's INSERT), and the
  -- recorder takes the caster's advisory lock BEFORE that
  -- INSERT — so a cast racing a story switch holding the
  -- campaign FOR UPDATE could hold the user lock the switch's
  -- phase E waits on while waiting on the campaign KEY SHARE.
  -- SUPERSEDED IN PART by §5g (eleventh hold review,
  -- 2026-12-07): the recorder now inserts NULL campaign /
  -- party FKs (ids in the payload), so the event INSERT takes
  -- no campaign KEY SHARE any more. The chain call stays as a
  -- backstop ordering (party, then campaign, FOR NO KEY
  -- UPDATE), before the recorder call takes any advisory lock.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_user, 'spell_cast',
    new.campaign_id, null, new.character_id,
    jsonb_build_object(
      'spell', new.meta ->> 'spell',
      'kind', case new.kind when 'slot' then 'slot'
               when 'cantrip' then 'cantrip' else 'ritual' end,
      'level', new.amount),
    'change:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_spell_cast
  on public.character_changes;
create trigger achievements_spell_cast
  after insert on public.character_changes
  for each row execute function public.trg_achievement_spell_cast();

-- --- Quests ----------------------------------------------------------------
-- set_quest_status is the only writer (direct writes are guarded), and
-- maybe_auto_complete_campaign fires on the same status change. The
-- trigger awards every current campaign member (see A3/A4: live awards
-- are exact; only backfill history is approximate).
-- LOCK ORDER (second hold review, 2026-12-06): recipients are looped
-- in ASCENDING user_id order, so concurrent quest completions take
-- the same users' advisory locks in the same ord