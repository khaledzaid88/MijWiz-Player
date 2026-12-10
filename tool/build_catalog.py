#!/usr/bin/env python3
"""Builds MijWiz's catalogue: every singer, album and song the source site lists.

Runs weekly on GitHub Actions. Requests are made one at a time with a pause,
to stay gentle on the source site. The output is a compact gzip'd JSON file
that the app bundles and can also download as an over-the-air update.

Output format (catalog.json.gz):
{
  "v": 1, "generated": "...",
  "singers": [[id, name, [categoryIds], image_or_null], ...],
  "albums":  [[id, title, year_or_null, singerId], ...],
  "songs":   [[id, title, singerId, durationSec_or_0, listens_or_0], ...]
}
"""
import gzip
import json
import re
import sys
import time
import urllib.error
import urllib.request
from collections import defaultdict
from datetime import datetime, timezone

from bs4 import BeautifulSoup

BASE = "https://www.albumaty.com"
UA = ("Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36")
CATEGORIES = ["1", "2", "3", "11", "12", "13"]
PAUSE = 0.7  # seconds between requests

BRAND = re.compile(r"(www\.)?(albumaty|alboumaty|albumati)(\.com)?|البوماتي|ألبوماتي|البوماتى", re.I)
PREFIX = re.compile(r"^(تحميل\s+)?(اغنية|أغنية|اغاني|أغاني|ألبوم|البوم|إلبوم)\s+")
ARABIC_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")

_last = 0.0
stats = defaultdict(int)


def fetch(path):
    global _last
    url = path if path.startswith("http") else BASE + path
    for attempt in range(4):
        wait = PAUSE - (time.time() - _last)
        if wait > 0:
            time.sleep(wait)
        _last = time.time()
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "ar,en;q=0.8"})
            with urllib.request.urlopen(req, timeout=30) as r:
                stats["requests"] += 1
                return r.read().decode("utf-8", errors="replace")
        except urllib.error.HTTPError as e:
            if e.code == 404:
                stats["404"] += 1
                return None
            time.sleep(3 * (attempt + 1))
        except Exception:
            time.sleep(3 * (attempt + 1))
    stats["failed"] += 1
    return None


def clean(s):
    s = BRAND.sub("", s or "")
    s = re.sub(r"\s+", " ", s).strip(" -|،,")
    return s.strip()


def strip_prefix(s):
    s = PREFIX.sub("", clean(s))
    s = re.sub(r"\s*-?\s*mp3$", "", s, flags=re.I)
    return s.strip()


def id_from(href, kind):
    m = re.search(rf"/{kind}/(\d+)\.html", href or "")
    return m.group(1) if m else None


def absolute(src):
    if not src:
        return None
    src = src.strip()
    if not src or src.startswith("data:"):
        return None
    if src.startswith("http"):
        return src
    if src.startswith("//"):
        return "https:" + src
    return BASE + (src if src.startswith("/") else "/" + src)


def placeholder_path(url):
    path = re.sub(r"^https?://[^/]+", "", url).lower()
    if "/uploads/" not in path:
        return True
    return any(m in path for m in ("logo", "default", "noimage", "no-image", "no_image",
                                   "placeholder", "albumaty", "avatar", "blank"))


def to_int(s):
    if not s:
        return 0
    digits = re.sub(r"[^0-9]", "", s.translate(ARABIC_DIGITS))
    return int(digits) if digits else 0


def duration(text):
    m = re.search(r"الوقت\s*:?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?", text)
    if not m:
        return 0
    a, b, c = int(m.group(1)), int(m.group(2)), m.group(3)
    return a * 3600 + b * 60 + int(c) if c else a * 60 + b


def item_container(a):
    current = a
    while True:
        parent = current.parent
        if parent is None or parent.name in ("body", "html", "[document]"):
            return current
        ids = {id_from(x.get("href"), "song") for x in parent.select('a[href*="/song/"]')}
        ids.discard(None)
        if len(ids) > 1:
            return current
        current = parent


def page_links(soup, pattern):
    """Other pages of the same listing (pagination), if the site has any."""
    found = set()
    for a in soup.find_all("a", href=True):
        href = a["href"]
        if re.search(pattern, href):
            found.add(href)
    return found


def parse_singer_page(html, singer_id):
    soup = BeautifulSoup(html, "html.parser")
    songs = {}
    by_id = defaultdict(list)
    for a in soup.select('a[href*="/song/"]'):
        sid = id_from(a.get("href"), "song")
        if sid:
            by_id[sid].append(a)
    for sid, anchors in by_id.items():
        container = item_container(anchors[0])
        title = ""
        for a in anchors:
            t = strip_prefix(a.get_text(" "))
            if len(t) > len(title):
                title = t
        if not title:
            img = container.find("img")
            title = strip_prefix((anchors[0].get("title") or (img.get("alt") if img else "") or ""))
        if not title:
            continue
        text = re.sub(r"\s+", " ", container.get_text(" "))
        listens = re.search(r"[إا]ستماع\s*:?\s*([\d,٠-٩]+)", text)
        songs[sid] = [int(sid), title, int(singer_id), duration(text), to_int(listens.group(1) if listens else "")]
    albums = {}
    for a in soup.select('a[href*="/album/"]'):
        aid = id_from(a.get("href"), "album")
        raw = clean(a.get_text(" "))
        if not aid or not raw or aid in albums:
            continue
        years = re.findall(r"(?:19|20)\d{2}", raw)
        year = int(years[-1]) if years else None
        title = strip_prefix(raw)
        if year and title.endswith(str(year)):
            title = title[: -len(str(year))].strip()
        albums[aid] = [int(aid), title or raw, year, int(singer_id)]
    og = soup.find("meta", attrs={"property": "og:image"}) or soup.find("meta", attrs={"name": "og:image"})
    image = absolute(og.get("content")) if og else None
    h1 = soup.find("h1")
    name = strip_prefix(h1.get_text(" ")) if h1 else ""
    return name, image, songs, albums, soup


