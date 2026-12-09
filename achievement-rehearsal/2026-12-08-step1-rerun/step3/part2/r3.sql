select run_id, started_at, status, freeze_hash, candidate_count,
       freeze_frozen_at,
       (freeze_hash = (select candidates_hash from public.achievement_backfill_freeze where id = 1))
         as hash_matches_seal,
       (candidate_count = (select candidate_count from public.achievement_backfill_freeze where id = 1))
         as count_matches_seal,
       (freeze_frozen_at = (select frozen_at from public.achievement_backfill_freeze where id = 1))
         as frozen_at_matches_seal
  from public.achievement_backfill_run_log order by started_at desc;
