select count(*) as achievement_tables from information_schema.tables where table_schema='public' and table_name like 'achievement%';
select count(*) as campaigns, count(*) filter (where first_started_at is not null) as marked from public.campaigns;
