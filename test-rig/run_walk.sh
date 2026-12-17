#!/usr/bin/env bash
# THE QUEST TABLE — TEST RIG full run (CLONE ONLY).
#   1. build the rig site from the current workspace tree (clone config)
#   2. seed/reset the rig fixture on the clone
#   3. run the browser walk (per-feature PASS/FAIL, timed)
#   4. run the post-walk database assertions
#   5. reseed, leaving the rig in its known state
# Usage: bash run_walk.sh [--keep]   (--keep skips the final reseed,
# leaving the post-walk state in place for debugging)
set -u
cd "$(dirname "$0")"
MGMT="python3 $HOME/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py"
KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1
echo "== build rig site =="
python3 build_site.py || exit 1
echo "== seed rig =="
$MGMT query seed/seed.sql > logs/seed-out.json 2>&1
grep -q "rig seeded" logs/seed-out.json || { echo "SEED FAILED"; tail -c 500 logs/seed-out.json; exit 1; }
echo "seeded"
echo "== walk =="
cd walk
QT_SITE="$HOME/workspace/dnd-hub/test-rig/site" node run.js 2>&1 | tee ../logs/walk-out.txt
WALK_EXIT=${PIPESTATUS[0]}
cd ..
echo "== db verify =="
$MGMT query seed/verify.sql > logs/verify-out.json 2>&1
python3 - <<'PYEOF'
import json
try:
    rows = json.load(open("logs/verify-out.json"))
    if isinstance(rows, dict):
        print("FAIL db: verify query errored:", rows.get("message", rows))
        rows = []
    for r in rows:
        name, val, exp = r["check_name"], str(r["value"]), r["expect"]
        if exp.startswith(">="):
            ok = int(val) >= int(exp[2:])
        elif exp == "not pending":
            ok = val != "pending"
        else:
            ok = val == exp
        print(("PASS " if ok else "FAIL ") + "db: " + name + " (value=" + val + ", expect " + exp + ")")
except Exception as e:
    print("verify output unparsable:", e)
PYEOF
if [ "$KEEP" = "0" ]; then
  echo "== reseed (leave rig in known state) =="
  $MGMT query seed/seed.sql > logs/reseed-out.json 2>&1
  grep -q "rig seeded" logs/reseed-out.json && echo "reseeded" || echo "RESEED FAILED — see logs/reseed-out.json"
fi
echo "== walk exit code: $WALK_EXIT (0 = all pass, 2 = failures present) =="
exit $WALK_EXIT
