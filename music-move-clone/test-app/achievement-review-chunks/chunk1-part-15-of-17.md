atings / reviews -------------------------------------------------------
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
    raise exception 'trg_achievement_quest_done must pre-lock the party+campaign chain before taking achievement locks