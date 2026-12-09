# Achievement Wave 1 clone rehearsal — Step 1 + Step 1b

Date: 2026-12-08. Clone: quest-table-clone, ref `yenjnwgshqattyxbsnra`.
Production: untouched throughout. Backfill NOT run. App NOT deployed.
Step 0 + Step 0b already PASSED on this refreshed clone
(`~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-step0-step0b/REPORT.md`).

## Verdict: HOLD — Step 1 apply FAILED, stopped before any verification or Step 1b

Chunk 1 (`migrations/achievement-tracker-wave1-chunk1.sql`) does **not** apply
as written on this clone. The failure is in the migration file's own §6
post-check DO block, not in the clone data or the Step 0b gate. Per the
task instructions ("if any Step 1 verification or Step 1b gate fails, STOP
and report it plainly"), no Step 1 verification ran, no Step 1b gate ran,
no probes ran, and the migration file was NOT edited to work around it.

The clone is unchanged and still in its Step-0b-passed state, ready for a
corrected chunk 1 to be applied.

## Step 1 — Apply chunk 1: FAILED

Command (clone mgmt helper only, never production):

```text
python3 ~/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py query \
  ~/workspace/dnd-hub/migrations/achievement-tracker-wave1-chunk1.sql
```

Full response saved as `chunk1-apply-output.json` in this directory:

```json
{"message":"Failed to run sql query: ERROR:  42809: \"array_agg\" is an aggregate function\nCONTEXT:  SQL expression \"exists (\n    select 1 from pg_proc p\n    join pg_namespace n on n.oid = p.pronamespace\n    where n.nspname = 'public'\n      and pg_get_functiondef(p.oid) like '%membership_created%'\n      and p.proname not in ('respond_campaign_invite',\n                            'trg_achievement_invite_accepted'))\"\nPL/pgSQL function inline_code_block line 386 at IF\n"}
```

### Root cause (diagnosed, not guessed)

- The failing statement is the §6 "exactly TWO functions may mention
  `membership_created`" assert in chunk 1, file line 4418
  (inside the §6 DO block that starts at line 4029; `inline_code_block
  line 386` lands on this `IF EXISTS`).
- `pg_get_functiondef()` raises error 42809 when called on an aggregate
  function. The query calls `pg_get_functiondef(p.oid)` over `pg_proc`
  with only a `n.nspname = 'public'` filter — Postgres does not guarantee
  the namespace filter is applied before the function call is evaluated,
  so the call is evaluated on `pg_catalog` aggregate rows (first hit:
  `array_agg`) and raises before the filter can exclude them.
- It is the ONLY unguarded `pg_get_functiondef(p.oid)` scan in chunk 1
  (`grep -c` = 1, line 4418). Every other `pg_get_functiondef` call in
  the file uses an explicit `'public.xxx'::regprocedure` (safe) or a
  `v_fn.oid` from a `proname IN (...)` loop over named public functions
  (safe). So this is a single-point defect, not a pattern.

### Reproduction (standalone, on the clone)

All three repro SQL files are saved in this directory; results are the
returned response bodies (note: `mgmt.py` exits 1 even on successful
reads — judged by bodies, not exit code):

1. `step1_repro.sql` — the exact §6 subquery, standalone:
   `select exists (select 1 from pg_proc p join pg_namespace n ... where
   n.nspname = 'public' and pg_get_functiondef(p.oid) like
   '%membership_created%' ...)` → **same 42809 error** (`"array_agg" is
   an aggregate function`). Reproduces the migration failure exactly.
2. `step1_repro2.sql` — same subquery with the namespace filter moved
   into a filter-first derived table → **same 42809 error**. Restructuring
   the filter does not help; the planner still evaluates
   `pg_get_functiondef` on aggregate rows.
3. `step1_repro3.sql` — same subquery with `and p.prokind in ('f', 'p')`
   added → **succeeds, returns `[{"flag_widened":false}]`**. The check's
   underlying assertion is TRUE (no third function mentions the flag);
   only the query form is defective. Excluding aggregates/procedures
   from the scan (or equivalently `p.prokind <> 'a'`) fixes it.

### Minimal fix proposed (NOT applied — needs Nathan/reviewer approval)

In `migrations/achievement-tracker-wave1-chunk1.sql`, line ~4418, add a
kind guard to the §6 `membership_created` widening check:

```sql
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind in ('f', 'p')   -- <-- added: pg_get_functiondef raises 42809 on aggregates
      and pg_get_functiondef(p.oid) like '%membership_created%'
      and p.proname not in ('respond_campaign_invite',
                            'trg_achievement_invite_accepted')
```

No other line in chunk 1 needs the same guard (verified by grep above).
Whether the same latent pattern exists in the backfill file was NOT
checked — out of scope for Step 1; check it before Step 3.

### Rollback / clone state after the failed apply

The failed run rolled back entirely (single transaction through the
Management API query endpoint). Verified by direct reads on the clone
after the failure (files `step1_state2.sql`, `step1_state3.sql`,
`step1_state4.sql`):

- `achievement_definitions` table: **0** (does not exist)
- `achievement_tracker_launch` table: **0** (does not exist)
- `campaigns.first_started_at` column: **0** (does not exist)

Pre-apply state was also confirmed clean before running chunk 1:
`step1_precheck.sql` showed `first_started_at` does not exist yet
(42703 on the combined query — expected, column is added by chunk 1);
`step1_precheck2.sql` showed 4 campaigns, 0 achievement tables. The
clone matches its Step 0 state exactly; nothing was partially applied.

## Step 1 verifications: NOT RUN

None of the §3 Step 1 checks ran, because chunk 1 did not apply:
definitions 22/14, active keys list, RLS, event/snapshot counts,
`first_started_at` marks, validator trigger, anon 42501, per-overload
EXECUTE loop, `recheck_achievements(integer)`, `reconcile_achievements`
absence, validator scratch-transaction rejects, launch row, no
`max_gold_on_hand`, `membership_created` column, `achievement_story_activations`,
emitter-lock revokes, §6 assert (f) installed-body mirror check, and the
evaluator award-accounting code review. All are pending a corrected
chunk 1 that applies cleanly.

## Step 1b — Invite flag gate: NOT RUN

Not run — it requires chunk 1 applied (column, CHECK constraint, and
`invite_accepted` event do not exist yet). No flag write probes were
attempted.

## What needs to happen next

1. Nathan/reviewer approves the one-line `prokind` fix above (or an
   equivalent) in `migrations/achievement-tracker-wave1-chunk1.sql`.
2. Re-run Step 1 from the top on this same refreshed clone (Step 0b
   gate still stands — no clone state changed, no re-refresh needed).
3. If the apply then succeeds, run the full Step 1 verification list
   and Step 1b gate as originally tasked.

## Files

- Report dir: `~/workspace/dnd-hub/achievement-rehearsal/2026-12-08-step1-step1b/`
- `REPORT.md` (this file)
- `chunk1-apply-output.json` — verbatim Management API error body from the failed chunk-1 run
- `step1_precheck.sql`, `step1_precheck2.sql` — pre-apply state checks
- `step1_repro.sql`, `step1_repro2.sql`, `step1_repro3.sql` — root-cause reproduction (fail / fail / pass-with-false)
- `step1_state1.sql` — public-schema aggregates = 0 (rules out a public aggregate as the trigger)
- `step1_state2.sql`, `step1_state3.sql`, `step1_state4.sql` — post-failure rollback verification (all 0)
- `captures/`, `diffs/` — empty; nothing was captured in this step (no Step 1 verification output exists to save)

## Stopped here per instructions

Chunk 1 NOT applied, backfill NOT run, app NOT deployed. Step 1 proceeds
only after the migration defect is fixed and approved.
