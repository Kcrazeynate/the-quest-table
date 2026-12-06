-- ============================================================================
-- Achievement Tracker — Wave 1 backfill (run AFTER chunk 1, clone first)
-- ============================================================================
-- Status: DRAFT for Nathan + reviewer review. DO NOT RUN ON PRODUCTION.
-- Run chunk 1 first (it creates record_achievement_event, which this
-- file calls). This file is intentionally separate from the migration:
-- it is run once, by hand, after the dry-run counts below are reviewed.
--
-- How to use
--   1. Run PART 0 (dry-run counts) and read the numbers. Nothing is
--      written by Part 0. It reports eligible candidates AND skips
--      by reason for each section, so a surprising zero is visible
--      before anything is written.
--   2. If the counts look right, run PART 1. It inserts events with
--      created_at = the original row's time (character_created uses
--      updated_at — characters has no created_at), EXCEPT gold and
--      level, which are snapshots taken at backfill run time
--      (created_at = now(), payload snapshot:true). earned_at on
--      user_achievements is the award time (when the tracker learned
--      of it), NOT the historical event time — never read it as
--      history. Each block reports inserted vs skipped (already
--      recorded); re-running Part 1 must report 0 inserted everywhere.
--   3. Run PART 2 (report) and compare against Part 0.
--
-- Safety
--   * Every event uses the SAME canonical idempotency key the live
--     triggers use (no legacy prefix — a live event and a backfill
--     event for the same real occurrence share one key, so neither
--     can double-award). Every call passes origin 'backfill'.
--     Re-running Part 1 inserts nothing new (ON CONFLICT DO NOTHING)
--     and awards nothing twice (user_achievements PK).
--   * Backfill rule from the design: never award on a guess. A section
--     below lists exactly what is NOT backfilled and why.
--   * Order matters: character events come first so first_character /
--     class counts exist before anything else reads them.
--     campaign_completed events are inserted BEFORE story copy events.
--   * characters has NO created_at column — only updated_at. Character
--     backfill events use updated_at as created_at. That is approximate
--     (an edit moves updated_at), and it only affects ordering, never
--     whether the badge is earned.
--   * quest_done / campaign_completed backfill awards CURRENT campaign
--     members. A member who left before the backfill is not credited.
--     Live triggers fire at the real moment, so live awards are exact;
--     only history is approximate. (Design assumptions A3/A4.)
--   * Gold and level are SNAPSHOTS, not historical gains: a gold
--     snapshot is emitted only when the character currently holds
--     500+ GP, a level snapshot only when the character is currently
--     level 5+, both with created_at = now() (backfill run time) and
--     payload snapshot:true, gold_from / level_from null. They say
--     "this is true now", not "this happened then".
--
-- NOT backfilled (no trustworthy history — earns from launch day)
--   * lifesaver, back_from_the_brink, boss_slayer, flawless_victory,
--     last_one_standing, natural_20, natural_1 — wave 2 anyway.
--   * the_story_continues — surviving data cannot prove start
--     sequence / roster: it needs the predecessor campaign, the
--     roster at the old completion, and the roster at the new start,
--     and none of that is recoverable after the fact. Earns from
--     launch day, when the live trigger snapshots it.
--   * first_spell is PARTIAL: only casts that went through the RPCs and
--     were logged in character_changes (kinds slot / cantrip / ritual).
--     Every logged cast counts, even one later undone (the cast
--     happened; undo restores the slot mechanically).
--   * a_story_worth_playing is PARTIAL: only stories whose copy rows
--     still exist (stories.source_story_id is not null).
--   * welcoming_table is PARTIAL: only invites that went through
--     campaign_invites with status 'accepted'. Join-code joins have no
--     inviter and cannot be recovered.
-- ============================================================================

-- ============================================================================
-- PART 0 — DRY RUN COUNTS (read-only; run this first)
-- ============================================================================

-- Characters that will emit character_created (owner, not companion,
-- not dismissed). Also the source for seasoned_adventurer (level>=5),
-- treasure_hunter (gold>=500), character_for_every_occasion (classes).
select 'character_created' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false;

select 'level_5_plus' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(level, 1) >= 5;

select 'gold_500_plus' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(gold, 0) >= 500;

