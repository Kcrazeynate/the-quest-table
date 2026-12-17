-- Push device toggles + ownership (v187/v188).
-- Two changes in one run:
-- 1. An enabled flag so a device can be paused from the
--    Notifications device list without unsubscribing. Existing rows
--    default to enabled, so nothing changes until someone flips a
--    toggle.
-- 2. An owner on every subscription. The device list shows only the
--    signed-in user's own devices, and the row policy enforces it:
--    nobody can read or flip another person's devices. The three
--    rows in the table today are backfilled by their labels
--    (Nathan's iphone and Nathans PC belong to Nathan, Angela's
--    phone belongs to Angela). The app writes user_id on subscribe
--    from v188 on.
-- Single chunk. Run it once and report the result.
begin;
alter table public.push_subscriptions add column if not exists enabled boolean not null default true;
alter table public.push_subscriptions add column if not exists user_id uuid;
update public.push_subscriptions set user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0' where label in ('Nathan’s iphone', 'Nathans PC');
update public.push_subscriptions set user_id = '3872e26d-70db-400d-a1cc-126d91e80654' where label = 'Angela’s phone';
grant select, insert, update, delete on public.push_subscriptions to anon, authenticated;
drop policy if exists "anon all" on public.push_subscriptions;
create policy "owner all" on public.push_subscriptions for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
commit;
