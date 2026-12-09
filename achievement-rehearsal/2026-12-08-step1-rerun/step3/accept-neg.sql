begin;
update public.achievement_backfill_runs set new_awards = 1 where run_id = '76239e20-40f9-4bd5-9820-adee21516c51' and section = 'character_created';
select public.verify_backfill_acceptance('d01d3b0a-c55e-40a1-a266-72223bfd2062', '76239e20-40f9-4bd5-9820-adee21516c51', 'f5c56ea3-b90b-4883-87ae-630bad29c01d');
rollback;
