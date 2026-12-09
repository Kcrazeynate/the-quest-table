select event_type, count(*) as events, count(distinct user_id) as users
  from public.achievement_events
 where origin = 'backfill'
 group by event_type order by event_type;
