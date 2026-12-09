select f.frozen_at, f.candidates_hash as sealed_hash,
       f.candidate_count as sealed_candidates,
       (select count(*) from public.achievement_backfill_candidates) as candidates_now,
       public.achievement_backfill_candidates_hash() as hash_now
  from public.achievement_backfill_freeze f where f.id = 1;
