select policyname, cmd, permissive, roles, qual, with_check from pg_policies where tablename='campaign_invites' order by cmd, policyname;
