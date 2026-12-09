select id as audit_id, freeze_hash, audited_at, evaluated,
       repaired_awards, failures, first_failure, status,
       live_event_count as audited_live_events,
       live_event_max_at as audited_newest_live_event_at,
       live_event_max_id as audited_newest_live_event_id,
       (select count(*) from public.achievement_events where origin = 'live') as live_events_now,
       (select max(created_at) from public.achievement_events where origin = 'live') as newest_live_event_at_now
  from public.achievement_live_audit_log
 where freeze_hash = (select candidates_hash from public.achievement_backfill_freeze where id = 1)
 order by audited_at desc, id desc limit 1;
