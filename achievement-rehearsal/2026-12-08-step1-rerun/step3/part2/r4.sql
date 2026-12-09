select run_id, started_at, completed_at, status, freeze_hash,
       candidate_count
  from public.achievement_backfill_run_log
 order by started_at desc;
