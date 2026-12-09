select tgname, tgenabled, pg_get_triggerdef(oid) as def from pg_trigger where tgrelid='public.characters'::regclass and not tgisinternal;
