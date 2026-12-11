#!/usr/bin/env python3
"""Upload every manifest file to quest-table-music, keyed by basename,
Content-Type audio/mpeg. Resumable: objects whose HEAD already shows the
manifest byte size are skipped. Progress is kept in upload-log.json."""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cf import call, object_path

HERE = os.path.dirname(os.path.abspath(__file__))
LOCAL_DIR = os.path.expanduser("~/workspace/dnd-hub/assets/music")
DL_DIR = os.path.join(HERE, "downloads")
LOG_PATH = os.path.join(HERE, "upload-log.json")
MOOD_ORDER = ["opening", "travel", "combat", "dungeon", "town", "rest"]


def head_size(key):
    status, headers, _ = call("HEAD", object_path(key), timeout=60)
    if status == 200:
        for k, v in headers.items():
            if k.lower() == "content-length":
                return int(v)
    return None


def source_path(entry):
    p = os.path.join(LOCAL_DIR, entry["name"])
    return p if os.path.exists(p) else os.path.join(DL_DIR, entry["name"])


def main():
    manifest = json.load(open(os.path.join(HERE, "manifest.json")))
    files = sorted(manifest["files"],
                   key=lambda e: (MOOD_ORDER.index(e["mood"]), e["name"]))
    log = {}
    if os.path.exists(LOG_PATH):
        log = json.load(open(LOG_PATH))
    done = skipped = failed = 0
    for i, entry in enumerate(files, 1):
        name, size = entry["name"], entry["size"]
        if log.get(name, {}).get("status") == "uploaded":
            skipped += 1
            continue
        existing = head_size(name)
        if existing == size:
            log[name] = {"status": "uploaded", "size": size, "via": "head-skip"}
            skipped += 1
            print(f"[{i}/{len(files)}] SKIP {name} (already {size})", flush=True)
            json.dump(log, open(LOG_PATH, "w"), indent=1)
            continue
        with open(source_path(entry), "rb") as f:
            data = f.read()
        assert len(data) == size, f"local size mismatch for {name}"
        ok = False
        for attempt in range(1, 4):
            status, _, resp = call("PUT", object_path(name), data=data,
                                   headers={"Content-Type": "audio/mpeg"},
                                   timeout=300)
            if status == 200:
                try:
                    r = json.loads(resp.decode())["result"]
                    log[name] = {"status": "uploaded", "size": r.get("size", size),
                                 "etag": r.get("etag"), "via": "put"}
                except Exception:
                    log[name] = {"status": "uploaded", "size": size, "via": "put"}
                ok = True
                done += 1
                print(f"[{i}/{len(files)}] PUT {name} ({size}) ok", flush=True)
                break
            print(f"[{i}/{len(files)}] PUT {name} attempt {attempt} -> HTTP {status}: "
                  f"{resp.decode('utf-8', 'replace')[:200]}", flush=True)
            time.sleep(2 * attempt)
        if not ok:
            failed += 1
            log[name] = {"status": "FAILED", "size": size}
        json.dump(log, open(LOG_PATH, "w"), indent=1)
    print(f"SUMMARY uploaded={done} skipped={skipped} failed={failed}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
