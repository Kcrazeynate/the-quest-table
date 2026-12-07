ampaign_completed',
   null, null, null, null, null, null, 'payload', null, null,
   'table_regular', true),

  ('character_for_every_occasion', 'Character for Every Occasion', 'character-for-every-occasion',
   'Create characters from 3 different classes.',
   'count_distinct', 'character_created',
   null, array[3], null, null, 'class', null, 'payload',
   null, null, null, true),

  -- Wave 2: inactive until chunk 2 (rolls.natural, combatants.is_boss,
  -- record_combat_outcome) lands. Evaluator ignores inactive rows.
  ('natural_20', 'Natural 20', 'natural-20',
   'Roll a natural 20.',
   'first_event', 'roll',
   null, null, null, null, null, null, 'payload',
   '{"natural": 20}'::jsonb, null, null, false),

  ('natural_1', 'It Could Have Gone Better', 'natural-1',
   'Roll a natural 1.',
   'first_event', 'roll',
   null, null, null, null, null, null, 'payload',
   '{"natural": 1}'::jsonb, null, null, false),

  ('boss_slayer', 'Boss Slayer', 'boss-slayer',
   'Defeat a boss.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'boss_defeated', null, false),

  ('flawless_victory', 'Flawless Victory', 'flawless-victory',
   'Win a combat without anyone dropping to 0 HP.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'flawless', null, false),

  ('lifesaver', 'Lifesaver', 'lifesaver',
   'Heal or revive a downed party member.',
   'event_flag', 'heal',
   null, null, null, null, null, null, 'payload',
   null, 'target_was_down', null, false),

  ('back_from_the_brink', 'Back from the Brink', 'back-from-the-brink',
   'Survive death saving throws: 3 successes after at least 1 failure.',
   'event_flag', 'death_save',
   null, null, null, null, null, null, 'payload',
   null, 'stabilized', null, false),

  ('last_one_standing', 'Last One Standing', 'last-one-standing',
   'Be the only party member still conscious at the end of a fight.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'last_one_standing', null, false)
on conflict (key) do update set
  name = excluded.name,
  image = excluded.image,
  how = excluded.how,
  rule_type = excluded.rule_type,
  event_type = excluded.event_type,
  threshold = excluded.threshold,
  tier_steps = excluded.tier_steps,
  tier_step = excluded.tier_step,
  tier_cap = excluded.tier_cap,
  distinct_field = excluded.distinct_field,
  value_field = excluded.value_field,
  value_source = excluded.value_source,
  payload_filter = excluded.payload_filter,
  flag_field = excluded.flag_field,
  state_rule = excluded.state_rule,
  active = excluded.active;

-- ============================================================================
-- 3. Evaluator
-- ============================================================================

-- Safe integer read from a payload: returns NULL (never raises) when
-- the field is missing or is not a plain integer. Migration-time
-- validation cannot protect against a malformed payload arriving
-- later, so every payload cast in the evaluator goes through here
-- (second hold review, 2026-12-06). A bad value reads as NULL and
-- the rule is skipped; it never aborts the gameplay transaction.
create or replace function public.achievement_safe_int(
  p_payload jsonb, p_field text)
returns integer
language sql
immutable
set search_path = ''
as $function$
  select case
    when p_payload is null or p_field is null then null
    when (p_payload ->> p_field) ~ '^-?[0-9]+$'
      then (p_payload ->> p_field)::integer
    else null
  end;
$function$;

-- Award one (key, tier) if not already earned; append to v_new when it
-- is a genuinely new award (ON CONFLICT DO NOTHING ... RETURNING only
-- returns a row on insert).
-- THIRTEENTH HOLD REVIEW (2026-12-07): strict mode. Live gameplay
-- calls with p_strict = false (default) and keeps the fail-soft
-- warning: one bad definition must not abort a gameplay
-- transaction. The BACKFILL calls with p_strict = true: a definition
-- failure there RAISES, the section transaction rolls back whole
-- (no result row, no partial events), and the run can never
-- complete clean — it must be marked failed, fixed, and re-run.
-- That is what makes "zero inserts, zero awards" on a rerun prove
-- evaluation succeeded, not just idempotency: a first-run failure
-- cannot hide behind a duplicate-key skip, because a failed
-- section inserted nothing at all.
create or replace function public.evaluate_achievements(p_event_id uuid, p_strict boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_def record;
  v_new jsonb := '[]'::jsonb;
  -- Per-definition accumulator (fourth hold review, 2026-12-06):
  -- awards a definition earned are collected here and merged into
  -- v_new ONLY at the end of that definition's guarded block (see
  -- the merge just before the exception handler). If the block
  -- raises after inserting an award, the subtransaction rolls the
  -- insert back — and the award must not survive in the returned
  -- list. Appending straight to v_new kept rolled-back rows in
  -- the recorder's {"awards": [...]} return.
  v_def_new jsonb := '[]'::jsonb;
  v_count integer;
  v_value integer;
  v_max_tier integer;
  v_tier integer;
  v_rk text;
  v_rt integer;
  v_ok boolean;
begin
  select id, user_id, event_type, campaign_id, party_id, character_id,
         payload, created_at
    into v_ev
    from public.achievement_events where id = p_event_id;
  if not found then
    raise exception 'evaluate_achievements: event % not found.', p_event_id;
  end if;

  for v_def in
    select *
      from public.achievement_definitions
     where active is true
       and event_type = v_ev.event_type
     order by key
  loop
  begin
    v_ok := false;
    v_count := null;
    v_value := null;
    v_def_new := '[]'::jsonb;

    if v_def.rule_type = 'first_event' then
      -- Current event included: count >= 1 means "has happened".
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_count >= 1 then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'count_events' then
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'count_distinct' then
      select count(distinct (e.payload ->> v_def.distinct_field))::integer
        into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter)
         and nullif(e.payload ->> v_def.distinct_field, '') is not null;
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'threshold' then
      -- Event-only (third hold review, 2026-12-06): the value comes
      -- from THIS event's payload, never from a fresh read of a
      -- source table. For treasure_hunter that is gold_to — the
      -- balance recorded when the gold changed (Q1 LOCKED: current
      -- gold on hand; spending afterwards never revokes). The old
      -- live max(characters.gold) read is gone: it let recheck
      -- award from a current balance with no gold event behind it.
      -- A balance that reached 500 GP without an event earns
      -- nothing, on insert or on recheck.
      if v_def.value_field is not null then
        v_value := public.achievement_safe_int(v_ev.payload, v_def.value_field);
      else
        -- No usable value in this event's payload: skip it. A bad
        -- payload must not fail the gameplay transaction that emitted
        -- the event (safe-int read above returns NULL for a malformed
        -- value; the per-definition exception guard is the backstop).
        -- Malformed definitions are caught at migration time by
        -- validate_achievement_definitions() and at edit time by the
        -- definitions row trigger, not here.
        v_value := null;
      end if;
      if v_value is not null then
        if v_def.tier_steps is not null then
          foreach v_tier in array v_def.tier_steps loop
            if v_value >= v_tier then
              insert into public.user_achievements (user_id, key, tier)
              values (v_ev.user_id, v_def.key, v_tier)
              on conflict do nothing
              returning key, tier into v_rk, v_rt;
              if found then
                v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
              end if;
            end if;
          end loop;
        elsif v_def.tier_step is not null then
          -- Every multiple of tier_step up to tier_cap (treasure: 500s).
          v_max_tier := least(
            (v_value / v_def.tier_step) * v_def.tier_step,
            coalesce(v_def.tier_cap, 2147483647));
          for v_tier in
            select generate_series(v_def.tier_step, v_max_tier, v_def.tier_step)
          loop
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end loop;
        end if;
      end if;

    elsif v_def.rule_type = 'event_flag' then
      -- Text comparison, not a ::boolean cast: a malformed payload
      -- value ('yes', '1') reads as false instead of raising.
      if (v_ev.payload ->> v_def.flag_field) = 'true' then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'state_check' then
      v_ok := false;
      if v_def.state_rule = 'both_sides' then
        -- One completed campaign as player, a different one as DM/owner.
        -- Roles come from the campaign_completed events' payloads,
        -- snapshotted from campaign_members.role at completion time.
        v_ok := exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' in ('dm', 'owner'))
          and exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' = 'player'
             and e.payload ->> 'campaign_id' not in (
               select x.payload ->> 'campaign_id'
                 from public.achievement_events x
                where x.user_id = v_ev.user_id
                  and x.event_type = 'campaign_completed'
                  and x.payload ->> 'role' in ('dm', 'owner')));
      elsif v_def.state_rule = 'table_regular' then
        -- 3 completed campaigns at this table (Q3 LOCKED), with the
        -- promised two-member gate: only completions whose snapshot
        -- member_count was >= 2 count. member_count is snapshotted
        -- into the campaign_completed payload at trigger time.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'campaign_completed'
           and e.payload ->> 'party_id' = v_ev.payload ->> 'party_id'
           and coalesce(public.achievement_safe_int(e.payload, 'member_count'), 0) >= 2;
        v_ok := v_count >= 3;
      elsif v_def.state_rule = 'story_continues' then
  