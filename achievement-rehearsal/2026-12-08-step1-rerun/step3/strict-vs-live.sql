begin;
create temp table strict_out(k text, v text);
alter table public.achievement_definitions disable trigger validate_achievement_definition;
insert into public.achievement_definitions (key, name, image, how, rule_type, event_type, value_field, tier_step, value_source, active)
values ('bogus_test_def', 'Bogus Test', 'bogus', 'test only', 'threshold', 'character_created', 'gold', 0, 'payload', true);
do $$ declare v jsonb; begin
  v := public.evaluate_achievements('1d5a8ec1-5fb1-432c-9beb-49886ac604db', true);
  insert into strict_out values ('a-strict', 'NO-RAISE ' || coalesce(v::text,''));
exception when others then
  insert into strict_out values ('a-strict', 'RAISED ' || sqlstate || ' ' || sqlerrm);
end $$;
do $$ declare v jsonb; begin
  v := public.evaluate_achievements('1d5a8ec1-5fb1-432c-9beb-49886ac604db', false);
  insert into strict_out values ('b-nonstrict', 'OK ' || coalesce(v::text,''));
exception when others then
  insert into strict_out values ('b-nonstrict', 'RAISED ' || sqlstate || ' ' || sqlerrm);
end $$;
select public.begin_backfill_run('0ac2f5f1-032a-4cd4-91c1-c5cfd5e0a1ba');
do $$ begin
  perform public.run_backfill_section('0ac2f5f1-032a-4cd4-91c1-c5cfd5e0a1ba', 'character_created');
  insert into strict_out values ('c-section', 'NO-RAISE');
exception when others then
  insert into strict_out values ('c-section', 'RAISED ' || sqlstate || ' ' || sqlerrm);
end $$;
select 'c-rows' as k, count(*)::text as v from public.achievement_backfill_runs where run_id = '0ac2f5f1-032a-4cd4-91c1-c5cfd5e0a1ba';
select * from strict_out;
rollback;
