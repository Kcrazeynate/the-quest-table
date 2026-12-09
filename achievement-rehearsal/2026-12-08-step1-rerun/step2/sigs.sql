select p.proname, pg_get_function_identity_arguments(p.oid) as args
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('create_party','create_party_campaign','set_party_active_campaign','create_quest','create_character_at_table','bring_vault_character','set_quest_status','log_cantrip_cast','spend_spell_slot','log_ritual_cast','send_campaign_invite','respond_campaign_invite','rate_story','rate_campaign','set_campaign_complete','join_party','join_campaign','join_party_by_code','respond_party_invite','create_character','check_achievements','recheck_achievements','get_profile_scorecard','copy_shared_story','share_story','can_rate_story','is_party_dm')
order by p.proname;