select 'distinct_classes' as source,
       count(distinct class) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and nullif(class, '') is not null;

-- Logged spell casts (character_changes kinds slot / cantrip / ritual).
select 'spell_casts_logged' as source, count(*) as rows
  from public.character_changes
 where kind in ('slot', 'cantrip', 'ritual');

-- Done quests, and the member-rows they will award (current members).
select 'quests_done' as source, count(*) as rows
  from public.quests where status = 'Done';

select 'quest_done_member_awards' as source, count(*) as rows
  from public.quests q
  join public.campaign_members cm on cm.campaign_id = q.campaign_id
 where q.status = 'Done';

-- Completed campaigns and their member-rows.
select 'campaigns_completed' as source, count(*) as rows
  from public.campaigns where completed_at is not null;

select 'campaign_completed_member_awards' as source, count(*) as rows
  from public.campaigns c
  join public.campaign_members cm on cm.campaign_id = c.id
 where c.completed_at is not null;

-- Published stories.
select 'stories_shared' as source, count(*) as rows
  from public.stories where shared is true;

-- Story copies still present (a_story_worth_playing, partial).
select 'story_copies' as source, count(*) as rows
  from public.stories where source_story_id is not null;

-- Table memberships (new_tables_new_friends: distinct parties per user).
select 'party_memberships' as source, count(*) as rows
  from public.party_members;

-- Accepted invites (welcoming_table, partial).
select 'invites_accepted' as source, count(*) as rows
  from public.campaign_invites where status = 'accepted';

-- Ratings (first_review: either table counts; five_star: story 5s).
select 'campaign_ratings' as source, count(*) as rows
  from public.campaign_ratings;

select 'story_ratings' as source, count(*) as rows
  from public.story_ratings;

select 'story_ratings_5_star' as source, count(*) as rows
  from public.story_ratings where rating = 5;

-- Skips by reason (what Part 1 will NOT emit, and why). Read these
-- alongside the eligible counts above: a surprising zero in Part 1
-- should be explainable from a number here.
select 'skip_dismissed_characters' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and coalesce(dismissed, false) = true;

select 'skip_companion_characters' as source, count(*) as rows
  from public.characters
 where user_id is null
    or left(coalesce(player, ''), 4) = 'npc_';

select 'skip_self_invites' as source, count(*) as rows
  from public.campaign_invites
 where status = 'accepted'
   and from_user_id = to_user_id;

select 'skip_self_starts' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.owner_id = (select owner_id from public.stories
                      where id = s.source_story_id);

select 'skip_quests_no_current_members' as source, count(*) as rows
  from public.quests q
 where q.status = 'Done'
   and not exists (
     select 1 from public.campaign_members cm
      where cm.campaign_id = q.campaign_id);

select 'skip_campaigns_under_2_members' as source, count(*) as rows
  from public.campaigns c
 where c.completed_at is not null
   and (select count(*) from public.campaign_members cm
         where cm.campaign_id = c.id) < 2;

select 'gold_below_500_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(gold, 0) < 500;

select 'level_below_5_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(level, 1) < 5;

-- ============================================================================
-- PART 1 — THE RUN (writes events + awards; re-runnable, idempotent)
-- ============================================================================
-- Run the DO blocks in order. Each block raises a NOTICE with how many
-- events it recorded. If any block fails, fix it and re-run: finished
-- blocks insert nothing the second time.

