select
  (select count(*) from public.achievement_definitions) as definitions_total,
  (select count(*) from public.achievement_definitions where active) as definitions_active,
  (select count(*) from public.achievement_events) as events,
  (select count(*) from public.campaign_completion_snapshots) as snapshots,
  (select count(*) from public.achievement_tracker_launch) as launch_rows,
  (select count(*) from public.achievement_definitions where value_source='max_gold_on_hand') as retired_value_source,
  (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='reconcile_achievements') as reconcile_funcs;
