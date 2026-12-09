select (select count(*) from public.achievement_definitions) as defs_total,
 (select count(*) from public.achievement_definitions where active) as defs_active,
 (select count(*) from public.achievement_events) as events,
 (select count(*) from public.campaign_completion_snapshots) as snapshots,
 (select count(*) from public.achievement_tracker_launch) as launch_rows,
 (select count(*) from public.achievement_definitions where value_source='max_gold_on_hand') as max_gold_defs,
 (select count(*) from pg_proc where proname='reconcile_achievements') as reconcile_fns;
