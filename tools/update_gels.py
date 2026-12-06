#!/usr/bin/env python3
"""Refresh the bundled gel catalogue (Genius Palette Pro/AutoPalette/Gels.json) from manufacturer websites.

* Lee    : every https://leefilters.com/colour/<code>-<name>/ page lists measured tungsten and daylight colour
           (x, y, Y). Those are fetched and merged into Gels.json, adding new filters and updating changed ones.
* Rosco / Gam : the public pages give only code, name and transmission %, NOT chromaticity. So they cannot update
           colour data; the script just reports codes that are on the site but missing from Gels.json, so you know
           what the dataset lacks.

Polite by design: obeys robots.txt, identifies itself, waits between requests, never retries aggressively.
Standard library only.   Usage:  python3 tools/update_gels.py [--limit N] [--dry-run] [--no-rosco] [--no-lee]
"""
from __future__ import annotations

import argparse
import html
import json
import re
import sys
import time
import urllib.error
import urllib.request
import urllib.robotparser
from pathlib import Path
from urllib.parse import urlparse

UA = "AutoPalette-gel-updater/0.1 (personal lighting tool; polite crawler)"
GELS = Path(__file__).resolve().parent.parent / "Genius Palette Pro/AutoPalette/Gels.json"
DELAY = 1.5   # seconds between requests to the same site

_robots: dict[str, urllib.robotparser.RobotFileParser] = {}
_last: dict[str, float] = {}


def allowed(url: str) -> bool:
    host = urlparse(url).netloc
    if host not in _robots:
        rp = urllib.robotparser.RobotFileParser()
        try:   # fetched with our own User-Agent (some sites refuse Python's default and robotparser then assumes "disallow all")
            req = urllib.request.Request(f"https://{host}/robots.txt", headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=30) as r:
                rp.parse(r.read().decode("utf-8", "ignore").splitlines())
        except Exception:
            rp = None   # unreachable robots.txt: be conservative, treat as disallowed
        _robots[host] = rp
    rp = _robots[host]
    return bool(rp and rp.can_fetch(UA, url))


def fetch(url: str) -> str | None:
    if not allowed(url):
        print(f"  robots.txt disallows {url}: skipped", file=sys.stderr)
        return None
    host = urlparse(url).netloc
    wait = DELAY - (time.time() - _last.get(host, 0))
    if wait > 0:
        time.sleep(wait)
    _last[host] = time.time()
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.read().decode("utf-8", "ignore")
    except (urllib.error.URLError, TimeoutError) as e:
        print(f"  failed {url}: {e}", file=sys.stderr)
        return None


def text_of(page: str) -> str:
    t = re.sub(r"<script.*?</script>|<style.*?</style>", "", page, flags=re.S)
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", t)))


# ---------------------------------------------------------------- Lee

def update_lee(gels: dict[str, dict], limit: int | None) -> tuple[list[str], list[str]]:
    sitemap = fetch("https://leefilters.com/sitemap.xml") or ""
    urls = sorted(set(re.findall(r"<loc>(https://leefilters\.com/colour/[^<]+)</loc>", sitemap)))
    print(f"Lee: {len(urls)} colour pages in sitemap" + (f" (limit {limit})" if limit else ""))
    # hex swatches come from the colour list page
    listing = fetch("https://leefilters.com/lighting/colour-list/") or fetch("https://leefilters.com/lighting/colour-list.html") or ""
    hexes = {m.group(2): m.group(1) for m in re.finditer(r'data-style="--colour: (#[0-9A-Fa-f]{6});" data-id="([^"]+)"', listing)}
    added, changed = [], []
    for n, url in enumerate(urls[:limit] if limit else urls, 1):
        slug = url.rstrip("/").rsplit("/", 1)[1]
        code, _, slug_name = slug.partition("-")
        page = fetch(url)
        if not page:
            continue
        t = text_of(page)
        m = re.search(r"Tungsten\s+Transmission Y ([\d.]+) x ([\d.]+) y ([\d.]+)", t)
        h1 = re.search(r"<h1[^>]*>(.*?)</h1>", page, re.S)
        title = html.unescape(re.sub(r"<[^>]+>", "", h1.group(1))).strip() if h1 else slug_name.replace("-", " ").title()
        name = re.sub(rf"^{re.escape(code)}\s*", "", title, flags=re.I).strip() or slug_name.replace("-", " ").title()
        print(f"  [{n}] {code} {name}: " + ("ok" if m else "no tungsten data"))
        if not m:
            continue
        gid = "L" + code.upper()
        old = gels.get(gid)
        rgb = old["rgb"] if old else [255, 255, 255]
        hx = hexes.get(code)
        if hx:
            rgb = [int(hx[i:i + 2], 16) for i in (1, 3, 5)]
        new = {"id": gid, "brand": "Lee", "series": "Lee", "name": name, "rgb": rgb,
               "x": float(m.group(2)), "y": float(m.group(3)), "Y": float(m.group(1))}
        if not old:
            added.append(gid)
        elif any(abs(old[k] - new[k]) > 1e-9 for k in ("x", "y", "Y")) or old["name"] != name:
            changed.append(gid)
        gels[gid] = new
    return added, changed


# ---------------------------------------------------------------- Rosco / Gam (report only)

ROSCO_LISTS = ["https://us.rosco.com/products/catalog/roscolux",
               "https://us.rosco.com/products/catalog/gamcolor",
               "https://us.rosco.com/products/catalog/e-colour"]


def report_rosco(gels: dict[str, dict], limit: int | None) -> list[str]:
    found: dict[str, str] = {}
    for base in ROSCO_LISTS:
        for page_no in range(0, 40 if not limit else 2):
            url = f"{base}?items_per_page=20&page={page_no}"
            page = fetch(url)
            if not page:
                break
            hits = re.findall(r"/en/products/filters/([a-z]\d+[a-z]?)-([a-z0-9-]+)", page)
            new = {c.upper(): n.replace("-", " ").title() for c, n in hits if c.upper() not in found}
            if not new:
                break
            found.update(new)
        print(f"Rosco site, {base.rsplit('/', 1)[1]}: {len(found)} codes so far")
    missing = sorted(c for c in found if c not in gels and c.replace("E", "E", 1) not in gels)
    return [f"{c} {found[c]}" for c in missing]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--limit", type=int, help="only fetch the first N pages per site (for testing)")
    ap.add_argument("--dry-run", action="store_true", help="show what would change, don't write Gels.json")
    ap.add_argument("--no-lee", action="store_true")
    ap.add_argument("--no-rosco", action="store_true")
    a = ap.parse_args()

    gels = {g["id"]: g for g in json.loads(GELS.read_text())}
    before = len(gels)
    added = changed = []
    if not a.no_lee:
        added, changed = update_lee(gels, a.limit)
        print(f"\nLee: {len(added)} new, {len(changed)} changed" + (f"\n  new: {', '.join(added)}" if added else "")
              + (f"\n  changed: {', '.join(changed)}" if changed else ""))
    if not a.no_rosco:
        missing = report_rosco(gels, a.limit)
        print(f"\nRosco/Gam codes on the website but not in Gels.json ({len(missing)}): "
              "these have no public colour data to scrape.")
        for m in missing[:60]:
            print("  ", m)
    if not a.dry_run and (added or changed):
        out = sorted(gels.values(), key=lambda g: (g["brand"], g["id"]))
        GELS.write_text(json.dumps(out, separators=(",", ":")))
        print(f"\nWrote {GELS} ({before} -> {len(out)} gels). Rebuild the app to use it.")
    else:
        print("\nNo changes written.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
