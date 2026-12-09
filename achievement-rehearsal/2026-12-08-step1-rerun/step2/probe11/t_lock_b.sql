begin;
select * from public.parties where id='8d4d720c-41a4-4876-b1fe-25ce9ce0ffe4' for update;
select 'B-got-lock' as s;
commit;
select 'B-done' as s;
