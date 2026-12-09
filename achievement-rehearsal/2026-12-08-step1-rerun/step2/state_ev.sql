select user_id, event_type, campaign_id, party_id, character_id, idempotency_key, payload from public.achievement_events order by created_at;
