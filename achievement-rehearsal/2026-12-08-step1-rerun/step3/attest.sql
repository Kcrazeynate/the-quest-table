insert into public.achievement_writer_pause_attestation (started_at, ended_at, scope, note) values (now(), null, 'wave1-backfill', 'writers paused before Part 1') returning id, started_at, scope;
