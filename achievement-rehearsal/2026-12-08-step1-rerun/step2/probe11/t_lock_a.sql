begin;
select * from public.parties where id='8d4d720c-41a4-4876-b1fe-25ce9ce0ffe4' for update;
select pg_sleep(8);
select 'A-committing' as s;
commit;
select 'A-done' as s;
