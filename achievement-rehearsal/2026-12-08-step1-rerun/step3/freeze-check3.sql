select section, count(*) as n from public.achievement_backfill_candidates group by section order by section;
