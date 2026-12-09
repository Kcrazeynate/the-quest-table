select tgname, tgenabled from pg_trigger where tgrelid='public.quests'::regclass and not tgisinternal;
