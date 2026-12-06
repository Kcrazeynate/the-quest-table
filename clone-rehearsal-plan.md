# Clone rehearsal plan (Phase B)

Clone: quest-table-clone, ref `yenjnwgshqattyxbsnra`.
Production: ref `lstaouwvgalwceswnwvi`, read-only throughout.
Status 2026-12-05: blocked on clone credential. The harmless
functions-list read returned `JWT could not be decoded`, so the
stored `custom.supabase-clone` credential is not a Management API
personal access token, or the surrogate was not swapped. Reconnect
with a PAT (`sbp_...`) scoped to the clone project, then rerun
`python3 ~/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py functions`.
Expect HTTP 200 and `[]`.

## Production inventory (read-only, 2026-12-05)

- Postgres 17.12. Public schema: 39 tables, 317 columns, 113
  policies, 72 functions, 32 triggers, RLS on all 39 tables.
- No views, materialized views, enums, or sequences.
- Extensions: pg_stat_statements, pgcrypto, plpgsql,
  supabase_vault, uuid-ossp.
- Data is small: largest tables rolls 426, messages 132,
  character_changes 80, map_cells 63. Total well under a few
  thousand rows, so a catalog-generated copy is practical.
- auth.users has 3 rows. Storage has 2 buckets and 4 objects.

## Copy steps (after credential fix, each step approved)

1. Extract production DDL read-only through the Management API
   database query endpoint (`~/workspace/dnd-hub/mgmt_query.py`),
   generating SQL from the catalogs: extensions, tables with
   column types/defaults/identity, primary keys, uniques, checks,
   foreign keys, indexes, `pg_get_functiondef` for all 72
   functions, `pg_get_triggerdef`, RLS enable/force flags,
   `pg_policies` recreated verbatim, and table/column/function
   grants from ACLs including PUBLIC and default privileges.
   Save the generated file under `~/workspace/dnd-hub/clone/`
   and review it before running anything on the clone.
2. Create fake auth users on the clone first, reusing the three
   production user UUIDs so every foreign key and membership row
   copies unchanged, with fake emails and known test passwords
   set through the clone Auth Admin API or direct `auth.users`
   inserts in the rehearsal SQL. No production passwords or
   emails move. This needs the clone service_role key registered
   as its own connector, or SQL inserts via the Management API.
3. Copy data table by table in foreign-key order as generated
   INSERT statements from read-only production SELECTs, or one
   JSON payload per table unpacked with `jsonb_populate_recordset`.
   Verify row counts per table against production.
4. Skip storage objects unless a rehearsal step needs them.
   Recreate the 2 buckets empty if image paths are exercised.
5. Confirm the clone matches production shape: table, policy,
   function, trigger, and grant counts equal, Phase A
   `characters.party_id` present with the same backfill, Bram
   still pending with `join_mode` null.

## Rehearsal steps

1. Build the Phase B app variant with the contract header
   `x-quest-client-contract: table-model-1`, pointed at the clone
   URL and clone publishable key by config override. Never deploy
   this variant to the live site.
2. Run the review-note cutover sequence on the clone exactly as
   written: pause grants, drain check, snapshot, Phase B SQL
   (`migrations/table-model-phase-b.sql`, 149,607 bytes), hook
   config `alter role authenticator set pgrst.db_pre_request =
   'public.check_client_version'` plus reload notify, grant
   restoration under gate `smoke`, smoke allowlist with the fake
   Nathan/Angela UUIDs, then explicit `open`.
3. Prove through clone PostgREST with real fake-user JWTs:
   paused protected roster/history GETs work, ordinary
   correct-header writes denied in `closed` and empty-allowlist
   `smoke` with grants present, allowlisted write succeeds,
   only `open` admits ordinary writes, denied writes leave data
   unchanged, old client without header rejected 42501.
4. Run the go/no-go list from the review note: exact policy
   deparse on clone Postgres, role negative tests, six seated
   RPCs with owner lacking roster row, races including combat
   40P01 whole-operation retry, stale `end`, membership repair,
   scorecard rule, rerun rejection.
5. Rehearse both rollbacks: pre-open snapshot restore and
   post-open reverse migration built from the legacy dump in
   step 1 of the copy. Record `first_opened_at` behavior.
6. Only then schedule production, with Nathan's explicit
   go-ahead. Production SQL still runs by Nathan in the editor.

## Blockers

- Clone credential must be reconnected as a clone-scoped PAT.
- Clone service_role/publishable keys are not registered yet.
  Publishable key is needed for the app variant and PostgREST
  probes. Service key only if Auth Admin user creation is used.
- Phase B app variant does not exist yet.
- ACL manifests and reverse migration are runbook outlines, not
  executable artifacts, until generated from the clone copy.
