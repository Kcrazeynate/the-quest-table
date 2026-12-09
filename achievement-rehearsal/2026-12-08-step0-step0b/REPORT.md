# Achievement Wave 1 clone rehearsal — Step 0 + Step 0b

Date: 2026-12-08. Clone: quest-table-clone, ref `yenjnwgshqattyxbsnra`.
Production: read-only throughout (via `~/workspace/dnd-hub/mgmt_query.py`).
Chunk 1 NOT applied. Backfill NOT run. App NOT deployed.

## Verdict: PASS — Step 0 complete, Step 0b gate PASSES

Step 1 may proceed on this refreshed clone when Nathan approves it.
Nothing in this report touches production data.

## Step 0 — Clone refresh from production: DONE

- Regenerated the copy from live production with
  `~/workspace/dnd-hub/clone/generate_copy.py` (prod read-only).
  New `clone-copy.sql` (948,382 bytes, 1,142 rows) supersedes the
  2026-12-05 copy; the old file + old counts are backed up in this
  directory (`clone-copy-2026-12-05.sql`, `prod_counts-2026-12-05.json`).
- Reviewed the regenerated SQL before running: only additions vs
  2026-12-05 — 3 new tables (`cutover_gate_state`,
  `cutover_smoke_identities`, `table_saved_maps`), 12 new Phase B
  functions, no removals. Secrets redacted: `ai_connections.api_key`
  and `vault_secret_id` null, `push_subscriptions` endpoints redacted.
- Wipe + apply on the clone only (`00_wipe_clone_public.sql`:
  `drop schema public cascade; create schema public;` — auth schema,
  extensions, and the authenticator `pgrst.db_pre_request` hook left
  as-is; the hook matches prod). Applied sections 01–09 one at a
  time via the clone mgmt helper, then `09b_grant_fix.sql`, then
  `09c_grant_fix_2026-12-08.sql` (new: `grant execute on function
  public.auto_log_campaign_message() to public` — the ONE prod
  function with a null ACL, added by Phase B and not covered by the
  2026-12-05 09b file; verified live on prod).
- Two deviations from a single-file run, both handled:
  - The full `clone-copy.sql` in one call failed with
    `42501: permission denied to change default privileges`
    (section 10, `for role supabase_admin` — the Management API
    query user is `postgres`, not a member of `supabase_admin`).
    The failed call rolled back entirely (clone stayed 0/0/0/0),
    so sections 01–09 were applied individually instead.
  - Section 10's `for role postgres in schema public` subset
    (32 rows, saved as `10b_default_privileges_postgres_public.sql`)
    applied cleanly. The 48 `for role supabase_admin` default-
    privilege rows cannot be restored via this endpoint
    (`SET ROLE supabase_admin` → 42501). Bounded gap: they govern
    only future objects created BY `supabase_admin`; no rehearsal
    step creates objects as that role (chunk 1 runs as `postgres`
    via this endpoint; the app creates no tables). Explicit ACLs on
    all existing objects match prod (below).
