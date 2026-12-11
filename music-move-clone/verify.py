#!/usr/bin/env python3
"""Public-side verification per plan §3.3, against the r2.dev domain.
No credential is used: these are plain public fetches."""
import json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = "https://pub-bb3758ec51924f839933b4f58fc6b523.r2.dev"
MOODS = ["opening", "travel", "combat", "dungeon", "town", "rest"]


def curl_head(url, extra=None):
    cmd = ["curl", "-sI", "--max-time", "60"] + (extra or []) + [url]
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    headers = {}
    status = None
    for line in out.splitlines():
        if line.startswith("HTTP/"):
            status = int(line.split()[1])
        elif ":" in line:
            k, v = line.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    return status, headers


def main():
    manifest = json.load(open(os.path.join(HERE, "manifest.json")))
    files = manifest["files"]
    results = {"head_failures": [], "range": {}, "cors": {}, "content_type_bad": []}

    # 1. HEAD every object, compare content-length, note accept-ranges + type
    for i, e in enumerate(files, 1):
        status, h = curl_head(f"{BASE}/{e['name']}")
        clen = h.get("content-length")
        if status != 200 or clen is None or int(clen) != e["size"]:
            results["head_failures"].append(
                {"name": e["name"], "status": status, "content_length": clen,
                 "expected": e["size"]})
        if h.get("content-type") != "audio/mpeg":
            results["content_type_bad"].append(
                {"name": e["name"], "content_type": h.get("content-type")})
        if i % 32 == 0:
            print(f"HEAD {i}/{len(files)}", flush=True)
    print(f"HEAD done: {len(files) - len(results['head_failures'])}/{len(files)} ok, "
          f"content-type bad: {len(results['content_type_bad'])}", flush=True)

    # 2. One range request per mood batch: bytes 0-999 must give 206 + 1000 bytes
    for mood in MOODS:
        e = next(x for x in files if x["mood"] == mood)
        out = subprocess.run(
            ["curl", "-s", "--max-time", "60", "-o", "/tmp/range.bin", "-w", "%{http_code}",
             "-H", "Range: bytes=0-999", f"{BASE}/{e['name']}"],
            capture_output=True, text=True)
        got = os.path.getsize("/tmp/range.bin")
        results["range"][mood] = {"file": e["name"], "status": out.stdout.strip(),
                                  "bytes": got}
        print(f"RANGE {mood}: {e['name']} -> HTTP {out.stdout.strip()}, {got} bytes",
              flush=True)

    # 3. CORS: Origin header on a plain GET (headers only) for both a GET and
    #    a preflight-style check on one object
    e = files[0]
    status, h = curl_head(f"{BASE}/{e['name']}",
                          extra=["-H", "Origin: https://kcrazeynate.github.io"])
    results["cors"] = {
        "file": e["name"], "status": status,
        "access_control_allow_origin": h.get("access-control-allow-origin"),
        "access_control_expose_headers": h.get("access-control-expose-headers"),
        "accept_ranges": h.get("accept-ranges"),
    }
    print("CORS:", json.dumps(results["cors"]), flush=True)

    json.dump(results, open(os.path.join(HERE, "verify-results.json"), "w"), indent=1)
    ok = (not results["head_failures"] and not results["content_type_bad"]
          and all(v["status"] == "206" and v["bytes"] == 1000
                  for v in results["range"].values())
          and results["cors"]["access_control_allow_origin"] is not None)
    print("VERIFY", "PASS" if ok else "FAIL", flush=True)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
