select c.id, c.name, c.completed_at,
 (select min(ch.updated_at) from public.characters ch where ch.campaign_id=c.id) as min_char_updated,
 c.created_at, c.first_started_at,
 coalesce(c.completed_at, (select min(ch.updated_at) from public.characters ch where ch.campaign_id=c.id), c.created_at) as expected_mark
from public.campaigns c order by c.created_at;
