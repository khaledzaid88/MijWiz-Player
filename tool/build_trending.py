#!/usr/bin/env python3
"""Fresh listen counts for the site's newest songs, for «الرائج الآن».

The weekly catalogue's counts are up to a week old, and songs added since
aren't in it. This reads the singer pages of the newest ~1,500 songs (and of
the songs on the site's «latest songs» list) and writes trending.json.gz:

  {"generated": "...", "maxId": n,
   "songs":   [[id, title, singerId, durationSec_or_0, listens], ...],
   "singers": {"id": [name, image_or_null], ...}}   # singers the catalogue lacks

Usage: build_trending.py catalog.json.gz trending.json.gz
"""
import gzip, json, re, sys, time
from datetime import datetime, timezone

from bs4 import BeautifulSoup

import build_catalog as B

B.PAUSE = 1.0  # a little slower than the weekly read: this runs twice a day
WINDOW = 1500


def latest_list():
    """Songs on the site's «latest songs» pages: {song_id: singer_id or None}."""
    found = {}
    pages, seen = ["/nowlastsongsnow.html"], set()
    while pages and len(seen) < 4:
        p = pages.pop(0)
        if p in seen:
            continue
        seen.add(p)
        html = B.fetch(p)
        if not html:
            continue
        soup = BeautifulSoup(html, "html.parser")
        for a in soup.select('a[href*="/song/"]'):
            href = a.get("href") or ""
            if re.search(r"/[an]/song/", href):
                continue  # main section only
            sid = B.id_from(href, "song")
            if not sid:
                continue
            box = B.item_container(a)
            singer = None
            for s in box.select('a[href*="/singer/"]'):
                h = s.get("href") or ""
                if not re.search(r"/[an]/singer/", h):
                    singer = B.id_from(h, "singer")
                    break
            if found.get(sid) is None:
                found[sid] = singer
        for link in B.page_links(soup, r"nowlastsongsnow[^\"']*(page|\?)"):
            pages.append(re.sub(r"^https?://[^/]+", "", link))
    return found


def main(cat_path, out_path):
    started = time.time()
    cat = json.load(gzip.open(cat_path))
    songs = cat["songs"]
    known_singers = {str(s[0]) for s in cat["singers"]}
    max_id = max(int(s[0]) for s in songs if int(s[0]) < 1_000_000)
    singer_of = {int(s[0]): str(s[2]) for s in songs}

    latest = latest_list()
    print(f"latest list: {len(latest)} songs", flush=True)
    new_max = max([max_id] + [int(k) for k in latest])
    lo = new_max - WINDOW

    singers = {singer_of[i] for i in range(lo, new_max + 1) if i in singer_of}
    singers |= {s for k, s in latest.items() if s and int(k) >= lo}
    print(f"catalogue max {max_id}, site max {new_max}, {len(singers)} singers to read", flush=True)

    fresh, extra = {}, {}
    for n, sid in enumerate(sorted(singers, key=int), 1):
        pages, seen = [f"/singer/{sid}.html"], set()
        while pages and len(seen) < 3:  # the newest songs are on the first pages
            p = pages.pop(0)
            if p in seen:
                continue
            seen.add(p)
            html = B.fetch(p)
            if not html:
                continue
            name, image, page_songs, _, soup = B.parse_singer_page(html, sid)
            if sid not in known_singers and name and sid not in extra:
                extra[sid] = [name, image]
            for k, row in page_songs.items():
                if int(k) >= lo and row[4]:
                    fresh[int(k)] = row
            for link in B.page_links(soup, rf"/singer/{sid}([/_-]\d+|\.html\?|\?)"):
                path = re.sub(r"^https?://[^/]+", "", link)
                if path not in seen and not re.search(r"/[an]/", path):
                    pages.append(path)
        if n % 50 == 0:
            print(f"{n}/{len(singers)} singers, {len(fresh)} songs, {(time.time() - started) / 60:.0f} min", flush=True)

    out = {
        "generated": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "maxId": new_max,
        "songs": sorted(fresh.values(), key=lambda r: -r[0]),
        "singers": extra,
    }
    for row in out["songs"]:
        row[1] = B.BRAND.sub("", row[1]).strip()
    raw = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    with gzip.open(out_path, "wb") as f:
        f.write(raw)
    new_songs = sum(1 for r in out["songs"] if r[0] > max_id)
    print(f"trending: {len(out['songs'])} songs ({new_songs} newer than the catalogue), "
          f"{len(extra)} new singers, {B.stats['requests']} requests, "
          f"{(time.time() - started) / 60:.0f} min", flush=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
