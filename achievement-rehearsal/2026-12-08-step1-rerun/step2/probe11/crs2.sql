select proname, pg_get_function_identity_arguments(oid) as args from pg_proc where pronamespace='public'::regnamespace and proname like '%rate%' or proname like '%can_rate%';
