select user_id, section, count(*) from public.achievement_backfill_candidates group by user_id, section order by user_id, section;
