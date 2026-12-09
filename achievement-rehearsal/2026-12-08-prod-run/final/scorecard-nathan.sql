begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"b9544048-5add-48bf-b465-24cd339c5bb0","role":"authenticated"}', true);
select public.get_profile_scorecard('b9544048-5add-48bf-b465-24cd339c5bb0') as scorecard;
rollback;
