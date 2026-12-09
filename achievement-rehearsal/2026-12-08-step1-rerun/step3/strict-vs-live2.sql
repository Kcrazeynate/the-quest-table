begin;
create temp table strict_out(k text, v text);
alter table public.achievement_definitions disable trigger validate_achievement_definition;
insert into public.achievement_definitions (key, name, image, how, rule_type, event_type, value_field, tier_step, value_source, active)
values ('bogus_test_def', 'Bogus Test', 'bogus', 'test only', 'threshold', 'character_created', 'gold', 0, 'payload', true);
select public.begin_backfill_run('ec9b51eb-c43d-4eac-8913-ae19d136742f');
do $$ begin
  perform public.run_backfill_section('ec9b51eb-c43d-4eac-8913-ae19d136742f', 'character_created');
  insert into strict_out values ('c-section', 'NO-RAISE');
exception when others then
  insert into strict_out values ('c-section', 'RAISED ' || sqlstate || ' ' || sqlerrm);
end $$;
select json_agg(json_build_object('k', k, 'v', v)) as out from (
  select k, v from strict_out
  union all
  select 'c-rows', count(*)::text from public.achievement_backfill_runs where run_id = 'ec9b51eb-c43d-4eac-8913-ae19d136742f'
  union all
  select 'c-run-status', coalesce((select status from public.achievement_backfill_run_log where run_id = 'ec9b51eb-c43d-4eac-8913-ae19d136742f'), 'none')
) s;
rollback;
