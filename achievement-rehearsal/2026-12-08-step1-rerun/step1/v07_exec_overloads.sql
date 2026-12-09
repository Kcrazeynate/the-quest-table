select p.oid::regprocedure as fn, has_function_privilege('authenticated', p.oid, 'execute') as auth_can_exec, has_function_privilege('anon', p.oid, 'execute') as anon_can_exec
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('record_achievement_event','evaluate_achievements','achievement_acquire_emitter_lock','achievement_lock_recipients','recheck_achievements')
order by p.proname, p.oid::regprocedure::text;
