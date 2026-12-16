-- Auto-complete a campaign when its last quest is marked Done.
-- Nathan (2026-12-04): marking a campaign complete should be
-- automatic, not a manual tap. When every quest in a campaign is
-- Done, the campaign marks itself complete.
--
-- How it works:
--   A trigger on quests fires when a quest is inserted or its
--   status changes. Only a quest BECOMING Done can complete a
--   campaign: a new quest that is not Done, a status change that
--   is not to Done, or a status set to the same value all return
--   early without touching the campaign. If the campaign has at
--   least one quest, every quest is Done, and the campaign is not
--   already complete, it sets completed_at = now().
--   A campaign with no quests never auto-completes (the exists
--   check), so a fresh empty campaign stays open.
--
-- The campaigns guard trigger (block_direct_campaign_state_change)
-- blocks direct completed_at writes from a signed-in user, so this
-- function sets the app.campaign_state_change flag first, the same
-- way set_campaign_complete does. It saves the caller's flag value
-- and restores it afterwards. That is defensive now: the trigger
-- does not fire on delete, so a cascade (leave_campaign deleting
-- a campaign) never reaches it, but the restore still protects any
-- future caller that sets the flag around quest updates.
--
-- Race: the campaign row is locked (FOR UPDATE) before the check,
-- so two quests marked Done in separate transactions cannot both
-- see the other as not yet Done and neither complete the campaign.
-- The second transaction waits, then sees the committed data.
--
-- Who can trigger it: only the DM can mark quests Done. The quests
-- INSERT and UPDATE policies are both DM-only (is_campaign_dm or
-- admin), so a player cannot complete a campaign by marking quests
-- Done or by inserting a Done quest. Completion stays DM-only,
-- same as the manual button. The app only ever writes the statuses
-- "Active" and "Done", and the check constraint below locks that
-- in, so the trigger's exact 'Done' comparison cannot be tripped
-- by a differently cased value.
--
-- Notes:
--   * Deleting a quest never completes a campaign. Editing a
--     quest's text (or any non-status field) never completes or
--     re-completes it, so reopening a campaign and then editing a
--     Done quest does not undo the reopen.
--   * Once a campaign auto-completes it stays complete, even if a
--     quest is later reopened or a new quest is added. The DM can
--     reopen it with "Reopen campaign" in Campaign settings.
--   * A one-quest campaign completes the moment that one quest is
--     marked Done. That is the rule as asked (the last quest done
--     completes it); the DM can reopen it if they planned to add
--     more. The "Mark campaign complete" button still exists for
--     campaigns whose quests do not cover the ending.
--   * This does not change who counts as the DM. The data cannot
--     tell who actually ran a campaign (AI vs human), so the
--     campaign_dm achievement still uses owner-or-party-DM as a
--     proxy. The hosting achievement is the one that captures the
--     host's role. set_campaign_complete does nothing extra (it
--     only sets completed_at), so the auto path skips nothing, and
--     it cannot be called from here anyway because it requires the
--     caller to own the campaign.
--   * The backfill at the bottom marks campaigns that already have
--     every quest Done complete now. Verified 2026-12-04: only the
--     couples campaign (Frozen Sick, 5 quests all Done) matches;
--     "new test" and "The Toll at Hollow Creek" have no quests, so
--     they are untouched. completed_at is set to now() because
--     quests has no updated_at column to date it from.

create or replace function public.maybe_auto_complete_campaign()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_campaign uuid;
  v_prev text;
begin
  -- Only a quest becoming Done can complete a campaign.
  if tg_op = 'INSERT' then
    if new.status is distinct from 'Done' then
      return new;
    end if;
    v_campaign := new.campaign_id;
  elsif tg_op = 'UPDATE' then
    if new.status is not distinct from old.status then
      return new;
    end if;
    if new.status is distinct from 'Done' then
      return new;
    end if;
    v_campaign := new.campaign_id;
  else
    return coalesce(new, old);
  end if;
  if v_campaign is null then
    return coalesce(new, old);
  end if;
  -- Lock the campaign row first so two quests marked Done in
  -- separate transactions cannot both miss the completion.
  perform 1 from public.campaigns where id = v_campaign for update;
  -- Save the caller's flag and restore it, so a surrounding
  -- function (leave_campaign deleting a campaign, which cascades
  -- to quests) is not broken by this trigger clearing the flag.
  v_prev := current_setting('app.campaign_state_change', true);
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns c
  set completed_at = now()
  where c.id = v_campaign
    and c.completed_at is null
    and exists (select 1 from public.quests q where q.campaign_id = c.id)
    and not exists (select 1 from public.quests q where q.campaign_id = c.id and q.status is distinct from 'Done');
  perform set_config('app.campaign_state_change', coalesce(v_prev, ''), true);
  return coalesce(new, old);
end;
$$;

revoke execute on function public.maybe_auto_complete_campaign() from public, anon;

-- Lock the quest status values the app writes, so the trigger's
-- exact 'Done' comparison cannot be tripped by a differently cased
-- value. The app only writes "Active" and "Done".
alter table public.quests
  add constraint quests_status_values check (status in ('Active', 'Done'));

drop trigger if exists quests_auto_complete_campaign on public.quests;
create trigger quests_auto_complete_campaign
after insert or update of status on public.quests
for each row execute function public.maybe_auto_complete_campaign();

-- Backfill: campaigns that already have every quest Done get marked
-- complete now. Verified 2026-12-04: only the couples campaign
-- (Frozen Sick) matches. Runs as the SQL editor (auth.uid() is
-- null), so the guard allows it; the flag is set anyway for
-- consistency. quests has no updated_at column, so completed_at is
-- set to now().
select set_config('app.campaign_state_change', '1', true);
update public.campaigns c
set completed_at = now()
where c.completed_at is null
  and exists (select 1 from public.quests q where q.campaign_id = c.id)
  and not exists (select 1 from public.quests q where q.campaign_id = c.id and q.status is distinct from 'Done');
select set_config('app.campaign_state_change', '', true);
