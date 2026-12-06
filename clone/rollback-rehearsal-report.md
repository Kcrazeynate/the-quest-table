# Phase B rollback rehearsal (clone only)

Clone: `yenjnwgshqattyxbsnra`. Production untouched (read-only at most).
Starting state verified: gate `open`, `first_opened_at` stamped
2026-12-06T02:39:06Z, Milo/Sylvara mirror = Dragon of Icespire Peak.

## Synthetic post-open writes seeded before rollback
No between-story seats/logs existed, so probes were seeded on the clone:
- Borg Wolfmaw seated at Rick's Table, `campaign_id` null, pending/bring.
- Between-story `character_changes` row for Borg (party-attributed).
- Story-linked `character_changes` row for Milo (Dragon).
- Milo gold 414 -> 415 (representable post-open write).

## Artifact
`reverse-migration.sql` (293,933 bytes, sha256
466de66a56a6cc90875cadf08920ab41d59d0cbfe6920e60c74a17b49c3609fc),
built from legacy `02_functions.sql`, `07_triggers_rls.sql`,
`08_policies.sql`, and the legacy ACL manifest. It refuses to run when
`first_opened_at` is null/missing, archives between-story logs, vaults
between-story seats, restores legacy functions/triggers/policies,
drops Phase B artifacts, disables the PostgREST gate hook, then
applies the legacy ACL manifest.

Two defects found and fixed during rehearsal, both now in the file:
1. Phase B renamed function parameters, so `CREATE OR REPLACE` failed
   (transaction rolled back cleanly). Reverse now drops remaining
   public functions before restoring legacy bodies.
2. Recreated functions carry default PUBLIC execute, and the legacy
   manifest's combined column grants (`grant SELECT,UPDATE (enabled)`)
   grant table-level SELECT in Postgres. Reverse now revokes all
   browser privileges again after legacy restore, and combined column
   grants in both the manifest and reverse were split per privilege.
   The split initially produced 1,198 double-paren/missing-semicolon
   column-grant lines in both this file and
   `legacy-rollback-manifest.sql`; both were fixed
   (`grant PRIV (("col")) ... to role` -> `grant PRIV ("col") ... to
   role;`). No manifest generator exists in the repo (ad-hoc
   generation); `generate_copy.py` already emits single-paren
   semicolon-terminated grants. The fixed reverse file was then
   re-run alone, unedited, on the clone from a rebuilt post-open
   Phase B state (gate open, first_opened_at
   2026-12-06T02:42:29Z) and succeeded in one run.

## Verified after rollback
- Milo + Sylvara in Dragon campaign `be05183e`, party snapshot restored.
- Bram pending, `join_mode` null, in new test campaign.
- Borg vaulted: campaign/party null, status approved, join_mode null.
- Milo gold 415 preserved; story-linked probe preserved
  (`character_changes` 81 rows, campaign_id NOT NULL, no party_id column).
- Between-story probe archived in `character_changes_archive_phase_b`
  (1 row, party_id retained, RLS on, no browser/service grants).
- Cutover tables gone; Phase B indexes/RPCs/guards gone.
- Functions 72, policies 113, triggers 32: exact legacy sets.
- Grants exact vs `acl-snapshot.json`: tables 350/350, columns
  1459/1459, functions 69/69, zero missing, zero extra
  (public/anon/authenticated).
- `authenticator` rolconfig no longer contains `pgrst.db_pre_request`.
- Fake login clone-nathan via PostgREST reads Dragon roster
  (Milo + Sylvara); anon RPC without contract header succeeds.

## Exact losses (by design)
- Between-story seat: party seat, pending status, and join_mode are
  lost; character returns to vault approved.
- Between-story logs leave `character_changes`; preserved only in the
  operator-only archive table, not readable by the app.
- Cutover gate/smoke tables and the `first_opened_at` record are
  dropped; record it externally before running.
- Phase B-only RPCs and the client-contract gate are removed.

Verdict: PASS, including single unedited run of the fixed file
(policies 113, functions 72, triggers 32, grants exact
350/350 tables, 1459/1459 columns, 69/69 functions, roster
legacy, Milo gold preserved, hook removed).
