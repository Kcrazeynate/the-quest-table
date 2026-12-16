-- ============================================================================
-- Character for Every Occasion — counting fix (2026-12-11)
-- ============================================================================
-- Nathan's rulings (2026-12-10 ~22:18 PT, Go 2026-12-11 ~02:02 PT):
--   1. The badge credits genuine player-character creations only, counted
--      by BASE class — a subclass suffix ("Bard (College of Lore)") is
--      still Bard, and copy/bring-in inserts of an existing character
--      must not manufacture new classes.
--   2. Angela's tier-3 award is revoked (her true distinct base-class
--      count is 1: Bard). Nathan's tier-3 award is legitimate
--      (Ranger/Druid/Rogue/Monk) and stays.
--
-- What was wrong (verified on production 2026-12-10/11):
--   * trg_achievement_character_created emitted the row's RAW class
--     text, so "Bard (College of Lore)" counted as a class of its own.
--   * Three copy inserts of Sylvie at the new test table (2026-12-10
--     testing window, rows since deleted) emitted three such events,
--     and two throwaway level-1 Rogues created and deleted in the same
--     window emitted two more. The evaluator's verbatim distinct count
--     reached 3 and awarded tier 3 at 2026-12-11T05:39:36Z.
--
-- Fix shape:
--   §1 The trigger now emits the BASE class: a trailing " (...)"
--      subclass suffix is stripped before the event is recorded.
--      With that, a copy insert can never add a class the original
--      did not already emit (a copy carries the original's class),
--      and the suffix trick dies at the source. NOTE: there is no
--      insert-time marker that tells a pasted copy apart from a
--      fresh seated creation (create_character_at_table rows look
--      identical), so suppression-by-discriminator is impossible;
--      normalisation is what makes copies harmless for this badge.
--      first_character (the only other character_created consumer)
--      is a first_event rule and does not read the class at all.
--   §2 One-time cleanup of Angela's five bogus events, addressed by
--      idempotency key: the three copy events are normalised to
--      "Bard" (the same correction §1 applies going forward); the
--      two throwaway-Rogue events are voided — the 'class' key is
--      removed (the evaluator's count_distinct skips events with no
--      class value) and the original class is preserved under
--      'class_original' with a void note. No rows are deleted and
--      no other user's events are touched.
--   §3 Angela's award row is deleted, then every one of her
--      character_created events is re-evaluated in order (exactly
--      what recheck_achievements does) to prove the award does not
--      come back inside this same transaction.
--   §4 Post-checks raise on any surprise, rolling the whole chunk
--      back: Angela distinct = 1 and no award; Nathan's award
--      intact; Rick still has no award; the live trigger body
--      carries the normalisation.
-- ============================================================================

-- §1 — trigger: emit the base class -----------------------------------------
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
      -- Base class only (2026-12-11 fix): strip a trailing " (...)"
      -- subclass suffix so "Bard (College of Lore)" records as "Bard".
      'class',
      nullif(btrim(regexp_replace(
        coalesce(new.class, ''), '\s*\([^()]*\)\s*$', '')), ''),
      'gold', coalesce(new.gold, 0),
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

-- §2 — one-time cleanup of Angela's bogus events -----------------------------
-- 2a. The three Sylvie copy events: normalise to the base class, the
--     same correction §1 applies to every future event.
update public.achievement_events
   set payload = jsonb_set(payload, '{class}', '"Bard"'::jsonb)
 where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and event_type = 'character_created'
   and payload ->> 'class' = 'Bard (College of Lore)'
   and idempotency_key in (
     'character:4ed762e4-d6de-4818-bbe4-232822a0778a',
     'character:c4530b07-66a4-408c-b39f-be3c46a6b557',
     'character:e68df041-d101-4348-8aee-598315a3a7d3');

-- 2b. The two throwaway Rogue events: void the class credit. The
--     'class' key is removed (count_distinct skips class-less
--     events); the original class is kept under 'class_original'
--     so the history still says what the character was.
update public.achievement_events
   set payload = (payload - 'class') || jsonb_build_object(
     'class_original', 'Rogue',
     'voided', true,
     'void_note', 'Throwaway test character, created and deleted in the 2026-12-10 testing window and never played. Class credit voided 2026-12-11 under Nathan''s ruling: the badge counts genuine creations by base class, and Angela''s only genuine creation is Sylvie (Bard).')
 where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and event_type = 'character_created'
   and payload ->> 'class' = 'Rogue'
   and idempotency_key in (
     'character:1c20870c-df83-4d6e-8459-9b289d04fece',
     'character:60e8e53e-5186-47b2-874d-2c812280d3b7');

-- §3 — revoke Angela's award, then prove a recount cannot restore it ---------
delete from public.user_achievements
 where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and key = 'character_for_every_occasion';

do $recheck$
declare
  v_ev record;
begin
  for v_ev in
    select id from public.achievement_events
     where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
       and event_type = 'character_created'
     order by created_at asc
  loop
    perform public.evaluate_achievements(v_ev.id);
  end loop;
end;
$recheck$;

-- §4 — post-checks (any failure rolls the whole chunk back) ------------------
do $check$
declare
  v_angela_distinct integer;
  v_nathan_distinct integer;
begin
  select count(distinct (e.payload ->> 'class')) into v_angela_distinct
    from public.achievement_events e
   where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
     and e.event_type = 'character_created'
     and nullif(e.payload ->> 'class', '') is not null;
  if v_angela_distinct <> 1 then
    raise exception 'occasion fix: Angela distinct base-class count is %, expected 1.', v_angela_distinct;
  end if;
  if exists (select 1 from public.user_achievements
              where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                and key = 'character_for_every_occasion') then
    raise exception 'occasion fix: Angela still holds the award after revocation + recount.';
  end if;
  select count(distinct (e.payload ->> 'class')) into v_nathan_distinct
    from public.achievement_events e
   where e.user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
     and e.event_type = 'character_created'
     and nullif(e.payload ->> 'class', '') is not null;
  if v_nathan_distinct < 3 then
    raise exception 'occasion fix: Nathan distinct count dropped to %, expected >= 3.', v_nathan_distinct;
  end if;
  if not exists (select 1 from public.user_achievements
                  where user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
                    and key = 'character_for_every_occasion' and tier = 3) then
    raise exception 'occasion fix: Nathan''s legitimate award is missing.';
  end if;
  if exists (select 1 from public.user_achievements
              where user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                and key = 'character_for_every_occasion') then
    raise exception 'occasion fix: Rick unexpectedly holds the award.';
  end if;
  if position('regexp_replace' in pg_get_functiondef(
       'public.trg_achievement_character_created()'::regprocedure)) = 0 then
    raise exception 'occasion fix: trigger body does not carry the base-class normalisation.';
  end if;
  perform public.validate_achievement_definitions();
end;
$check$;
