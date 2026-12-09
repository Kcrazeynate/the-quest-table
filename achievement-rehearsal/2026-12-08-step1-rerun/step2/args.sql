select p.proname, pg_get_function_identity_arguments(p.oid) as args, pg_get_function_result(p.oid) as ret
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('record_achievement_event','evaluate_achievements','leave_party','join_party');
