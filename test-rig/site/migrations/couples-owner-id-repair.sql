-- Couples campaign owner_id repair (Nathan, 2026-12-04):
-- "Nathan & Angela" is a legacy row whose campaigns.owner_id is
-- NULL, even though Nathan is 'owner' in campaign_members (joined
-- 2026-11-27). Set it to Nathan so the row agrees with the
-- membership. One row only; the other campaigns already have an
-- owner_id ("new test" is Angela after the 2026-12-04 transfer,
-- "The Toll at Hollow Creek" is Rick). Safe to re-run: the update
-- only fires where owner_id is still null.
update public.campaigns
set owner_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
  and owner_id is null;

-- Verify (expect owner_id = b9544048, Nathan):
-- select id, name, owner_id from public.campaigns
-- where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d';
