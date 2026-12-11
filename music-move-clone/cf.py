#!/usr/bin/env python3
"""Shared Cloudflare R2 REST helper for the music move (clone stage).

Uses the registered custom.cloudflare-r2 credential via the surrogate
pattern from the connector doc. Never prints the credential.
"""
import sys, urllib.request, urllib.error

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import add_surrogate_to_request

ACCT = "eec5bf19648374508c9412fa6ad2e414"
BUCKET = "quest-table-music"
API = "https://api.cloudflare.com/client/v4"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise RuntimeError("redirect refused, verify the endpoint")


def call(method, path, data=None, headers=None, timeout=120):
    """Return (status, response_headers_dict, body_bytes). HTTP errors are
    returned, not raised, so callers can inspect Cloudflare error codes."""
    req = urllib.request.Request(API + path, data=data, method=method)
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    add_surrogate_to_request(req, "custom.cloudflare-r2",
                             allowed_hosts=["api.cloudflare.com"])
    try:
        with urllib.request.build_opener(NoRedirect()).open(req, timeout=timeout) as r:
            return r.status, dict(r.headers.items()), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers.items()) if e.headers else {}, e.read()


def bucket_path(suffix=""):
    return f"/accounts/{ACCT}/r2/buckets/{BUCKET}{suffix}"


def object_path(key):
    return bucket_path("/objects/" + urllib.parse.quote(key, safe="/"))


import urllib.parse  # noqa: E402  (used by object_path)
