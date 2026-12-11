CREATE OR REPLACE FUNCTION public.evaluate_achievements(p_event_id uuid, p_strict boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        -- Q4 LOCKED, snapshot-based: everything comes from this
        -- story_started event's own payload (predecessor roster and
        -- new roster snapshotted at trigger time). No live reads of
        -- campaigns / campaign_members here.
        -- "Players" means people at the table, DM included: a duo of
        -- player + DM must be able to earn it.
        v_ok := (v_ev.payload ->> 'predecessor_campaign_id') is not null
          and coalesce(public.achievement_safe_int(v_ev.payload, 'overlap'), 0) >= 2
          and (v_ev.payload -> 'predecessor_members') ? v_ev.user_id::text
          and (v_ev.payload -> 'new_members') ? v_ev.user_id::text;
      elsif v_def.state_rule = 'story_worth_playing' then
        -- Another player started one of my published stories.
        -- INERT IN WAVE 1 (seventh hold review, 2026-12-06): the
        -- definition is inactive and no author event is emitted
        -- anywhere, so this branch can never award. It is kept
        -- (not deleted) so the rule survives for the day the badge
        -- returns with a start-flow binding. The sixth-hold
        -- design counted canonical author events (key
        -- 'story-copy:<source>:<campaign>'); roster events carry
        -- author_id NULL and can never count here.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'story_started'
           and e.payload ->> 'author_id' = v_ev.user_id::text
           and e.payload ->> 'starter_id' is distinct from v_ev.user_id::text;
        v_ok := v_count >= 1;
      else
        raise exception 'unknown state_rule % for %.',
          v_def.state_rule, v_def.key;
      end if;
      if v_ok then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    else
      raise exception 'unknown rule_type % for %.',
        v_def.rule_type, v_def.key;
    end if;
    -- Merge point (fourth hold review, 2026-12-06): this line runs
    -- only if the whole definition block above completed without
    -- raising, so every award in v_def_new has a surviving insert
    -- behind it. An exception anywhere above skips this merge and
    -- the handler below reports the definition as skipped — its
    -- rolled-back awards never reach the recorder's return value.
    v_new := v_new || v_def_new;
  exception when others then
    -- Runtime guard (second hold review, 2026-12-06): one bad
    -- definition or malformed payload must not abort the gameplay
    -- transaction that emitted the event. The failing definition is
    -- skipped with a warning (visible in Postgres logs); the other
    -- definitions for this event still evaluate. The subtransaction
    -- rolls back any partial award the failed definition made, and
    -- its per-definition accumulator (v_def_new) is never merged
    -- into the returned list (fourth hold review, 2026-12-06), so
    -- the recorder cannot report a rolled-back award as earned.
    -- Migration-time validation + the definitions row trigger catch
    -- bad definitions at write time; this is the last line of
    -- defence, not the first.
    -- STRICT MODE (thirteenth hold review, 2026-12-07): the
    -- backfill must NOT fail soft — a warning there would let the
    -- recorder report an inserted event, the section count it,
    -- and the run finish, while on rerun the duplicate key returns
    -- without reevaluating. In strict mode the failure RAISES
    -- instead, so the calling section transaction rolls back
    -- whole and the run cannot complete until it is fixed.
    if coalesce(p_strict, false) then
      raise exception 'evaluate_achievements: definition % failed for event %: %',
        v_def.key, p_event_id, sqlerrm;
    end if;
    raise warning 'evaluate_achievements: skipping definition % for event %: %',
      v_def.key, p_event_id, sqlerrm;
  end;
  end loop;

  return v_new;
end;
$function$
