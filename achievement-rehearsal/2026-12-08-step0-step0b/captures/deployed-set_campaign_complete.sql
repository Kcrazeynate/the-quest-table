CREATE OR REPLACE FUNCTION public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'set_campaign_complete requires a signed-in user.';
  end if;
  if not public.is_campaign_owner(p_campaign_id)
     and not public.is_admin()
     and not exists (
       select 1 from public.campaigns
       where id = p_campaign_id and owner_id = auth.uid()
     ) then
    raise exception 'Only the campaign owner can change this.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns
  set completed_at = case when p_complete then now() else null end
  where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$

