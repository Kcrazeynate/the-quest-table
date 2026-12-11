#!/usr/bin/env python3
"""Step 1+2 of the music move clone stage: enable the r2.dev managed
domain and set bucket CORS, verifying both by reading them back."""
import json, sys
sys.path.insert(0, ".")
from cf import call, bucket_path

# --- Step 1: enable managed r2.dev domain ---
body = json.dumps({"enabled": True}).encode()
status, _, resp = call("PUT", bucket_path("/domains/managed"), data=body,
                       headers={"Content-Type": "application/json"})
print("PUT domains/managed ->", status, resp.decode("utf-8", "replace")[:500])

status, _, resp = call("GET", bucket_path("/domains/managed"))
print("GET domains/managed ->", status, resp.decode("utf-8", "replace")[:500])

# --- Step 2: CORS ---
# No clone GitHub Pages origin could be identified in the rehearsal
# records (the "clone" there is the Supabase clone project; the GitHub
# account has only the production repo). Production Pages origin only.
cors = {
    "rules": [
        {
            "allowed": {
                "origins": ["https://kcrazeynate.github.io"],
                "methods": ["GET", "HEAD"],
                "headers": ["Range", "Origin", "Content-Type"],
            },
            "exposeHeaders": ["Content-Length", "Content-Range",
                              "Accept-Ranges", "ETag"],
            "maxAgeSeconds": 3600,
        }
    ]
}
body = json.dumps(cors).encode()
status, _, resp = call("PUT", bucket_path("/cors"), data=body,
                       headers={"Content-Type": "application/json"})
print("PUT cors ->", status, resp.decode("utf-8", "replace")[:800])

status, _, resp = call("GET", bucket_path("/cors"))
print("GET cors ->", status, resp.decode("utf-8", "replace")[:1200])
