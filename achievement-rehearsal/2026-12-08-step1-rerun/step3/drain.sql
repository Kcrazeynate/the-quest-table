select pid, state, now() - xact_start as xact_age, query from pg_stat_activity where state <> 'idle' and xact_start is not null and pid <> pg_backend_pid() and query not like '%pg_stat_activity%';