- Verification (live prod counts re-checked, not the stale file):
  - Shape: clone 42 tables / 84 functions / 115 policies /
    38 triggers = prod 42 / 84 / 115 / 38, exact.
  - Row counts: 42/42 tables, 1,142/1,142 rows, ZERO mismatches
    (`clone_counts.json` vs regenerated `prod_counts.json`).
  - ACLs: all 647 prod ACL rows present on clone with identical
    privileges; the only 2 extra clone rows are the explicit-ACL
    representation of `auto_log_campaign_message()`'s default
    PUBLIC execute (effective privilege identical to prod's null ACL).
  - RLS on all 42 tables; gate `open`, `first_opened_at`
    2026-12-06 03:28:38Z; 3 fake auth users.
- Note: `mgmt.py` exits 1 on successful reads (its HTTP-code parse),
  but prints the real response body; results above are from the
  returned bodies, not the exit code.

## Step 0b — Capture-and-diff gate: PASS (all 4 checklist items)

Report dir: `~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-step0-step0b/`

### (1) All nine capture files saved — `captures/`
`deployed-respond_campaign_invite.sql`,
`deployed-create_party_campaign.sql`,
`deployed-set_party_active_campaign.sql`,
`deployed-set_campaign_complete.sql`, `deployed-spend_spell_slot.sql`,
`deployed-log_cantrip_cast.sql`, `deployed-log_ritual_cast.sql`,
`deployed-set_quest_status.sql`,
`deployed-maybe_auto_complete_campaign.sql` — all captured from the
REFRESHED clone via `pg_get_functiondef`.

### (2) All seven unified diffs saved — `diffs/diff-*.txt`
Body-only diffs (deployed → chunk-1 replacement, `$$`/`$function$`
delimiter ignored). Every hunk verified against the plan's EXPECTED
DIFF; nothing else appears:

- `respond_campaign_invite` (+40/−2): exactly the three CHANGE
  additions — (1) `v_party_inserted` declare + `GET DIAGNOSTICS` +
  `membership_created = (v_party_inserted > 0)` / `= false`;
  (2) emitter lock + sorted pair locks; (3) counter reset.
- `create_party_campaign` (+47/−10): (a) phase-R call (old row only)
  after party lock + DM check; (b) campaign INSERT moved above the
  `completed_at` block; (c) phase-R re-lock of the new row + phase-E
  call before the completion block; (d) mirror UPDATE moved to
  between phase-R re-lock and phase-E (plus the two-line comment
  noting the move — comment-only, part of (d)).
- `set_party_active_campaign` (+42/−18): (a) destination check
  before the row lock; (b) phase-R call; (c) destination re-check
  under the lock; (c2) mirror moved to between re-check and
  phase-E; (d) phase-E call; inline destination read/check block
  (and its `v_new_party`/`v_new_completed` declares) replaced by
  the check helper, called twice — verified the helper performs
  the same three checks with identical error strings
  ("Campaign not found." / "That campaign is not in this party." /
  "That campaign is finished.").
- `set_campaign_complete` (+30/−1): declare additions
  (`v_party`/`v_locked_party`) + party-first lock block +
  `coalesce(completed_at, now())`. The coalesce delta is EXPECTED:
  the deployed body re-stamps with plain `now()`
  (`set completed_at = case when p_complete then now() else null end`),
  so the preservation is an intentional change, not drift.
- `spend_spell_slot`, `log_cantrip_cast`, `log_ritual_cast`
  (+21/−0 each): exactly the campaign `FOR UPDATE` block guarded
  on `v_campaign is not null`, between the party lock and the
  character lock. All three deployed bodies already lock party
  before character, as the draft's premise requires.

### (3) Policy gate — PASS (`policy-gate.json`, `policy-list.json`)
`campaign_invites`: FOR ALL policies 0, INSERT/UPDATE/DELETE
policies 0, SELECT policies 1 ("Own invites read"), RLS enabled.

### (4) Character-write check — PASS both halves (`character-write-check.txt`)
- Deployed bodies: exactly ONE `update public.characters` in each
  switch body (create line 90, set line 76), zero other character
  writes (no insert/delete). Positions: deployed mirror sits AFTER
  the completion emitter in both (create: emitter 74 → mirror 90;
  set: emitter 62, parties UPDATE 66 → mirror 76) — the move to
  before Phase E is the intentional behaviour-order change.
- Proposed replacements: mirror between phase-R and phase-E in
  both — create: phase-R re-lock line 89, mirror 99, phase-E 103;
  set: phase-R 31, re-check 38, mirror 49, phase-E 60.
- Move guards hold: the mirror is wrapped in
  `set_config('app.character_move','1',true)` in both proposed
  bodies; deployed `block_campaign_move` allows a campaign_id
  change only under that flag, and `block_character_stat_change`
  allows only party_id/campaign_id/player/join_mode/status/
  updated_at/revision under it — the mirror changes only
  campaign_id/updated_at. Downstream triggers: chunk-1
  `trg_achievement_character_stats` is `AFTER UPDATE OF level,
  gold, dismissed, player`, so a campaign_id-only mirror does not
  even fire it.

### Read-only captures — probe-11 derivation holds
- `set_quest_status`: locks party → campaign → quest, DM check,
  unconditional status UPDATE — NO completion/active guard, so a
  quest can still be marked Done (and emit `quest_done`) after its
  campaign already completed.
- `maybe_auto_complete_campaign`: completes only `where
  completed_at is null` and all quests Done; nothing blocks the
  `quest_done` trigger from firing first. The draft's probe-11
  expectation needs no re-derivation.

## Files
- Report dir: `~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-step0-step0b/`
- `REPORT.md` (this file), `captures/` (9 files), `diffs/` (7 diffs
  + normalized deployed/proposed bodies), `clone_counts.json`,
  `policy-gate.json`, `policy-list.json`, `character-write-check.txt`,
  `00_wipe_clone_public.sql`, `09c_grant_fix_2026-12-08.sql`,
  `10b_default_privileges_postgres_public.sql`,
  `clone-copy-2026-12-05.sql`, `prod_counts-2026-12-05.json`
- Regenerated clone copy (live): `~/workspace/dnd-hub/clone/clone-copy.sql`
  + section files `01_tables.sql`–`10_default_privileges.sql`,
  `prod_counts.json` (2026-12-08)

## Stopped here per instructions
Chunk 1 NOT applied, backfill NOT run, app NOT deployed. Step 1
proceeds only on Nathan's go-ahead.
