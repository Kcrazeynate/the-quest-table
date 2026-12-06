-- DRAFT for Nathan review, do not run unapproved.
-- Scorecard: friends/table-mates see characters + highest level
-- even when current story is private. Check friendships column
-- names against live schema before running.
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
  v_can_see boolean;
begin
  if auth.uid() is null then
    raise exception 'get_profile_scorecard requires a signed-in user.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_user_id) then
    raise exception 'Profile not found.';
  end if;
  v_is_owner := (p_user_id = auth.uid());
  -- Friends and table-mates see seated characters/highest level
  -- even when the current story is private (2026-12-05).
  v_can_see := v_is_owner
    or exists (select 1 from public.friendships f where (f.user_id = auth.uid() and f.friend_id = p_user_id) or (f.friend_id = auth.uid() and f.user_id = p_user_id))
    or exists (select 1 from public.party_members a join public.party_members b on b.party_id = a.party_id where a.user_id = auth.uid() and b.user_id = p_user_id);
  select jsonb_build_object(
    'user_id', p.user_id,
    'display_name', p.display_name,
    'bio', p.bio,
    'looking_for', p.looking_for,
    'completed_campaigns', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'completed_at', c.completed_at) order by c.completed_at desc)
      from public.campaigns c
      where c.completed_at is not null
        and (v_is_owner or c.is_public is true)
        and (exists (select 1 from public.campaign_members cm where cm.campaign_id = c.id and cm.user_id = p_user_id)
          or exists (select 1 from public.campaign_players cp where cp.campaign_id = c.id and cp.user_id = p_user_id))
    ), '[]'::jsonb),
    'characters', coalesce((
      select jsonb_agg(jsonb_build_object('id', ch.id, 'name', ch.name, 'race', ch.race, 'class', ch.class, 'level', ch.level, 'party_id', ch.party_id, 'campaign_id', p.active_campaign_id, 'campaign_name', c.name) order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.parties p on p.id = ch.party_id
      left join public.campaigns c on c.id = p.active_campaign_id
      where ch.user_id = p_user_id
        and (v_can_see or ch.status = 'approved')
        and (v_can_see or (c.id is not null and c.is_public is true
             and (select count(*) from public.party_members pm where pm.party_id = p.id) >= 2))
    ), '[]'::jsonb),
    'highest_level', case when v_can_see then
      (select max(level) from public.characters where user_id = p_user_id and status = 'approved' and (party_id is not null or coalesce(xp, 0) > 0))
    else
      (select max(ch.level) from public.characters ch
         join public.parties p on p.id = ch.party_id
         join public.campaigns c on c.id = p.active_campaign_id
        where ch.user_id = p_user_id and c.is_public is true and ch.status = 'approved'
          and coalesce(ch.xp, 0) > 0
          and (select count(*) from public.party_members pm where pm.party_id = p.id) >= 2)
    end,
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb)
  ) into v_out
  from public.profiles p where p.user_id = p_user_id;
  return v_out;
end;
$function$;
commit;
