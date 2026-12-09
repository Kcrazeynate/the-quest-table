select fs.section, fs.candidates_hash as sealed_hash,
       fs.candidate_count as sealed_count,
       public.achievement_backfill_section_hash(fs.section) as hash_now,
       (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section) as count_now,
       (fs.candidates_hash = public.achievement_backfill_section_hash(fs.section)) as hash_matches,
       (fs.candidate_count = (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section)) as count_matches
  from public.achievement_backfill_freeze_sections fs order by fs.section;
