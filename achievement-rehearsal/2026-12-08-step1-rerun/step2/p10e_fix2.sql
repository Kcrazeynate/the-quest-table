select count(*) as n from public.achievement_events where event_type='story_started' and payload->>'author_id'='485c0585-750d-4c48-8e05-3c2751f87746';
