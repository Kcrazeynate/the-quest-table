#!/usr/bin/env python3
"""Build the test-rig site: the current workspace site tree (live code)
with a clone-only config.js. Backend: CLONE only (yenjnwgshqattyxbsnra).
The workspace tree itself is never modified; the copy lands in
test-rig/site/."""
import json, os, shutil, subprocess, sys, tempfile
sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import dynamic_credential_entry
HERE = os.path.dirname(os.path.abspath(__file__))
WS = os.path.expanduser("~/workspace/dnd-hub")
SITE = os.path.join(HERE, "site")
REF = "yenjnwgshqattyxbsnra"
entry = dynamic_credential_entry("custom.supabase-clone", "access_token")
sur = str(entry["surrogate"]).strip()
fd, cfg = tempfile.mkstemp(suffix=".cfg")
try:
    with os.fdopen(fd, "w") as fh:
        fh.write(f'url = "https://api.supabase.com/v1/projects/{REF}/api-keys"\nrequest = "GET"\n')
        fh.write(f'header = "Authorization: Bearer {sur}"\nsilent = true\nshow-error = true\n')
    os.chmod(cfg, 0o600)
    proc = subprocess.run(["curl", "-K", cfg, "-w", "\n%{http_code}"], capture_output=True, text=True, timeout=120)
finally:
    os.unlink(cfg)
body, _, code = proc.stdout.rpartition("\n")
assert code.strip() == "200", (code, body[:200])
keys = json.loads(body)
publishable = next(k["api_key"] for k in keys if k.get("type") == "publishable")
if os.path.exists(SITE):
    shutil.rmtree(SITE)
shutil.copytree(WS, SITE, ignore=shutil.ignore_patterns(
    "fix-rehearsal", ".git", "node_modules", "clone", "achievement-rehearsal",
    "achievement-review-chunks", "cloudflare-rehearsal", "copy-audit-2026-12-14",
    "perf-audit-2026-12-14", "bg-updates", "autoplace", "logo-source",
    "test-rig", "sweep-2026-12-17", "map-review-2026-12-16", "music-move-clone"))
with open(os.path.join(SITE, "config.js"), "w") as fh:
    fh.write("// TEST RIG config - CLONE project only. Never deploy this tree.\n")
    fh.write("const CONFIG = {\n")
    fh.write(f'  SUPABASE_URL: "https://{REF}.supabase.co",\n')
    fh.write(f'  SUPABASE_ANON_KEY: "{publishable}",\n')
    fh.write('  VAPID_PUBLIC_KEY: "BAUJmYc1huDDgmMbPL8WUiEkHBbwGtkdqn-bmFKyeZKBiSEsTR79L3ynx9dIoZAXzaFN7l8anz8TDV1WyuRMOXI"\n')
    fh.write("};\n")
ver = json.load(open(os.path.join(SITE, "version.json")))
print(f"rig site built from workspace tree (appVersion {ver['appVersion']}); config points at clone {REF}")
