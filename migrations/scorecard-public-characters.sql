-- Nathan direction 2026-12-05: profile characters are public for
-- looking-for-group. Approved, non-dismissed, non-npc_ characters,
-- including vault characters, show on the profile with race/class/
-- level so hosts can invite a player whose character fills a party
-- hole. Private campaign/table identity stays hidden: party_id,
-- campaign_id and campaign_name are null unless owner, public
-- story, or viewer is a member of that exact table.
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
    ), '[]'::jsonb)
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
