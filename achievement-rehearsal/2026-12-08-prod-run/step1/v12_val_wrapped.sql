do $$
begin
  -- threshold-only insert must be rejected
  begin
    insert into public.achievement_definitions (key, rule_type, event_type, threshold, active)
    values ('__scratch_threshold_only','threshold','gold_gained',500,false);
    raise exception 'VALIDATOR FAILED: threshold-only insert accepted';
  exception when others then
    if sqlerrm like 'VALIDATOR FAILED%' then raise; end if;
    raise notice 'threshold-only rejected: %', sqlerrm;
  end;
  -- treasure_hunter update to threshold-only must be rejected
  begin
    update public.achievement_definitions set tier_steps=null, tier_step=null where key='treasure_hunter';
    raise exception 'VALIDATOR FAILED: treasure_hunter threshold-only update accepted';
  exception when others then
    if sqlerrm like 'VALIDATOR FAILED%' then raise; end if;
    raise notice 'treasure_hunter update rejected: %', sqlerrm;
  end;
  -- retired value_source must be rejected
  begin
    insert into public.achievement_definitions (key, rule_type, event_type, value_source, value_field, active)
    values ('__scratch_maxgold','count_events','gold_gained','max_gold_on_hand','gold_to',false);
    raise exception 'VALIDATOR FAILED: max_gold_on_hand insert accepted';
  exception when others then
    if sqlerrm like 'VALIDATOR FAILED%' then raise; end if;
    raise notice 'max_gold_on_hand rejected: %', sqlerrm;
  end;
end $$;
select (select count(*) from public.achievement_definitions where key like '__scratch%') as scratch_rows,
       (select tier_step from public.achievement_definitions where key='treasure_hunter') as treasure_tier_step;
