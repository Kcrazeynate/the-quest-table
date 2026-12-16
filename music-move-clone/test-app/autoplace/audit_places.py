#!/usr/bin/env python3
"""Audit every placed marker on every live campaign map in production.

Checks (same rules the new auto-placer uses):
- in water: the marker's cell AND all 4 neighbours are water (a pin on a
  shore cell, with land next door, passes; a pin in open water fails)
- wrong region: for markers whose label matches a story location that
  has a region section, the point must sit inside that region's traced
  mask (Valenor / Kharadune only; other worlds have no masks)
- stacked: another marker on the same map closer than 1.5 squares
- in fog: the marker's cell is not revealed on its map
Read-only. Prints one line per problem plus a summary.
"""
import json, os, subprocess, sys

SB = "/home/hatch/workspace/custom-connectors/custom.supabase/bin/supabase.py"
HERE = os.path.dirname(os.path.abspath(__file__))
HUB = os.path.expanduser("~/workspace/dnd-hub")

def get(path):
    out = subprocess.run([sys.executable, SB, "GET", path], capture_output=True, text=True, timeout=120)
    return json.loads(out.stdout)

WORLD_FILES = {
    "assets/world-map.jpg": "valenor",
    "assets/world-maps/aethoria.webp": "aethoria",
    "assets/world-maps/thalindor.webp": "thalindor",
    "assets/world-maps/pyravane.webp": "pyravane",
    "assets/world-maps/sylvaris.webp": "sylvaris",
    "assets/world-maps/caelumere.webp": "caelumere",
    "assets/world-maps/kharadune.webp": "kharadune",
    "assets/world-maps/isilmere.webp": "isilmere",
}

def world_of(image_url):
    if not image_url:
        return None
    for suffix, wid in WORLD_FILES.items():
        if image_url.endswith(suffix):
            return wid
    return None

def norm(s):
    return " ".join(str(s or "").strip().lower().split())

def in_poly(x, y, poly):
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        a, b = poly[i], poly[j]
        if (a[1] > y) != (b[1] > y) and x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0]:
            inside = not inside
        j = i
    return inside

def main():
    terrain = json.load(open(os.path.join(HERE, "terrain.json")))
    masks = {}
    for wid, fn in (("valenor", "region-masks-valenor.json"), ("kharadune", "region-masks-kharadune.json")):
        try:
            data = json.load(open(os.path.join(HUB, fn)))
            masks[wid] = data.get("points_percent_clockwise") or data.get("regions") or data
        except Exception as e:
            print("mask load failed", wid, e)

    campaigns = {c["id"]: c for c in get("/rest/v1/campaigns?select=id,name")}
    maps = get("/rest/v1/maps?select=id,campaign_id,name,image_url")
    markers = get("/rest/v1/map_markers?select=id,campaign_id,map_id,x,y,label,kind,visited")
    cells = get("/rest/v1/map_cells?select=map_id,x,y,revealed&revealed=eq.true")
    revealed = {}
    for c in cells:
        revealed.setdefault(c["map_id"], set()).add((c["x"], c["y"]))

    # story locations with region sections, by normalised name
    loc_region = {}
    for s in get("/rest/v1/stories?select=fields"):
        for loc in ((s.get("fields") or {}).get("locations") or []):
            sec = loc.get("map_section") or ""
            if sec.startswith("region:") and loc.get("name"):
                loc_region[norm(loc["name"])] = sec

    map_by_id = {m["id"]: m for m in maps}
    by_map = {}
    for mk in markers:
        by_map.setdefault(mk["map_id"], []).append(mk)

    problems = []
    checked = 0
    for mk in markers:
        checked += 1
        m = map_by_id.get(mk["map_id"])
        cname = (campaigns.get(mk["campaign_id"]) or {}).get("name", "?")
        where = f"{mk['label']} [{cname} / {m['name'] if m else '?'}] at ({mk['x']}, {mk['y']})"
        wid = world_of(m["image_url"]) if m else None
        gx, gy = int(float(mk["x"])), int(float(mk["y"]))
        if wid and wid in terrain:
            grid = terrain[wid]
            def cls(cx, cy):
                if 0 <= cx < 48 and 0 <= cy < 32:
                    return grid[cy][cx]
                return "O"
            if cls(gx, gy) in "OL" and all(cls(gx + dx, gy + dy) in "OL" for dx, dy in ((1,0),(-1,0),(0,1),(0,-1))):
                problems.append(f"IN WATER: {where} - cell and all neighbours are open water on {wid}")
            # wrong region
            sec = loc_region.get(norm(mk["label"]))
            if sec and wid in masks:
                poly = None
                regs = masks[wid]
                if isinstance(regs, dict):
                    entry = regs.get(sec)
                    if isinstance(entry, dict):
                        poly = entry.get("polygon") or entry.get("points")
                    elif isinstance(entry, list):
                        poly = entry
                if poly:
                    px, py = float(mk["x"]) / 48 * 100, float(mk["y"]) / 32 * 100
                    if not in_poly(px, py, poly):
                        problems.append(f"WRONG REGION: {where} - story section is {sec} but the pin sits outside it on {wid}")
        # stacked
        for other in by_map.get(mk["map_id"], []):
            if other["id"] != mk["id"]:
                d = ((float(other["x"]) - float(mk["x"])) ** 2 + (float(other["y"]) - float(mk["y"])) ** 2) ** 0.5
                if d < 1.5:
                    problems.append(f"STACKED: {where} - only {d:.1f} squares from {other['label']}")
                    break
        # fog
        if (gx, gy) not in revealed.get(mk["map_id"], set()):
            problems.append(f"IN FOG: {where} - its square is not revealed on that map")
    print(f"checked {checked} markers on {len(maps)} maps across {len(campaigns)} campaigns")
    if problems:
        print(f"{len(problems)} problem(s):")
        for p in problems:
            print(" -", p)
    else:
        print("no problems found")

if __name__ == "__main__":
    main()