-- 1. character_created (+ level / gold SNAPSHOT events for the same rows)
--    character_created uses updated_at as created_at (characters has no
--    created_at; ordering-only approximation, never affects whether the
--    badge is earned). Gold / level are snapshots at backfill run time
--    (created_at = now(), payload snapshot:true, from-value null):
--    they say "this is true now", not "this happened then".
do $do$
declare
  v_ch record;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_ch in
    select * from public.characters
     where user_id is not null
       and left(coalesce(player, ''), 4) <> 'npc_'
       and coalesce(dismissed, false) = false
     order by updated_at
  loop
    if exists (select 1 from public.achievement_events
                where idempotency_key = 'character:' || v_ch.id::text) then
      v_skipped := v_skipped + 1;
    else
      perform public.record_achievement_event(
        v_ch.user_id, 'character_created',
        v_ch.campaign_id, v_ch.party_id, v_ch.id,
        jsonb_build_object(
          'class', v_ch.class, 'gold', coalesce(v_ch.gold, 0),
          'level', coalesce(v_ch.level, 1)),
        'character:' || v_ch.id::text,
        v_ch.updated_at,
        'backfill');
      v_inserted := v_inserted + 1;
    end if;
    if coalesce(v_ch.level, 1) >= 5 then
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'level-snapshot:' || v_ch.id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_ch.user_id, 'level_changed',
          v_ch.campaign_id, v_ch.party_id, v_ch.id,
          jsonb_build_object(
            'snapshot', true, 'level_from', null, 'level_to', v_ch.level),
          'level-snapshot:' || v_ch.id::text,
          now(),
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end if;
    if coalesce(v_ch.gold, 0) >= 500 then
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'gold-snapshot:' || v_ch.id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_ch.user_id, 'gold_gained',
          v_ch.campaign_id, v_ch.party_id, v_ch.id,
          jsonb_build_object(
            'snapshot', true, 'gold_from', null, 'gold_to', v_ch.gold),
          'gold-snapshot:' || v_ch.id::text,
          now(),
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end if;
  end loop;
  raise notice 'backfill character_created: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 2. spell_cast from the change log (partial history — see header).
--    ALL logged casts count (slot / cantrip / ritual), regardless of
--    any later undone flag: a logged spell cast counts even if later
--    undone (the cast happened; undo restores the slot mechanically).
--    Companions are skipped.
do $do$
declare
  v_cc record;
  v_user uuid;
  v_player text;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_cc in
    select * from public.character_changes
     where kind in ('slot', 'cantrip', 'ritual')
     order by created_at
  loop
    select user_id, player into v_user, v_player
      from public.characters where id = v_cc.character_id;
    if v_user is not null
       and left(coalesce(v_player, ''), 4) <> 'npc_' then
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'change:' || v_cc.id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_user, 'spell_cast',
          v_cc.campaign_id, null, v_cc.character_id,
          jsonb_build_object(
            'spell', v_cc.meta ->> 'spell',
            'kind', case v_cc.kind when 'slot' then 'slot'
                     when 'cantrip' then 'cantrip' else 'ritual' end,
            'level', v_cc.amount),
          'change:' || v_cc.id::text,
          v_cc.created_at,
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end if;
  end loop;
  raise notice 'backfill spell_cast: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 3. quest_done per current campaign member (approximate — see A4).
do $do$
declare
  v_q record;
  v_m record;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_q in
    select * from public.quests where status = 'Done' order by created_at
  loop
    for v_m in
      select user_id from public.campaign_members
       where campaign_id = v_q.campaign_id
    loop
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'quest-done:' || v_q.id::text || ':' || v_m.user_id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_m.user_id, 'quest_done',
          v_q.campaign_id, null, null,
          jsonb_build_object('quest_id', v_q.id, 'title', v_q.title),
          'quest-done:' || v_q.id::text || ':' || v_m.user_id::text,
          v_q.created_at,
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end loop;
  end loop;
  raise notice 'backfill quest_done: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 4. campaign_completed per current member — BEFORE story copy events.
--    Role comes from that member's campaign_members.role at backfill
--    time ('owner'/'dm' -> 'dm', 'player' -> 'player'), matching the
--    live trigger; member_count is the current member count.
do $do$
declare
  v_c record;
  v_m record;
  v_role text;
  v_member_count integer;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_c in
    select * from public.campaigns
     where completed_at is not null order by completed_at
  loop
    select count(*)::integer into v_member_count
      from public.campaign_members where campaign_id = v_c.id;
    for v_m in
      select user_id, role from public.campaign_members
       where campaign_id = v_c.id
    loop
      if v_m.role in ('owner', 'dm') then
        v_role := 'dm';
      else
        v_role := 'player';
      end if;
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'campaign-completed:' || v_c.id::text || ':' || v_m.user_id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_m.user_id, 'campaign_completed',
          v_c.id, v_c.party_id, null,
          jsonb_build_object(
            'campaign_id', v_c.id, 'party_id', v_c.party_id, 'role', v_role,
            'member_count', v_member_count),
          'campaign-completed:' || v_c.id::text || ':' || v_m.user_id::text,
          v_c.completed_at,
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end loop;
  end loop;
  raise notice 'backfill campaign_completed: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 5. story_published.
