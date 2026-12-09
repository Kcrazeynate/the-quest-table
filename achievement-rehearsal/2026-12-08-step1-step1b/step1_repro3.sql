select exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind in ('f', 'p')
      and pg_get_functiondef(p.oid) like '%membership_created%'
      and p.proname not in ('respond_campaign_invite',
                            'trg_achievement_invite_accepted')) as flag_widened;
