-- Game record Stats tab (Nathan approved 2026-12-11): extend
-- get_profile_scorecard with a 'stats' object of lifetime numbers
-- for the profile being viewed. Base function is the live
-- scorecard-public-characters version verbatim; the ONLY change is
-- the added 'stats' key. Stats definitions:
-- * Character pool (characters_created / highest_level /
--   highest_character_name): the player's own character rows,
--   dismissed excluded, npc_ companions excluded. Pending seat
--   requests count: the character exists and is theirs.
-- * classes_played: distinct BASE classes across character_created
--   achievement events, subclass suffix stripped with the exact
--   expression the 2026-12-11 occasion fix uses, so the number
--   matches the Character for Every Occasion counting.
-- * stories_completed / stories_dm / stories_hosted / friends:
--   the same live-table formulas check_achievements() awards the
--   matching badges from (completed = distinct completed campaigns
--   with >= 2 members where the player is a member; dm = those
--   where the player owns the campaign or is the table's DM, with
--   the >= 2 member gate; hosted = same without the member gate;
--   friends = friendships rows for the player).
-- * stories_published: stories rows the player owns with
--   shared = true, the exact Mission Board listing rule
--   (list_shared_stories).
-- * quests_completed: count of quest_done achievement events
--   (the Questing badge's count).
-- * gold_earned: sum of gold_gained event amounts (the deltas the
--   Treasure Hunter tracking records).
-- * hp_healed: sum of hp_healed over heal events with
--   attributed + healed_other, the Healing Hands aggregate
--   verbatim (effective HP, others only).
-- Event-based numbers count what the achievement system has
-- tracked since it went live, exactly like the badges.
-- The stats are the same for every viewer: bare counts, in the
-- same spirit as the achievements and highest level the scorecard
-- already shows publicly. No names or table details beyond the
-- single top character's name (already public via the roster).

begin;

CREATE OR REPLACE FUNCTION public.get_profile_scorecard(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_out jsonb;
  v_is_owner boolean;
begin
  if auth.uid() is null then
    raise exception 'get_profile_scorecard requires a signed-in user.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_user_id) then
    raise exception 'Profile not found.';
  end if;
  v_is_owner := (p_user_id = auth.uid());
  select jsonb_build_object(
    'user_id', pr.user_id,
    'display_name', pr.display_name,
    'bio', pr.bio,
    'looking_for', pr.looking_for,
    'completed_campaigns', coalesce((
      select jsonb_agg(jsonb_build_object('id', ca.id, 'name', ca.name, 'completed_at', ca.completed_at) order by ca.completed_at desc)
      from public.campaigns ca
      where ca.completed_at is not null
        and (v_is_owner or ca.is_public is true)
        and (exists (select 1 from public.campaign_members cm where cm.campaign_id = ca.id and cm.user_id = p_user_id)
          or exists (select 1 from public.campaign_players cp where cp.campaign_id = ca.id and cp.user_id = p_user_id))
    ), '[]'::jsonb),
    'characters', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', ch.id, 'name', ch.name, 'race', ch.race,
               'class', ch.class, 'level', ch.level,
               'image_url', ch.image_url,
               'seated', ch.party_id is not null,
               'party_id', case when v_is_owner or ca.is_public is true
                    or exists (select 1 from public.party_members pm
                               where pm.party_id = ch.party_id
                                 and pm.user_id = auth.uid())
                  then ch.party_id end,
               'campaign_id', case when v_is_owner or ca.is_public is true then ca.id end,
               'campaign_name', case when v_is_owner or ca.is_public is true then ca.name end)
             order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.campaigns ca on ca.id = ch.campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or (
              ch.status = 'approved'
              and coalesce(ch.dismissed, false) = false
              and left(ch.player, 4) is distinct from 'npc_'))
    ), '[]'::jsonb),
    'highest_level', (
      select max(ch.level)
      from public.characters ch
      where ch.user_id = p_user_id
        and ch.status = 'approved'
        and coalesce(ch.dismissed, false) = false
        and left(ch.player, 4) is distinct from 'npc_'
    ),
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb),
    'stats', jsonb_build_object(
      'highest_level', (
        select max(ch.level)
        from public.characters ch
        where ch.user_id = p_user_id
          and coalesce(ch.dismissed, false) = false
          and left(ch.player, 4) is distinct from 'npc_'
      ),
      'highest_character_name', (
        select ch.name
        from public.characters ch
        where ch.user_id = p_user_id
          and coalesce(ch.dismissed, false) = false
          and left(ch.player, 4) is distinct from 'npc_'
        order by ch.level desc nulls last, ch.name asc
        limit 1
      ),
      'characters_created', (
        select count(*)
        from public.characters ch
        where ch.user_id = p_user_id
          and coalesce(ch.dismissed, false) = false
          and left(ch.player, 4) is distinct from 'npc_'
      ),
      'classes_played', (
        select count(distinct nullif(btrim(regexp_replace(
          e.payload ->> 'class', '\s*\([^()]*\)\s*$', '')), ''))
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'character_created'
          and e.payload ->> 'class' is not null
      ),
      'stories_completed', (
        select count(distinct ca.id)
        from public.campaigns ca
        where ca.completed_at is not null
          and (select count(*) from public.campaign_members cm2
               where cm2.campaign_id = ca.id) >= 2
          and (exists (select 1 from public.campaign_members cm
                       where cm.campaign_id = ca.id and cm.user_id = p_user_id)
            or exists (select 1 from public.campaign_players cp
                       where cp.campaign_id = ca.id and cp.user_id = p_user_id))
      ),
      'stories_published', (
        select count(*)
        from public.stories st
        where st.owner_id = p_user_id
          and st.shared is true
      ),
      'stories_dm', (
        select count(distinct ca.id)
        from public.campaigns ca
        where ca.completed_at is not null
          and (ca.owner_id = p_user_id
            or exists (select 1 from public.party_members pm
                       where pm.party_id = ca.party_id
                         and pm.user_id = p_user_id and pm.role = 'dm'))
          and (select count(*) from public.campaign_members cm
               where cm.campaign_id = ca.id) >= 2
      ),
      'stories_hosted', (
        select count(distinct ca.id)
        from public.campaigns ca
        where ca.completed_at is not null
          and (ca.owner_id = p_user_id
            or exists (select 1 from public.party_members pm
                       where pm.party_id = ca.party_id
                         and pm.user_id = p_user_id and pm.role = 'dm'))
      ),
      'quests_completed', (
        select count(*)
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'quest_done'
      ),
      'friends', (
        select count(*)
        from public.friendships f
        where f.user_id = p_user_id
      ),
      'gold_earned', (
        select coalesce(sum(public.achievement_safe_int(e.payload, 'amount')), 0)
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'gold_gained'
      ),
      'hp_healed', (
        select coalesce(sum(public.achievement_safe_int(e.payload, 'hp_healed')), 0)
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'heal'
          and e.payload @> '{"attributed": true, "healed_other": true}'::jsonb
      )
    )
  ) into v_out
  from public.profiles pr where pr.user_id = p_user_id;
  return v_out;
end;
$function$;

revoke all on function public.get_profile_scorecard(uuid) from public;
revoke all on function public.get_profile_scorecard(uuid) from anon;
grant execute on function public.get_profile_scorecard(uuid) to authenticated;

do $$
begin
  if has_function_privilege('anon',
       'public.get_profile_scorecard(uuid)', 'EXECUTE')
     or has_function_privilege('public',
       'public.get_profile_scorecard(uuid)', 'EXECUTE') then
    raise exception 'get_profile_scorecard(uuid) must not be executable by anon/PUBLIC';
  end if;
  if not has_function_privilege('authenticated',
       'public.get_profile_scorecard(uuid)', 'EXECUTE') then
    raise exception 'get_profile_scorecard(uuid) must be executable by authenticated';
  end if;
end $$;
commit;
