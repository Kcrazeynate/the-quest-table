-- AI usage cap and image permission, per owner (fix-batch item 28,
-- step 7 part 2)
--
-- The host DM who connects an AI key controls how much of it gets
-- used. These are columns on ai_connections, one per key owner, so
-- each DM sets their own cap and image permission on their own
-- key. (An earlier draft put them in site_settings, site-wide and
-- admin-only; that was wrong for a site with more than one host,
-- because a paying host DM who is not an admin could not change
-- their own cap, and one cap would apply to every host's key.)
--
--   daily_cap    how many AI calls this key may serve in a rolling
--                24 hours, e.g. 300. Default 500. The DM can lower
--                it below their key's allotment so players cannot
--                burn through the whole day's allowance, or raise
--                it as high as their AI subscription allows; there
--                is no ceiling in the Edge Function code. The
--                1-999999 range is an overflow guard only, not a
--                usage ceiling.
--   allow_images whether this key may be used for image generation.
--                The AI is chat only by default: players cannot use
--                the key to generate pictures unless the DM allows
--                it. Default false. (No image action exists in the
--                Edge Function yet; the flag gates one when it is
--                added.)
--
-- The Edge Function reads both from the caller's ai_connections
-- row, which it already loads for the key, so no extra query is
-- needed. The app reads and writes them from Settings (story
-- group, "AI usage" card). The owner-only RLS on ai_connections
-- already lets each owner change their own row.
--
-- Also adds ai_usage_today(), a SECURITY DEFINER function the app
-- calls to show "X of Y used in the last 24 hours". It counts the
-- caller's own ai_usage_log rows in the rolling 24-hour window
-- the Edge Function enforces, so the number matches the cap.
-- ai_usage_log is unreadable to authenticated users, so the
-- function reads it with the definer's rights and only ever
-- returns the caller's own count. It sets search_path to '' (the
-- same hardening every other definer function in this project
-- uses) so it cannot be hijacked through the caller's search
-- path.
--
-- Run: paste this whole file into the Supabase SQL editor and run
-- it as one chunk. Expect "Success. No rows returned".

-- The daily cap, per key owner. Existing rows get 500 (the old
-- Edge Function hardcoded limit). The range is an overflow guard.
alter table public.ai_connections
  add column if not exists daily_cap integer not null default 500
  check (daily_cap between 1 and 999999);

-- Whether this key may be used for image generation. Default off.
alter table public.ai_connections
  add column if not exists allow_images boolean not null default false;

-- How many AI calls the caller has used in the last 24 hours.
-- SECURITY DEFINER so it can read ai_usage_log (revoked for
-- authenticated); it only counts the caller's own rows.
-- search_path is '' so the function cannot be hijacked through
-- the caller's search path.
create or replace function public.ai_usage_today()
returns integer
language sql
security definer
stable
set search_path = ''
as $$
  select count(*)::integer
  from public.ai_usage_log
  where owner_id = auth.uid()
    and created_at >= now() - interval '24 hours';
$$;

revoke all on function public.ai_usage_today() from public, anon;
grant execute on function public.ai_usage_today() to authenticated;
