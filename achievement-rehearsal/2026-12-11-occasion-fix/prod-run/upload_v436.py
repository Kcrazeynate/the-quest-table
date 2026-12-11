#!/usr/bin/env python3
"""Surgical upload of the v436 files only (app.js, index.html,
version-log.md) via the same gh.py Contents-API path upload_hub.py
uses. The full-tree walk was NOT used: the parallel music-move clone
stage has scratch files in the tree (music-move-clone/) that must
not be swept into the repo."""
import base64, hashlib, json, os, subprocess, sys

GH = "/home/hatch/workspace/custom-connectors/custom.github/bin/gh.py"
REPO = "Kcrazeynate/the-quest-table"
ROOT = "/home/hatch/workspace/dnd-hub"
FILES = ["app.js", "index.html", "version-log.md"]

def gh(method, path, body=None):
    out = subprocess.run([sys.executable, GH, method, path],
                         input=json.dumps(body) if body is not None else None,
                         capture_output=True, text=True, timeout=120)
    try:
        return json.loads(out.stdout) if out.stdout.strip() else {}
    except json.JSONDecodeError:
        return {"_raw": out.stdout, "_err": out.stderr}

def git_blob_sha(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()

for rel in FILES:
    with open(os.path.join(ROOT, rel), "rb") as f:
        data = f.read()
    cur = gh("GET", "/repos/%s/contents/%s" % (REPO, rel))
    sha = cur.get("sha") if isinstance(cur, dict) else None
    local_sha = git_blob_sha(data)
    if sha and sha == local_sha:
        print("ALREADY", rel, local_sha)
        continue
    body = {"message": "Update couples D&D hub (%s)" % rel,
            "content": base64.b64encode(data).decode()}
    if sha:
        body["sha"] = sha
    res = gh("PUT", "/repos/%s/contents/%s" % (REPO, rel), body)
    got = (res.get("content") or {}).get("sha") if isinstance(res, dict) else None
    print("PUT", rel, "local", local_sha, "repo", got,
          "MATCH" if got == local_sha else "MISMATCH " + json.dumps(res)[:200])
