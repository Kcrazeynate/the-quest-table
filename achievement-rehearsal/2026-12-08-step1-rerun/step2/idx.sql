select indexname, indexdef from pg_indexes where schemaname='public' and indexname like '%snapshot%';
