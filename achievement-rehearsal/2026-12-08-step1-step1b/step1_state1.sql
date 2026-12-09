select count(*) as agg_in_public from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prokind='a';
select p.proname as agg_name from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prokind='a';
