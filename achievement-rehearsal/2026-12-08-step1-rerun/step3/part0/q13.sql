select 'not_backfilled_quests_done' as source, count(*) as rows
  from public.quests q
 where q.status = 'Done';
