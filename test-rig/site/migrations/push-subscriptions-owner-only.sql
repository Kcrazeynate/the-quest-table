-- Push subscriptions are owner-only (2026-12-01, fix-batch item 39).
--
-- The 2026-11-30 push-subscriptions-enabled.sql migration added the
-- "owner all" policy (auth.uid() = user_id), but it only dropped the
-- old "anon all" policy. The older "Own read" / "Own insert" /
-- "Own update" / "Own delete" policies from phase1-step3-flip.sql
-- (and its part3 split) were left standing, and they let the
-- campaign DM read, update, and delete every subscription in the
-- campaign. RLS policies are OR-ed together, so the DM exception
-- still applied: Nathan, DM of the couples campaign, could see and
-- toggle Angela's phone. The device rows themselves are correct
-- (each row's user_id is its owner); only the policies are wrong.
--
-- Drop the four DM policies. "owner all" is then the only policy
-- left, so each person sees and controls only their own devices.
-- The push senders use the service key and bypass RLS, so sending
-- notifications is unaffected. No app change.
--
-- Run as one chunk in the SQL editor; expect
-- "Success. No rows returned".

begin;

drop policy if exists "Own read" on public.push_subscriptions;
drop policy if exists "Own insert" on public.push_subscriptions;
drop policy if exists "Own update" on public.push_subscriptions;
drop policy if exists "Own delete" on public.push_subscriptions;

commit;
