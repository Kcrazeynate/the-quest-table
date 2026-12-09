begin;
set local role anon;
select count(*) from public.achievement_events;
rollback;