do $do$
declare
  v_s record;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_s in
    select * from public.stories where shared is true order by shared_at
  loop
    if exists (select 1 from public.achievement_events
                where idempotency_key = 'story-published:' || v_s.id::text) then
      v_skipped := v_skipped + 1;
    else
      perform public.record_achievement_event(
        v_s.owner_id, 'story_published',
        v_s.campaign_id, null, null,
        jsonb_build_object('story_id', v_s.id),
        'story-published:' || v_s.id::text,
        coalesce(v_s.shared_at, v_s.updated_at),
        'backfill');
      v_inserted := v_inserted + 1;
    end if;
  end loop;
  raise notice 'backfill story_published: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 6. table_joined from party memberships.
do $do$
declare
  v_pm record;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_pm in
    select * from public.party_members order by joined_at
  loop
    if exists (select 1 from public.achievement_events
                where idempotency_key = 'table-joined:' || v_pm.party_id::text || ':' || v_pm.user_id::text) then
      v_skipped := v_skipped + 1;
    else
      perform public.record_achievement_event(
        v_pm.user_id, 'table_joined',
        null, v_pm.party_id, null,
        jsonb_build_object('party_id', v_pm.party_id),
        'table-joined:' || v_pm.party_id::text || ':' || v_pm.user_id::text,
        v_pm.joined_at,
        'backfill');
      v_inserted := v_inserted + 1;
    end if;
  end loop;
  raise notice 'backfill table_joined: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 7. invite_accepted (partial — invite-table accepts only).
do $do$
declare
  v_i record;
  v_party uuid;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_i in
    select * from public.campaign_invites
     where status = 'accepted' order by responded_at
  loop
    if v_i.from_user_id <> v_i.to_user_id then
      select party_id into v_party
        from public.campaigns where id = v_i.campaign_id;
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'invite-accepted:' || v_i.id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_i.from_user_id, 'invite_accepted',
          v_i.campaign_id, v_party, null,
          jsonb_build_object(
            'joiner_id', v_i.to_user_id::text,
            'campaign_id', v_i.campaign_id,
            'party_id', v_party),
          'invite-accepted:' || v_i.id::text,
          coalesce(v_i.responded_at, v_i.created_at),
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end if;
  end loop;
  raise notice 'backfill invite_accepted: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 8. Reviews (both tables) + 5-star rating_received for story authors.
--    rating_received is emitted ONLY for a five-star rating, with the
--    canonical live key 'rating-story-5:<story>:<rater>'.
do $do$
declare
  v_r record;
  v_author uuid;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_r in
    select user_id, campaign_id, rating, created_at
      from public.campaign_ratings order by created_at
  loop
    if exists (select 1 from public.achievement_events
                where idempotency_key = 'review-campaign:' || v_r.campaign_id::text || ':' || v_r.user_id::text) then
      v_skipped := v_skipped + 1;
    else
      perform public.record_achievement_event(
        v_r.user_id, 'review_submitted',
        v_r.campaign_id, null, null,
        jsonb_build_object('campaign_id', v_r.campaign_id, 'rating', v_r.rating),
        'review-campaign:' || v_r.campaign_id::text || ':' || v_r.user_id::text,
        v_r.created_at,
        'backfill');
      v_inserted := v_inserted + 1;
    end if;
  end loop;
  for v_r in
    select user_id, story_id, rating, created_at
      from public.story_ratings order by created_at
  loop
    if exists (select 1 from public.achievement_events
                where idempotency_key = 'review-story:' || v_r.story_id::text || ':' || v_r.user_id::text) then
      v_skipped := v_skipped + 1;
    else
      perform public.record_achievement_event(
        v_r.user_id, 'review_submitted',
        null, null, null,
        jsonb_build_object('story_id', v_r.story_id, 'rating', v_r.rating),
        'review-story:' || v_r.story_id::text || ':' || v_r.user_id::text,
        v_r.created_at,
        'backfill');
      v_inserted := v_inserted + 1;
    end if;
    if v_r.rating = 5 then
      select owner_id into v_author
        from public.stories where id = v_r.story_id;
      if v_author is not null and v_author <> v_r.user_id then
        if exists (select 1 from public.achievement_events
                    where idempotency_key = 'rating-story-5:' || v_r.story_id::text || ':' || v_r.user_id::text) then
          v_skipped := v_skipped + 1;
        else
          perform public.record_achievement_event(
            v_author, 'rating_received',
            null, null, null,
            jsonb_build_object('story_id', v_r.story_id, 'rating', v_r.rating,
                               'rater_id', v_r.user_id::text),
            'rating-story-5:' || v_r.story_id::text || ':' || v_r.user_id::text,
            v_r.created_at,
            'backfill');
          v_inserted := v_inserted + 1;
        end if;
      end if;
    end if;
  end loop;
  raise notice 'backfill reviews: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- 9. story_started — board copies ONLY (author-side events, for
