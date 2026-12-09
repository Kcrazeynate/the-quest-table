select schemaname, tablename, policyname, cmd from pg_policies where tablename in ('achievement_story_activations','achievement_events','achievement_definitions');
