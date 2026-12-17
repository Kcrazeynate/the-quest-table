-- Campaign ratings table grants (fix-batch item 60 follow-up, v236).
-- Run in the Supabase SQL editor. One file, idempotent.
--
-- Phase 3 created public.campaign_ratings with RLS policies but never
-- granted table privileges on it. RLS policies decide which rows a user
-- may access; they do not grant table access. A live anon read returns
-- 42501 permission denied, so campaign ratings may be silently failing
-- today: the board read (app.js, campaign_ratings select) and the
-- rating upsert both go through the table as the signed-in user.
--
-- Grants mirror starter_ratings (Phase 5): select, insert, and delete
-- to authenticated, and update restricted to the rating column only, so
-- a user cannot move a rating to another campaign or alter its creation
-- timestamp. The trigger still maintains updated_at on update.
-- The policies themselves are unchanged: any signed-in user may read,
-- and only the rating owner (who passes can_rate_campaign) may write.
-- No anon grant: the read policy requires auth.uid() is not null.

grant select, insert, delete on public.campaign_ratings to authenticated;
grant update (rating) on public.campaign_ratings to authenticated;
