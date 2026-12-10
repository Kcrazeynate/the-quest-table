-- Story NPC backfill fix (2026-12-09, Nathan's failed phone check ~20:00 PT).
--
-- Problem: ensureStoryNpcs() backfills a campaign's NPC list from the
-- story snapshot (stories.fields.npcs) the first time someone who can
-- write NPCs opens the list. The npcs write policy allows the campaign
-- DM or the site admin (is_admin()), but the stories table had exactly
-- one policy — "owner all" (auth.uid() = owner_id) — so anyone who is
-- not the story's owner reads ZERO story rows, silently (RLS filters,
-- no error). At The Toll at Hollow Creek the story is owned by Rick;
-- Nathan (site admin, player at that table) opened the NPCs tab and
-- the backfill read nothing and seeded nothing, leaving the list
-- empty even though his npcs writes would have been allowed.
--
-- Fix: a story attached to a campaign (campaign_id set) is readable by
-- that campaign's DM or by the site admin — the same pair the npcs
-- policies already trust. SELECT only; unattached library stories keep
-- owner-only visibility, and players gain nothing.
--
-- Run on production 2026-12-09 via the Management API.

create policy "Campaign DM and admin read attached story"
  on public.stories
  for select
  to authenticated
  using (
    campaign_id is not null
    and (public.is_campaign_dm(campaign_id) or public.is_admin())
  );
