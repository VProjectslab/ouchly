#!/usr/bin/env python3
"""Downloads CC0 sounds from Freesound without an API key, via previews.

Usage:
  python3 tools/fetch_freesound.py "door slam" out/raw_doorslam.mp3

Walks the search results filtered to CC0, takes the first sound whose page
confirms a zero/1.0 licence, and fetches the hq preview.
Prints: OK <id> <url> | or FAIL <reason>.
"""
import os
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request

UA = {"User-Agent": "Mozilla/5.0 OuchlyFetch/1.0 (personal project)"}
FFPROBE = os.environ.get("FFPROBE", "ffprobe")


MAX_BYTES = 3 * 1024 * 1024  # a long field recording's preview can be tens of MB


def get(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=30) as r:
        data = r.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES:
            raise ValueError("too big")
        return data


def duration(path):
    try:
        out = subprocess.run(
            [FFPROBE, "-v", "error", "-show_entries", "format=duration",
             "-of", "csv=p=0", path],
            capture_output=True, text=True, timeout=20).stdout.strip()
        return float(out)
    except Exception:
        return None


def main():
    query, out = sys.argv[1], sys.argv[2]
    # optional 3rd argument: maximum duration in seconds — long
    # "compilations" are skipped and we try the next result
    max_dur = float(sys.argv[3]) if len(sys.argv) > 3 else None
    q = urllib.parse.quote_plus(query)
    search = f"https://freesound.org/search/?q={q}&f=license:%22Creative+Commons+0%22"
    html = get(search).decode("utf-8", "ignore")
    links = []
    for m in re.finditer(r'href="(/people/[^/]+/sounds/(\d+)/)"', html):
        if m.group(2) not in [l[1] for l in links]:
            links.append((m.group(1), m.group(2)))
    if not links:
        print("FAIL no results")
        return 1

    for path, sid in links[:4]:
        time.sleep(2)
        try:
            page = get("https://freesound.org" + path).decode("utf-8", "ignore")
        except Exception as e:
            continue
        if "zero/1.0" not in page:
            continue
        m = re.search(r'data-mp3="([^"]+)"', page)
        if not m:
            continue
        mp3 = m.group(1).replace("-lq.mp3", "-hq.mp3")
        time.sleep(1)
        try:
            data = get(mp3)
        except Exception:
            data = get(m.group(1))  # fall back to lq
        if len(data) < 4000:
            continue
        with open(out, "wb") as f:
            f.write(data)
        d = duration(out)
        if d is None or d < 0.2 or (max_dur and d > max_dur):
            continue   # broken or too long — try the next one
        print(f"OK {sid} {d:.1f}s https://freesound.org{path}")
        return 0

    print("FAIL no CC0 candidate with preview")
    return 1


if __name__ == "__main__":
    sys.exit(main())
