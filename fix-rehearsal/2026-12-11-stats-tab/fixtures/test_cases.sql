-- Stats tab rehearsal: call get_profile_scorecard as several
-- viewers and collect the stats object per case into a temp table.
-- Run inside one transaction; rolled back at the end (read-only).
begin;
set local role authenticated;
create temp table stats_cases (case_name text, stats jsonb) on commit drop;

select set_config('request.jwt.claims', '{"sub":"f1111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
insert into stats_cases select 'f1_as_self', (public.get_profile_scorecard('f1111111-1111-4111-8111-111111111111') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"f3333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
insert into stats_cases select 'f1_as_stranger', (public.get_profile_scorecard('f1111111-1111-4111-8111-111111111111') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"f1111111-1111-4111-8111-111111111111","role":"authenticated"}', true);
insert into stats_cases select 'f2_as_f1', (public.get_profile_scorecard('f2222222-2222-4222-8222-222222222222') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"f2222222-2222-4222-8222-222222222222","role":"authenticated"}', true);
insert into stats_cases select 'f2_as_self', (public.get_profile_scorecard('f2222222-2222-4222-8222-222222222222') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"f3333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
insert into stats_cases select 'f3_as_self', (public.get_profile_scorecard('f3333333-3333-4333-8333-333333333333') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"b9544048-5add-48bf-b465-24cd339c5bb0","role":"authenticated"}', true);
insert into stats_cases select 'nathan_as_self', (public.get_profile_scorecard('b9544048-5add-48bf-b465-24cd339c5bb0') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"3872e26d-70db-400d-a1cc-126d91e80654","role":"authenticated"}', true);
insert into stats_cases select 'nathan_as_angela', (public.get_profile_scorecard('b9544048-5add-48bf-b465-24cd339c5bb0') -> 'stats');
insert into stats_cases select 'angela_as_self', (public.get_profile_scorecard('3872e26d-70db-400d-a1cc-126d91e80654') -> 'stats');

select set_config('request.jwt.claims', '{"sub":"91918c14-5d6c-4891-b111-4883b56329e7","role":"authenticated"}', true);
insert into stats_cases select 'angela_as_rick', (public.get_profile_scorecard('3872e26d-70db-400d-a1cc-126d91e80654') -> 'stats');
insert into stats_cases select 'rick_as_self', (public.get_profile_scorecard('91918c14-5d6c-4891-b111-4883b56329e7') -> 'stats');

select case_name, stats from stats_cases order by case_name;
rollback;
