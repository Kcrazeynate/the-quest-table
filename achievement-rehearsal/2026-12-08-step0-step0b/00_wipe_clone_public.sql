-- Step 0 wipe (clone ONLY, ref yenjnwgshqattyxbsnra).
-- clone-copy.sql uses plain CREATE TABLE (no IF NOT EXISTS), so the
-- pre-Phase-B / Phase-B clone schema must be dropped first.
-- auth schema (fake users) and extensions are untouched; the
-- authenticator pgrst.db_pre_request hook is left as-is (matches prod).
drop schema public cascade;
create schema public;