def main():
    limit = int(sys.argv[1]) if len(sys.argv) > 1 else 0  # for test runs
    started = time.time()

    singers = {}  # id -> {name, cats:set, image}
    menu_albums = set()  # album links on category pages = the site's menu
    for cat in CATEGORIES:
        pages = [f"/cat/{cat}.html"]
        seen_pages = set()
        while pages:
            p = pages.pop(0)
            if p in seen_pages or len(seen_pages) > 60:
                continue
            seen_pages.add(p)
            html = fetch(p)
            if not html:
                continue
            soup = BeautifulSoup(html, "html.parser")
            for a in soup.select('a[href*="/album/"]'):
                aid = id_from(a.get("href"), "album")
                if aid:
                    menu_albums.add(aid)
            for a in soup.select('a[href*="/singer/"]'):
                sid = id_from(a.get("href"), "singer")
                name = strip_prefix(a.get_text(" "))
                if not sid or not name:
                    continue
                s = singers.setdefault(sid, {"name": name, "cats": set(), "image": None})
                s["cats"].add(cat)
            for link in page_links(soup, rf"/cat/{cat}([/_-]|\.html\?|\?)\w*"):
                path = re.sub(r"^https?://[^/]+", "", link)
                if path not in seen_pages:
                    pages.append(path)
        stats[f"category_{cat}_pages"] = len(seen_pages)
        print(f"category {cat}: {len(seen_pages)} page(s), singers so far {len(singers)}", flush=True)

    songs, albums = {}, {}
    album_seen_on = defaultdict(set)  # album id -> singers whose page links it
    ids = sorted(singers, key=int)
    if limit:
        ids = ids[:limit]
    for n, sid in enumerate(ids, 1):
        pages = [f"/singer/{sid}.html"]
        seen_pages = set()
        while pages:
            p = pages.pop(0)
            if p in seen_pages or len(seen_pages) > 30:
                continue
            seen_pages.add(p)
            html = fetch(p)
            if not html:
                continue
            name, image, page_songs, page_albums, soup = parse_singer_page(html, sid)
            if name and len(seen_pages) == 1:
                singers[sid]["name"] = name
            if image and not singers[sid]["image"]:
                singers[sid]["image"] = image
            for k, v in page_songs.items():
                songs.setdefault(k, v)
            for k, v in page_albums.items():
                albums.setdefault(k, v)
                album_seen_on[k].add(sid)
            for link in page_links(soup, rf"/singer/{sid}([/_-]\d+|\.html\?|\?)"):
                path = re.sub(r"^https?://[^/]+", "", link)
                if path not in seen_pages:
                    pages.append(path)
        if len(seen_pages) > 1:
            stats["singers_with_more_pages"] += 1
        if n % 100 == 0:
            mins = (time.time() - started) / 60
            print(f"{n}/{len(ids)} singers, {len(songs)} songs, {mins:.0f} min", flush=True)

    # Pictures shared by several singers are the site's placeholders: drop them.
    image_count = defaultdict(int)
    for s in singers.values():
        if s["image"]:
            image_count[s["image"]] += 1
    for s in singers.values():
        img = s["image"]
        if img and (placeholder_path(img) or image_count[img] >= 3):
            s["image"] = None
            stats["placeholder_images_dropped"] += 1

    # An "album" linked from many different singers' pages is a menu link.
    for aid, seen in album_seen_on.items():
        if len(seen) >= 5:
            menu_albums.add(aid)
    for aid in menu_albums:
        albums.pop(aid, None)
    stats["menu_albums"] = len(menu_albums)

    out = {
        "v": 1,
        "generated": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "singers": [[int(k), v["name"], sorted(v["cats"], key=int), v["image"]] for k, v in sorted(singers.items(), key=lambda x: int(x[0]))],
        "albums": sorted(albums.values()),
        "menuAlbums": sorted(int(a) for a in menu_albums),
        "songs": sorted(songs.values()),
    }
    raw = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    with gzip.open("catalog.json.gz", "wb", compresslevel=9) as f:
        f.write(raw)

    stats["singers"] = len(out["singers"])
    stats["albums"] = len(out["albums"])
    stats["songs"] = len(out["songs"])
    stats["songs_with_listens"] = sum(1 for s in out["songs"] if s[4])
    stats["songs_with_duration"] = sum(1 for s in out["songs"] if s[3])
    stats["albums_with_year"] = sum(1 for a in out["albums"] if a[2])
    stats["singers_with_image"] = sum(1 for s in out["singers"] if s[3])
    stats["json_bytes"] = len(raw)
    stats["minutes"] = round((time.time() - started) / 60, 1)
    print(json.dumps(stats, indent=2), flush=True)
    print("sample songs:", json.dumps(out["songs"][:3], ensure_ascii=False))
    print("sample singers:", json.dumps(out["singers"][:3], ensure_ascii=False))


if __name__ == "__main__":
    main()
