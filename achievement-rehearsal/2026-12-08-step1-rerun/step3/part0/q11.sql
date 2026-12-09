select 'skip_copies_prelaunch_ambiguous' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.created_at < (select launched_at
                         from public.achievement_tracker_launch
                        where id = 1);
