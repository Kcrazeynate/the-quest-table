select conname, pg_get_constraintdef(oid) as def from pg_constraint where conrelid='public.achievement_definitions'::regclass and contype='c';
