select id as attestation_id, started_at, ended_at, scope, note, recorded_at
  from public.achievement_writer_pause_attestation
 where scope = 'wave1-backfill'
 order by started_at desc limit 1;
