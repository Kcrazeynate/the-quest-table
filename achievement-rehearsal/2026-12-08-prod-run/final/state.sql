select (select count(*) from public.achievement_definitions) as defs_total,
(select count(*) from public.achievement_definitions where active) as defs_active,
(select count(*) from public.achievement_events) as events,
(select count(*) from public.achievement_events where origin='backfill') as backfill_events,
(select count(*) from public.achievement_events where origin='live') as live_events,
(select count(*) from public.user_achievements) as total_awards,
(select count(*) from public.campaign_completion_snapshots) as snapshots;
