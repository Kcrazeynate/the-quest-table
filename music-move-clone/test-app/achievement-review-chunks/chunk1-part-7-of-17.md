nly
-- rechecked when the first read saw a party, so a null -> party
-- transition sailed through with no party row locked, and a
-- campaign deleted between the reads was never noticed. A
-- missing campaign row — at the first read or at the re-read —
-- fails closed instead of locking nothing and emitting against
-- a ghost. FOR NO KEY UPDATE (not FOR UPDATE): it conflicts
-- with the switch RPCs' FOR UPDATE (order established) and is
-- compatible with KEY SHARE (the FK inserts this chain makes,
-- and other chains' FK inserts, never wait on it). Call BEFORE
-- the first advisory lock in the transaction — quest_done,
-- campaign_completed, spell_cast, and story_published all call
-- it; see the FK rule for the chains that need no call.
create or replace function public.achievement_pre_lock_campaign_chain(
  p_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_party_under_lock uuid;
begin
  if p_campaign_id is null then
    return;
  end if;
  select party_id into v_party
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'achievement: campaign % not found; refusing to emit against a missing campaign.', p_campaign_id;
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for no key update;
  end if;
  perform 1 from public.campaigns where id = p_campaign_id for no key update;
  -- TENTH HOLD REVIEW (2026-12-07): recheck UNCONDITIONALLY.
  -- The old code only rechecked when the first read saw a party,
  -- so a campaign that gained a party between the plain read and
  -- the campaign lock (null -> party) sailed through with no
  -- party row locked at all, and a campaign deleted between the
  -- reads was never noticed. The re-read below always runs: a
  -- missing row fails closed, and any party change — including
  -- null -> party — raises instead of emitting against the wrong
  -- (or unlocked) party.
  select party_id into v_party_under_lock
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'achievement: campaign % vanished mid-transaction; refusing to emit.', p_campaign_id;
  end if;
  if v_party_under_lock is distinct from v_party then
    raise exception 'achievement: campaign % moved parties mid-transaction; refusing to emit against a stale party.', p_campaign_id;
  end if;
end;
$function$;

revoke all on function public.achievement_pre_lock_campaign_chain(uuid)
  from public, anon, authenticated;

-- re-evaluate the caller's own recent events (e.g. after a missed
-- insert-time evaluation). Event replay ONLY: it never derives an
-- award from a source table, so it cannot invent history a missing
-- event never recorded. A missing event stays missing unless
-- authoritative evidence reconstructs it (that is the backfill's
-- job, with its provable-only rules — not a runtime reconcile).
-- Idempotent: awards use ON CONFLICT DO NOTHING, so re-running
-- never double-awards. p_days is clamped to 1..30 (default 7) so a
-- caller cannot ask for an unbounded scan.
create or replace function public.recheck_achievements(
  p_days integer default 7)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_new jsonb := '[]'::jsonb;
  v_one jsonb;
  v_days integer := greatest(least(coalesce(p_days, 7), 30), 1);
begin
  if auth.uid() is null then
    raise exception 'recheck_achievements requires a signed-in user.';
  end if;
  for v_ev in
    select id from public.achievement_events
     where user_id = auth.uid()
       and created_at >= now() - make_interval(days => v_days)
     order by created_at asc
  loop
    v_one := public.evaluate_achievements(v_ev.id);
    v_new := v_new || v_one;
  end loop;
  return v_new;
end;
$function$;

-- Migration-time validation for the rule registry. Raises on any
-- definition row (active or not) that the evaluator cannot run
-- honestly. This runs at migration time (see the post-check DO
-- block), NOT per event — so a malformed definition can never abort
-- a gameplay write; the migration fails instead, before any event
-- is recorded. evaluate_achievements itself only raises for an
-- unknown rule_type / state_rule.
--
-- Two entry points (third hold review, 2026-12-06):
--   * validate_achievement_definition_row(p_def) validates ONE row.
--     The BEFORE trigger on achievement_definitions calls it with
--     NEW — the row being written. (The old trigger called the
--     whole-registry validator, which only ever saw STORED rows:
--     on INSERT the new row was not in the table yet, and on UPDATE
--     the stored row was the OLD one — so a malformed NEW row
--     sailed straight through. Validating NEW is the whole point.)
--   * validate_achievement_definitions() loops the stored registry
--     through the same row check, for migration-time validation.
create or replace function public.validate_achievement_definition_row(
  p_def public.achievement_definitions)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_step integer;
  v_prev integer;
begin
    -- Every rule type fires on an event_type: a definition with no
    -- event_type can never be loaded by the evaluator, so it is
    -- rejected here instead of sitting in the registry looking live.
    if p_def.event_type is null or btrim(p_def.event_type) = '' then
      raise exception 'achievement definition % (%): event_type is required.',
        p_def.key, p_def.rule_type;
    end if;

    if p_def.rule_type = 'count_distinct'
       and (p_def.distinct_field is null
            or btrim(p_def.distinct_field) = '') then
      raise exception 'achievement definition % (count_distinct): distinct_field is required.',
        p_def.key;
    end if;

    if p_def.rule_type = 'event_flag'
       and (p_def.flag_field is null or btrim(p_def.flag_field) = '') then
      raise exception 'achievement definition % (event_flag): flag_field is required.',
        p_def.key;
    end if;

    if p_def.tier_steps is not null then
      -- tier_steps values must be integers >= 1 (integer[] by type).
      foreach v_step in array p_def.tier_steps loop
        if v_step < 1 then
          raise exception 'achievement definition %: tier_steps must be >= 1 (got %).',
            p_def.key, v_step;
        end if;
      end loop;
    end if;

    if p_def.rule_type in ('count_events', 'count_distinct') then
      if p_def.tier_steps is null or cardinality(p_def.tier_steps) = 0 then
        raise exception 'achievement definition % (%): tier_steps must be non-empty.',
          p_def.key, p_def.rule_type;
      end if;
      v_prev := null;
      foreach v_step in array p_def.tier_steps loop
        if v_step <= 0 then
          raise exception 'achievement definition %: tier_steps must be > 0 (got %).',
            p_def.key, v_step;
        end if;
        if v_prev is not null and v_step <= v_prev then
          raise exception 'achievement definition %: tier_steps must be strictly ascending.',
            p_def.key;
        end if;
        v_prev := v_step;
      end loop;
    end if;

    if p_def.rule_type = 'threshold' then
      -- A bare threshold can never award: the evaluator only awards
      -- from tier_steps (a list) or tier_step (a step + cap). A
      -- threshold-only row would sit in the registry looking live
      -- while no event could ever earn it, so it is rejected here
      -- (second hold review, 2026-12-06). `threshold` is
      -- documentation of the first tier, not an award path.
      if p_def.tier_steps is null and p_def.tier_step is null then
        raise exception 'achievement definition % (threshold): needs tier_steps or tier_step; a bare threshold cannot award.',
          p_def.key;
      end if;
      if p_def.tier_step is not null and p_def.tier_step <= 0 then
        raise exception 'achievement definition %: tier_step must be > 0 (got %).',
          p_def.key, p_def.tier_step;
      end if;
      if p_def.tier_cap is not null
         and p_def.tier_step is not null
         and p_def.tier_cap < p_def.tier_step then
        raise exception 'achievement definition %: tier_cap (%) must be >= tier_step (%).',
          p_def.key, p_def.tier_cap, p_def.tier_step;
      end if;
      -- A threshold awards from a payload field (third hold review,
      -- 2026-12-06): value_source 'max_gold_on_hand' is retired —
      -- the evaluator never reads live balances, so no definition
      -- may use it.
      if p_def.value_field is null then
        raise exception 'achievement definition % (threshold): needs value_field (a payload field).',
          p_def.key;
      end if;
      if p_def.value_source = 'max_gold_on_hand' then
        raise exception 'achievement definition % (threshold): value_source ''max_gold_on_hand'' is retired (2026-12-06); the evaluator never reads live balances.',
          p_def.key;
      end if;
    end if;

    if p_def.rule_type = 'state_check'
       and (p_def.state_rule is null or btrim(p_def.state_rule) = '') then
      raise exception 'achievement definition % (state_check): state_rule is required.',
        p_def.key;
    end if;

    if p_def.payload_filter is not null
       and jsonb_typeof(p_def.payload_filter) <> 'object' then
      raise exception 'achievement definition %: payload_filter must be a JSON object.',
        p_def.key;
    end if;
end;
$function$;

create or replace function public.validate_achievement_definitions()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_def public.achievement_definitions;
begin
  for v_def in select * from public.achievement_definitions loop
    perform public.validate_achievement_definition_row(v_def);
  end loop;
end;
$function$;

-- ============================================================================
-- 4. RLS + grants (Phase B style: explicit revokes, exact grants)
-- ============================================================================

alter table public.achievement_events enable row level security;
alter table public.achievement_definitions enable row level security;

drop policy if exists "Own events read" on public.achievement_events;
create policy "Own events read" on public.achievement_events
  for select using (user_id = auth.uid());

drop policy if exists "Definitions read" on public.achievement_definitions;
create policy "Definitions read" on public.achievement_definitions
  for select using (auth.uid() is not null);

-- No INSERT / UPDATE / DELETE policies on either table: only
-- security-definer functions write them.
revoke all on public.achievement_events from public, anon, authenticated;
revoke all on public.achievement_definitions from public, anon, authenticated;
grant select on public.achievement_events to authenticated;
grant select on public.achievement_definitions to authenticated;

revoke all on function public.record_achievement_event(
  uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)
  from public, anon, authenticated;
revoke all on function public.evaluate_achievements(uuid, boolean)
  from public, anon, authenticated;
revoke all on function public.recheck_achievements(integer)
  from public, anon;
grant execute on function public.recheck_achievements(integer)
  to authenticated;

-- reconcile_achievements() is DELETED by the second hold review
-- (2026-12-06): no grant, and any copy left by an earlier draft run
-- is dropped so a stale overload cannot survive beside this chunk.
drop function if exists public.reconcile_achievements();

-- Effective EXECUTE on EVERY overload (second hold review,
-- 2026-12-06): the 10-arg signature above is the only one this chunk
-- creates, but record_achievement_event's defaults also make it
-- callable with fewer arguments, and an earlier draft may have left
-- a shorter overload behind. Revoking one signature is not enough:
-- loop pg_proc and revoke execute on every overload of the two
-- server-only entry points.
do $do$
declare
  v_fn record;
begin
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    -- REVOKE takes a function name, not an oid variable, so the
    -- revoke is built dynamically from the regprocedure identity
    -- (which carries the argument list, so each overload is exact).
    execute format('revoke all on function %s from public, anon, authenticated',
                   v_fn.oid::regprocedure);
  end loop;
end
$do$;

-- Runtime guard for later edits (second hold review, 2026-12-06;
-- tightened by the third, 2026-12-06): migration-time validation
-- does not protect a definition edited or inserted AFTER the
-- migration runs. A BEFORE trigger validates the NEW row on every
-- insert/update, so a malformed definition can never be saved. (The
-- old trigger re-validated the whole stored registry instead — which
-- never saw NEW at all — so a malformed insert or update sailed
-- through.) The evaluator's per-definition exception guard is the
-- backstop if one ever slips through.
create or replace function public.trg_validate_achievement_definition()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- Validate NEW, not the stored rows: on INSERT the new row is not