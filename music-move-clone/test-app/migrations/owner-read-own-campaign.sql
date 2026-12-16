-- Owner can read their own campaign (fix for new-user campaign creation).
--
-- Root cause (2026-12-03, found by testing as Rick): the app's createCampaign
-- does .insert({...}).select("id").single(), an INSERT ... RETURNING. The
-- INSERT policy passes, but the RETURNING (select-back) was blocked by the
-- SELECT policy "Public campaigns readable", because a new campaign is
-- private, the owner is not yet a member (the membership insert is a
-- separate call after), and the owner is not an admin. So the select
-- returned no rows, PostgREST reported the whole statement as 42501, and
-- the insert rolled back. No campaign was created. This hit every brand-new
-- user creating their first campaign from the home screen.
--
-- Fix: let the owner read their own campaign. Add owner_id = auth.uid()
-- to the SELECT policy. The owner already passes the INSERT policy
-- (owner_id = auth.uid()), so this only extends the read to match.
-- Verified live 2026-12-03: the same INSERT as Rick succeeds without the
-- return header and fails with it, before this fix.

drop policy if exists "Public campaigns readable" on public.campaigns;
create policy "Public campaigns readable" on public.campaigns for select
  using (is_public = true or public.is_campaign_member(id) or public.is_admin() or owner_id = auth.uid());
