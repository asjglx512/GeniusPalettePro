#!/usr/bin/env python3
"""Builds Genius Palette Pro/AutoPalette/GelSpectra.json from eosti/color-filter-sds (MIT): gel transmission, 380-780 nm in 10 nm steps.
Usage: python3 tools/build_gel_spectra.py path/to/color-filter-sds/dataset/filters.json"""
import json, sys
from pathlib import Path
src = json.load(open(sys.argv[1]))["filters"]
gels = {g["id"] for g in json.load(open(Path(__file__).resolve().parent.parent / "Genius Palette Pro/AutoPalette/Gels.json"))}
out = {}
for gid, f in src.items():
    sd = f.get("sd")
    if gid not in gels or not sd:
        continue
    pts = sorted((int(k), float(v)) for k, v in sd.items())
    row = []
    for wl in range(380, 781, 10):
        if wl <= pts[0][0]: row.append(pts[0][1]); continue
        if wl >= pts[-1][0]: row.append(pts[-1][1]); continue
        for (a, va), (b, vb) in zip(pts, pts[1:]):
            if a <= wl <= b:
                row.append(va + (vb - va) * (wl - a) / (b - a)); break
    out[gid] = [round(v, 4) for v in row]
dest = Path(__file__).resolve().parent.parent / "Genius Palette Pro/AutoPalette/GelSpectra.json"
dest.write_text(json.dumps(out, separators=(",", ":")))
print(len(out), "gels with spectra ->", dest)
