select count(*) as has_first_started from information_schema.columns where table_schema='public' and table_name='campaigns' and column_name='first_started_at';
