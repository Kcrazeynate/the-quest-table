select relname, relrowsecurity as rls_enabled, relforcerowsecurity as rls_forced
from pg_class where relname in ('achievement_definitions','achievement_events','user_achievements','achievement_story_activations','campaign_invites') order by relname;
