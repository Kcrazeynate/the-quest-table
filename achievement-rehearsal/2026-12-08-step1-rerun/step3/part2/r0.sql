select f.frozen_at as seal_frozen_at, f.candidates_hash as seal_hash,
       f.candidate_count as seal_count,
       public.achievement_backfill_candidates_hash() as hash_now,
       (f.candidates_hash = public.achievement_backfill_candidates_hash())
         as seal_matches_table
  from public.achievement_backfill_freeze f where f.id = 1;
