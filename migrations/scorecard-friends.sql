-- DRAFT for Nathan review, do not run unapproved. Revised 2026-12-05
-- strict per Nathan: "You should only be able to see the characters
-- at your table." NOT RUN.
--
-- Live schema verified 2026-12-05:
-- * friendships(user_id, friend_id, created_at) has NO status column.
--   Pending/declined/cancelled live in friend_requests.status; a
--   friendships row only exists for an accepted pair. No block table
--   yet; when one lands, add a block check here.
-- * characters.party_id IS the current table seat (Phase B table
--   model, live). characters.campaign_id is the active-story mirror.
-- * parties.is_public exists; join_party lets anyone join a public
--   party with no code.
-- * Effective EXECUTE on get_profile_scorecard(uuid) in prod:
--   postgres + authenticated only (no anon, no PUBLIC). Asserted
--   below so the replace cannot widen it.
--
-- Strict rule:
-- * Owner sees own characters as before.
-- * Accepted friend sees profile-wide seated approved characters,
--   even when the current story is private, but party_id,
--   campaign_id and campaign_name stay null for private stories
--   unless the friend is also entitled to that table.
-- * Table-mate access is PER CHARACTER SEAT: viewer and owner must
--   both be members of that character's own private party
--   (ch.party_id). Sharing some other private table grants nothing.
-- * Stranger (not friend, not mate at that seat): NO character
--   rows/names at all, public story or not. Strangers see only
--   the highest_level number (Nathan 2026-12-05: "highest
--   character level achieved", not much more).
-- * highest_level for every non-owner = max level of approved,
--   seated, non-dismissed, non-npc_ characters. Vault characters
--   are excluded for privacy even if highest (seated only).
-- * Non-owners never see pending, dismissed, npc_ companion, or
--   vault characters, and vault characters never raise
--   highest_level for non-owners.
begin;

create index if not exists friendships_friend_id_idx
  on public.friendships (friend_id, user_id);

CREATE OR REPLACE FUNCTION public.get_profile_scorecard(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_out jsonb;
  v_is_owner boolean;
  v_is_friend boolean;
begin
  if auth.uid() is null then
    raise exception 'get_profile_scorecard requires a signed-in user.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_user_id) then
    raise exception 'Profile not found.';
  end if;
  v_is_owner := (p_user_id = auth.uid());
  -- Accepted friends only: friendships rows exist only on accept;
  -- pending requests are in friend_requests and grant nothing.
  v_is_friend := exists (select 1 from public.friendships f
               where (f.user_id = auth.uid() and f.friend_id = p_user_id)
                  or (f.friend_id = auth.uid() and f.user_id = p_user_id));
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
               -- Table identity only for owner, public story, or a
               -- viewer entitled to that exact table.
               'party_id', case when v_is_owner or ca.is_public is true
                    or exists (select 1 from public.party_members pm
                               where pm.party_id = ch.party_id
                                 and pm.user_id = auth.uid())
                  then ch.party_id end,
               -- Private story name/id never leaves to friends/mates.
               'campaign_id', case when v_is_owner or ca.is_public is true then ca.id end,
               'campaign_name', case when v_is_owner or ca.is_public is true then ca.name end)
             order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.campaigns ca on ca.id = ch.campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or (
              ch.status = 'approved'
              and coalesce(ch.dismissed, false) = false
              and left(ch.player, 4) is distinct from 'npc_'
              and ch.party_id is not null
              and (v_is_friend
                -- Mate at THIS character's own private table.
                or exists (select 1
                           from public.party_members a
                           join public.party_members b
                             on b.party_id = a.party_id
                           join public.parties pa on pa.id = a.party_id
                           where a.party_id = ch.party_id
                             and a.user_id = auth.uid()
                             and b.user_id = p_user_id
                             and pa.is_public is not true))))
    ), '[]'::jsonb),
    'highest_level', (
      select max(ch.level)
      from public.characters ch
      left join public.campaigns ca on ca.id = ch.campaign_id
      where ch.user_id = p_user_id
        and ch.status = 'approved'
        and (v_is_owner
          -- Owner: seated or played (xp > 0), as before.
          and (ch.party_id is not null or coalesce(ch.xp, 0) > 0)
          or (not v_is_owner
              -- Number only for strangers; same seated-only pool
              -- for friends/mates. Vault never counts.
              and coalesce(ch.dismissed, false) = false
              and left(ch.player, 4) is distinct from 'npc_'
              and ch.party_id is not null))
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

-- Exact-signature grants: authenticated only, never anon/PUBLIC.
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

-- Clone privacy tests (before prod):
-- 1. Pending friend request: no extra data visible.
-- 2. Friend, private story: character + level shown;
--    party_id/campaign_id/campaign_name null.
-- 3. Non-friend sharing private table A, target character at
--    private table B: not shown, not in highest_level.
-- 4. Mate at the character's own private table: shown.
-- 5. Vault character is target's highest: friend highest_level
--    ignores it.
-- 6. Dismissed / npc_ / pending: hidden from non-owners.
-- 7. Former mate after membership removal: access gone.
-- 8. Stranger: highest_level number only, characters [].
