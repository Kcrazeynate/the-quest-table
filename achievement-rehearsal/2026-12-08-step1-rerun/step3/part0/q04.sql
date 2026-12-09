select 'skip_dismissed_characters' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and coalesce(dismissed, false) = true;
