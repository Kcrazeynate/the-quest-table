#!/usr/bin/env python3
"""Run a read-only SQL query against the Supabase project via the
Management API database query endpoint.

Usage: mgmt_query.py "<sql>"
  POSTs {"query": "<sql>"} to /v1/projects/{ref}/database/query.
  Uses the custom.supabase-cli token via dynamic_credential_entry and
  curl (urllib drops connections through the sandbox proxy).
  Prints the response body to stdout. Exits 0 on HTTP 200, 1 otherwise.
"""
import json
import subprocess
import sys
import tempfile

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import dynamic_credential_entry

HOST = "https://api.supabase.com"
REF = "lstaouwvgalwceswnwvi"


def main(argv):
    if len(argv) < 2:
        print('usage: mgmt_query.py "<sql>"', file=sys.stderr)
        return 2
    sql = argv[1]

    entry = dynamic_credential_entry("custom.supabase-cli", "access_token")
    surrogate = str(entry["surrogate"]).strip()
    if not surrogate.startswith("hsurr:"):
        print("authd returned a non-surrogate value", file=sys.stderr)
        return 1

    with tempfile.NamedTemporaryFile(
        mode="w", prefix="supabase-q-", suffix=".json", delete=False
    ) as qf:
        qf.write(json.dumps({"query": sql}))
        query_path = qf.name

    with tempfile.NamedTemporaryFile(
        mode="w", prefix="supabase-curl-", suffix=".txt", delete=False
    ) as cf:
        cf.write(f'url = "{HOST}/v1/projects/{REF}/database/query"\n')
        cf.write('request = "POST"\n')
        cf.write(f'header = "Authorization: Bearer {surrogate}"\n')
        cf.write('header = "Content-Type: application/json"\n')
        cf.write(f'data = "@{query_path}"\n')
        cf.write("silent = true\n")
        cf.write("show-error = true\n")
        cf.write('write-out = "\\n%{http_code}"\n')
        config_path = cf.name

    result = subprocess.run(
        ["curl", "-K", config_path], capture_output=True, text=True
    )
    out = result.stdout.strip()
    if not out:
        print(result.stderr, file=sys.stderr)
        return 1
    *body_lines, code = out.rsplit("\n", 1)
    body = "\n".join(body_lines)
    print(body)
    return 0 if code.strip() == "200" else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
