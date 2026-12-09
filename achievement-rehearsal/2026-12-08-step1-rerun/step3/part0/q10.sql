select 'skip_copies_never_started' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.first_started_at is null;