--    a_story_worth_playing). The generic per-campaign loop is DELETED:
--    the_story_continues is NOT backfilled. Surviving data cannot
--    prove start sequence / roster (which campaign completed when,
--    who was at the table at the old completion, who was there at
--    the new start), so no story-start events are invented for past
--    campaigns. It earns from launch day, when the live trigger
--    snapshots the predecessor / new rosters.
do $do$
declare
  v_s record;
  v_author uuid;
  v_inserted integer := 0;
  v_skipped integer := 0;
begin
  for v_s in
    select * from public.stories
     where source_story_id is not null order by created_at
  loop
    select owner_id into v_author
      from public.stories where id = v_s.source_story_id;
    if v_author is not null and v_author <> v_s.owner_id then
      if exists (select 1 from public.achievement_events
                  where idempotency_key = 'story-copy:' || v_s.source_story_id::text || ':' || v_s.campaign_id::text) then
        v_skipped := v_skipped + 1;
      else
        perform public.record_achievement_event(
          v_author, 'story_started',
          v_s.campaign_id, null, null,
          jsonb_build_object(
            'author_id', v_author::text,
            'starter_id', v_s.owner_id::text,
            'source_story_id', v_s.source_story_id,
            'campaign_id', v_s.campaign_id),
          'story-copy:' || v_s.source_story_id::text
            || ':' || v_s.campaign_id::text,
          v_s.created_at,
          'backfill');
        v_inserted := v_inserted + 1;
      end if;
    end if;
  end loop;
  raise notice 'backfill story_started: % inserted, % skipped (already recorded)', v_inserted, v_skipped;
end
$do$;

-- ============================================================================
-- PART 2 — REPORT (read-only; compare against Part 0)
-- ============================================================================
-- Only backfill-origin events are reported here: live events recorded
-- after launch must not be mistaken for backfilled history. Note that
-- earned_at on user_achievements is the AWARD time (when the tracker
-- learned of it), not the historical event time — never read it as
-- history.

select event_type, count(*) as events, count(distinct user_id) as users
  from public.achievement_events
 where origin = 'backfill'
 group by event_type order by event_type;

select key, tier, count(*) as players
  from public.user_achievements
 where key in (
   'first_character', 'seasoned_adventurer', 'published_storyteller',
   'both_sides_of_the_screen', 'the_story_continues', 'welcoming_table',
   'first_spell', 'questing', 'treasure_hunter', 'first_review',
   'five_star_story', 'a_story_worth_playing', 'new_tables_new_friends',
   'table_regular', 'character_for_every_occasion')
 group by key, tier order by key, tier;

-- Expected on the Dec 5 prod snapshot (verify, do not assume):
--   Nathan gets first_character, questing 1,
--   character_for_every_occasion (4 classes), first_spell if a cast
--   was logged; NO treasure_hunter (max gold 414 — nobody reaches
--   500: Nathan 414, Angela 19, Rick 15).
--   Angela gets first_character, questing 1.
--   NOBODY gets both_sides_of_the_screen, the_story_continues, or
--   table_regular from backfill (story_continues is not backfilled;
--   the couples table has one completed story).
--   If the report shows anything else, stop and read the events before
--   telling Nathan the backfill is done.
