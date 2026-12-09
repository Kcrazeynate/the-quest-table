select section, count(*) as candidates
  from public.achievement_backfill_candidates
 group by section order by section;
