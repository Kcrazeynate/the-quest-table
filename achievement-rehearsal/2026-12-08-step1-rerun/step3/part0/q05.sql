select 'skip_companion_characters' as source, count(*) as rows
  from public.characters
 where user_id is null
    or left(coalesce(player, ''), 4) = 'npc_';
