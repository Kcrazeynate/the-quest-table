select conname, pg_get_constraintdef(oid) as def from pg_constraint where conrelid='public.campaign_invites'::regclass and conname='campaign_invites_membership_created_state';
