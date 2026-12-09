select id, frozen_at, candidates_hash, candidate_count from public.achievement_backfill_freeze;
select section, count(*) as candidates from public.achievement_backfill_candidates group by section order by section;
