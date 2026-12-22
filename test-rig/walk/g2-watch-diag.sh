#!/usr/bin/env bash
# Wait for a healthy clone window (2 consecutive fast auth grants),
# reseed, then run the follow-up diagnostics probe. Up to ~50 min.
KEY="sb_publishable_lb5jLYch9MNN_X7CBaesxw_uJP5kL48"
URL="https://yenjnwgshqattyxbsnra.supabase.co/auth/v1/token?grant_type=password"
probe() {
  local s e code
  s=$(date +%s)
  code=$(curl -s -m 25 -o /dev/null -w "%{http_code}" -X POST "$URL" -H "apikey: $KEY" -H "Content-Type: application/json" -d '{"email":"rig-dm@test.local","password":"TestRig-2026!"}')
  e=$(( $(date +%s) - s ))
  echo "auth probe http=$code ${e}s $(date +%T)"
  [ "$code" = "200" ] && [ $e -le 12 ]
}
cd "$HOME/workspace/dnd-hub/test-rig/walk" || exit 9
export QT_SITE="$HOME/workspace/dnd-hub/test-rig/site"
OUT="$HOME/workspace/dnd-hub/fix-rehearsal/2026-12-22-small-fix-batch-2/proof/followup-diag.txt"
for cycle in $(seq 1 12); do
  if probe && sleep 5 && probe; then
    echo "=== healthy window, reseeding $(date +%T) ==="
    ( cd .. && timeout 90 python3 "$HOME/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py" query seed/seed.sql ) 2>&1 | tail -c 200; echo
    echo "=== diag probe $(date +%T) ==="
    node probe-g2-diag.js 2>&1 | tee "$OUT"
    rc=${PIPESTATUS[0]}
    echo "=== diag exit=$rc ==="
    exit $rc
  fi
  echo "window not healthy, waiting 240s"
  sleep 240
done
echo "WATCH EXHAUSTED"
exit 3
