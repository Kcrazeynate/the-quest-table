begin;
update public.achievement_backfill_runs set new_awards = 1 where run_id = 'f246ce87-d34b-43de-b0ec-411b2e34833f' and section = 'character_created';
select public.verify_backfill_acceptance('4c3f5ed1-87b7-459c-98e4-1f0909d72f70', 'f246ce87-d34b-43de-b0ec-411b2e34833f', '6cc2385f-8746-4e04-b6ec-422dfd5e931d');
rollback;
