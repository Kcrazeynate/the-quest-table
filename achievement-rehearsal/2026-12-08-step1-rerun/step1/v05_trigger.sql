select tgname, tgenabled, pg_get_triggerdef(oid) as def from pg_trigger where tgname like '%achievement_definition%' or tgname='validate_achievement_definition';
