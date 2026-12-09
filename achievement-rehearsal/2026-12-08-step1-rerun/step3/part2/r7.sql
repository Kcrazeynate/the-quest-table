select origin, event_type, count(*) as events,
       count(distinct user_id) as users
  from public.achievement_events
 group by origin, event_type order by origin, event_type;
