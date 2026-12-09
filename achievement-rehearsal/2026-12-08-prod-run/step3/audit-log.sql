select id, audited_at, evaluated, repaired_awards, failures, status from public.achievement_live_audit_log order by audited_at desc limit 3;
