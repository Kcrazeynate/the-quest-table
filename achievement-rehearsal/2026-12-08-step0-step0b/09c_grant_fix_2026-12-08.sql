-- 2026-12-08 Step 0 refresh: prod null-ACL function added by Phase B,
-- not covered by 09b_grant_fix.sql (written 2026-12-05, pre-Phase-B).
-- Verified live 2026-12-08: auto_log_campaign_message() is the ONLY
-- public function with proacl IS NULL in production.
grant execute on function public.auto_log_campaign_message() to public;
