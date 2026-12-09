#!/usr/bin/env python3
"""Supabase Management API helper for the quest-table-clone project only.

Usage:
  mgmt.py functions          GET  /v1/projects/{clone-ref}/functions
  mgmt.py query <sql-file>   POST /v1/projects/{clone-ref}/database/query

The project ref is hard-coded to the clone so this helper cannot touch
production. The token lives in the registered connection
custom.supabase-cli and is never in this file. A surrogate is passed
to curl through a temporary config file in the Authorization header
only. Curl is used because urllib drops connections to Supabase
through the sandbox proxy. Prints the response body. Exits 0 on
HTTP 200, 1 otherwise.
"""
import json
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import dynamic_credential_entry

HOST = "https://api.supabase.com"
REF = "lstaouwvgalwceswnwvi"


def call(method, path, payload=None):
    entry = dynamic_credential_entry("custom.supabase-cli", "access_token")
    surrogate = str(entry["surrogate"]).strip()
    if not surrogate.startswith("hsurr:"):
        print("authd returned a non-surrogate value", file=sys.stderr)
        return 1
    tmp_paths = []
    try:
        lines = [
            f'url = "{HOST}{path}"',
            f'request = "{method}"',
            f'header = "Authorization: Bearer {surrogate}"',
            "silent = true",
            "show-error = true",
        ]
        if payload is not None:
            fd, payload_path = tempfile.mkstemp(prefix="supabase-prod-q-", suffix=".json")
            tmp_paths.append(payload_path)
            with os.fdopen(fd, "w") as fh:
                fh.write(json.dumps(payload))
            lines.append('header = "Content-Type: application/json"')
            lines.append(f'data = "@{payload_path}"')
        fd, config_path = tempfile.mkstemp(prefix="supabase-prod-", suffix=".cfg")
        tmp_paths.append(config_path)
        with os.fdopen(fd, "w") as fh:
            fh.write("\n".join(lines) + "\n")
        os.chmod(config_path, 0o600)
        proc = subprocess.run(
            ["curl", "-K", config_path, "-w", "\n%{http_code}"],
            capture_output=True, text=True, timeout=300,
        )
    finally:
        for p in tmp_paths:
            try:
                os.unlink(p)
            except OSError:
                pass
    if proc.returncode != 0:
        print(f"curl failed: {proc.stderr.strip()}", file=sys.stderr)
        return 1
    body, _, code = proc.stdout.rpartition("\n")
    print(body)
    return 0 if code.strip() == "200" else 1


def main(argv):
    if len(argv) >= 2 and argv[1] == "functions":
        return call("GET", f"/v1/projects/{REF}/functions")
    if len(argv) >= 3 and argv[1] == "query":
        with open(argv[2], encoding="utf-8") as fh:
            sql = fh.read()
        return call("POST", f"/v1/projects/{REF}/database/query", {"query": sql})
    print("usage: mgmt.py functions | mgmt.py query <sql-file>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
