#!/usr/bin/env python3
"""Classify each shipped world map into a 48x32 terrain grid (v2).

Pixel-fraction based, tuned for the watercolor art: the sea is a pale
cool grey-blue, lakes are saturated teal, land parchment is warm.
Classes: O=open ocean (water connected to a map edge), L=inland lake,
F=forest, M=hills/mountains, S=snow/ice, D=desert, V=lava, .=open land.
Output: terrain.json {world: [32 strings of 48]} + overlay PNGs.
"""
import json, os, colorsys
from collections import deque
from PIL import Image, ImageDraw

HUB = os.path.expanduser("~/workspace/dnd-hub")
OUT = os.path.dirname(os.path.abspath(__file__))
WORLDS = {
    "valenor": "assets/world-map.jpg",
    "aethoria": "assets/world-maps/aethoria.webp",
    "thalindor": "assets/world-maps/thalindor.webp",
    "pyravane": "assets/world-maps/pyravane.webp",
    "sylvaris": "assets/world-maps/sylvaris.webp",
    "caelumere": "assets/world-maps/caelumere.webp",
    "kharadune": "assets/world-maps/kharadune.webp",
    "isilmere": "assets/world-maps/isilmere.webp",
}
COLS, ROWS = 48, 32

def cell_fractions(im, gx, gy):
    W, H = im.size
    x0, x1 = int(gx * W / COLS), int((gx + 1) * W / COLS)
    y0, y1 = int(gy * H / ROWS), int((gy + 1) * H / ROWS)
    fr = dict(water=0, snow=0, forest=0, rock=0, desert=0, lava=0, n=0)
    px = im.load()
    for y in range(y0, y1, 2):
        for x in range(x0, x1, 2):
            r, g, b = px[x, y]
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            fr["n"] += 1
            blueish = 0.42 <= h <= 0.72 and s > 0.12
            coolgray = s < 0.20 and b >= r - 8 and 0.35 < v < 0.88
            if blueish:
                fr["water"] += 1
                fr["teal"] = fr.get("teal", 0) + 1
            elif coolgray:
                fr["water"] += 1
            if v > 0.86 and s < 0.22:
                fr["snow"] += 1
            if 0.19 <= h <= 0.47 and s > 0.28 and v < 0.60:
                fr["forest"] += 1
            if (h < 0.06 or h > 0.95) and s > 0.5 and v > 0.4:
                fr["lava"] += 1
            if 0.07 <= h <= 0.16 and s > 0.30 and v > 0.55:
                fr["desert"] += 1
            if s < 0.36 and 0.30 <= v <= 0.82 and r >= b - 2 and not (blueish or coolgray):
                fr["rock"] += 1
    n = fr.pop("n")
    return {k: v / n for k, v in fr.items()}

def classify_world(path):
    im = Image.open(path).convert("RGB")
    raw = []
    for gy in range(ROWS):
        row = []
        for gx in range(COLS):
            f = cell_fractions(im, gx, gy)
            if f["water"] >= 0.50 or f.get("teal", 0) >= 0.30:
                row.append("W")
            elif f["snow"] >= 0.50:
                row.append("S")
            elif f["lava"] >= 0.35:
                row.append("V")
            elif f["forest"] >= 0.45:
                row.append("F")
            elif f["rock"] >= 0.50:
                row.append("M")
            elif f["desert"] >= 0.50:
                row.append("D")
            else:
                row.append(".")
        raw.append(row)
    seen = [[False] * COLS for _ in range(ROWS)]
    q = deque()
    for gx in range(COLS):
        for gy in (0, ROWS - 1):
            if raw[gy][gx] == "W" and not seen[gy][gx]:
                seen[gy][gx] = True; q.append((gx, gy))
    for gy in range(ROWS):
        for gx in (0, COLS - 1):
            if raw[gy][gx] == "W" and not seen[gy][gx]:
                seen[gy][gx] = True; q.append((gx, gy))
    while q:
        gx, gy = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = gx + dx, gy + dy
            if 0 <= nx < COLS and 0 <= ny < ROWS and raw[ny][nx] == "W" and not seen[ny][nx]:
                seen[ny][nx] = True; q.append((nx, ny))
    out = []
    for gy in range(ROWS):
        s = ""
        for gx in range(COLS):
            c = raw[gy][gx]
            if c == "W":
                c = "O" if seen[gy][gx] else "L"
            s += c
        out.append(s)
    return out, im

COLORS = {"O": (40, 90, 200), "L": (40, 190, 220), "F": (30, 130, 40),
          "M": (150, 110, 70), "S": (240, 240, 250), "D": (230, 200, 90),
          "V": (230, 60, 20), ".": (250, 240, 200)}

def overlay(wid, grid, im):
    W, H = im.size
    ov = im.copy()
    d = ImageDraw.Draw(ov, "RGBA")
    for gy in range(ROWS):
        for gx in range(COLS):
            c = grid[gy][gx]
            x0, y0 = gx * W / COLS, gy * H / ROWS
            x1, y1 = (gx + 1) * W / COLS, (gy + 1) * H / ROWS
            col = COLORS[c]
            d.rectangle([x0, y0, x1, y1], fill=col + (70,), outline=col + (160,))
    ov.save(os.path.join(OUT, f"overlay-{wid}.png"))

def main():
    grids = {}
    for wid, rel in WORLDS.items():
        grid, im = classify_world(os.path.join(HUB, rel))
        grids[wid] = grid
        overlay(wid, grid, im)
        print(f"== {wid}")
        for r in grid:
            print("  " + r)
    with open(os.path.join(OUT, "terrain.json"), "w") as fh:
        json.dump(grids, fh, indent=1)
    print("wrote terrain.json + overlays")

if __name__ == "__main__":
    main()
