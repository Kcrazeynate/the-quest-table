set role authenticated;
select set_config('request.jwt.claims', '{"sub": "485c0585-750d-4c48-8e05-3c2751f87746", "role": "authenticated", "aud": "authenticated"}', false);
select auth.uid();
