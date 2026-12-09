select run_id, section,
       sum(inserted_events) as events_inserted,
       sum(new_awards) as new_awards,
       sum(skipped) as skipped,
       max(run_at) as last_run_at
  from public.achievement_backfill_runs
 group by run_id, section order by run_id, section;
