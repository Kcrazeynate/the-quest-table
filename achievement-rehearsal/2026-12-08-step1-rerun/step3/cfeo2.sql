select count(distinct (payload->>'class')) as distinct_classes from public.achievement_events where user_id='b9544048-5add-48bf-b465-24cd339c5bb0' and event_type='character_created';
