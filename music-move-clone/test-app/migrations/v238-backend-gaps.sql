-- v238 backend gaps (animation length update).
-- Run in the Supabase SQL editor. One file, idempotent.
--
-- 1. can_rate_campaign: the quests check used `q.status <> 'Done'`.
--    A quest with a NULL status makes `<> 'Done'` return NULL, so it
--    is not counted as "not Done" and a campaign with an unmarked quest
--    could be rated early. can_rate_starter already uses
--    `is distinct from 'Done'`, which treats NULL as distinct from
--    'Done'. Align can_rate_campaign to the same form. Only that one
--    comparison changes; the rest of the function is unchanged.
-- 2. Kick votes: party_kick_votes granted insert to authenticated, and
--    the app only writes through the vote_to_kick RPC (security
--    definer); a direct insert bypassed the RPC's membership and
--    duplicate checks. Revoke insert so the RPC is the only write path.
--    Keep select (the app reads votes to show them) and delete (a voter
--    removing their own vote).

create or replace function public.can_rate_campaign(p_campaign_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and exists (
      select 1 from public.campaign_players p
      where p.campaign_id = p_campaign_id and p.user_id = auth.uid()
    )
    and not exists (
      select 1 from public.campaigns c
      where c.id = p_campaign_id and c.owner_id = auth.uid()
    )
    and (
      exists (
        select 1 from public.campaigns c
        where c.id = p_campaign_id and c.completed_at is not null
      )
      or exists (
        select 1 from public.campaign_players p
        where p.campaign_id = p_campaign_id
          and p.user_id = auth.uid()
          and p.left_at is not null
      )
      or (
        exists (select 1 from public.quests q where q.campaign_id = p_campaign_id)
        and not exists (
          select 1 from public.quests q
          where q.campaign_id = p_campaign_id and q.status is distinct from 'Done'
        )
      )
    );
$$;

revoke insert on public.party_kick_votes from authenticated;
