update public.achievement_writer_pause_attestation set ended_at = now() where ended_at is null and scope = 'wave1-backfill' returning id, started_at, ended_at, scope;
