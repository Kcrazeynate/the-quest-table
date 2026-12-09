select
  (select count(*) from information_schema.tables where table_schema='public' and table_name in ('achievement_definitions','achievement_events','achievement_story_activations','campaign_completion_snapshots','achievement_tracker_launch')) as wave1_tables_present,
  (select count(*) from public.campaigns) as campaigns,
  (select count(*) from public.user_achievements) as existing_awards,
  (select count(*) from public.campaign_invites) as campaign_invites,
  (select count(*) from public.characters) as characters;
