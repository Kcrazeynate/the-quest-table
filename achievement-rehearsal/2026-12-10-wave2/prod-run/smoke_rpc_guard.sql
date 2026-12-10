-- Smoke probe: record_combat_outcome must refuse a caller with no
-- signed-in identity (this Management-API context has auth.uid() =
-- null). Expected: exception 'record_combat_outcome requires a
-- signed-in caller.' and zero state change (the guard raises before
-- anything is read or written).
select public.record_combat_outcome(
  (select id from public.campaigns limit 1),
  'smoke-probe', false, false, '{}'::uuid[], '{}'::uuid[]);
