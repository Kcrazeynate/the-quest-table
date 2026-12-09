select c.id, c.name, c.completed_at is not null as completed,
 exists (select 1 from public.characters ch where ch.campaign_id=c.id) as has_characters,
 exists (select 1 from public.parties p where p.id=c.party_id and p.active_campaign_id=c.id) as currently_active,
 c.first_started_at, c.created_at
from public.campaigns c order by c.created_at;
