"""Reads the site's second section (/a/…, the older archive) slowly and keeps
the result as archive.json.gz, for build_catalog.py to merge in.

Resumable: progress lives in archive-state.json.gz (a release asset), so a run
that stops (time limit, the site refusing for a while) carries on next time.

Phases:
  singers  /a/cat/<c>.html            → every singer id and name
  pages    /a/singer/<id>.html        → songs (id, title, listens), albums (id, title, year, cover), photo
  albums   /a/album/<id>.html         → which songs are in each album (for years and album pages)
  hosts    one song page per singer   → where its audio is, and whether that server answers

Usage: python tool/build_archive.py <minutes budget>
"""
import gzip
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from bs4 import BeautifulSoup

BASE = "https://www.albumaty.com"
UA = ("Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36")
PAUSE = 1.2
# Which section: "a" (the older archive) or "n" (the section with nghmaty files).
SEC = os.environ.get("ARCHIVE_SECTION", "a")
STATE = "archive-state.json.gz" if SEC == "a" else f"archive-{SEC}-state.json.gz"
OUT = "archive.json.gz" if SEC == "a" else f"archive-{SEC}.json.gz"
CATS = range(1, 36)
# Not songs: ringtones ("نغمات و رنات") in the /n/ section.
SKIP_CATS = {"n": {8}}.get(SEC, set())

budget = float(sys.argv[1]) if len(sys.argv) > 1 else 300
started = time.time()
_last = 0.0
_refused = 0
requests = 0


class OutOfTime(Exception):
    pass


class Refused(Exception):
    pass


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def fetch(path):
    """A page, politely: one request every PAUSE seconds; backs off on 403/429."""
    global _last, _refused, requests
    if time.time() - started > budget * 60:
        raise OutOfTime()
    url = path if path.startswith("http") else BASE + path
    for attempt in range(4):
        wait = PAUSE - (time.time() - _last)
        if wait > 0:
            time.sleep(wait)
        _last = time.time()
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "ar,en;q=0.8"})
            with urllib.request.urlopen(req, timeout=30) as r:
                requests += 1
                _refused = 0
                return r.read().decode("utf-8", errors="replace")
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            if e.code in (403, 429, 503):
                _refused += 1
                log("refused", e.code, path, "(", _refused, ")")
                if _refused >= 6:
                    raise Refused()
                time.sleep(90 * _refused)
                continue
            time.sleep(5 * (attempt + 1))
        except Exception as e:
            log("error", path, str(e)[:80])
            time.sleep(5 * (attempt + 1))
    return None


def audio_ok(url):
    """The audio server answers with audio (first bytes, the app's headers)."""
    url = urllib.parse.quote(url, safe=":/?&=%#'|,()")
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA, "Referer": BASE + "/", "Range": "bytes=0-15"})
        with urllib.request.urlopen(req, timeout=20) as r:
            head = r.read(16)
            return r.status in (200, 206) and (head[:3] == b"ID3" or (len(head) > 1 and head[0] == 0xFF))
    except Exception:
        return False


def num(href, kind):
    m = re.search(rf"/{SEC}/{kind}/(\d+)", href or "")
    return int(m.group(1)) if m else None


def clean(text):
    return re.sub(r"\s+", " ", text or "").strip()


# ---------------------------------------------------------------- state

def load_state():
    if os.path.exists(STATE):
        return json.load(gzip.open(STATE, "rt", encoding="utf-8"))
    return {"phase": "singers", "singers": {}, "pages": {}, "albums": {}, "hosts": {}, "done": False}


def save_state(st):
    with gzip.open(STATE, "wt", encoding="utf-8") as f:
        json.dump(st, f, ensure_ascii=False, separators=(",", ":"))


# ---------------------------------------------------------------- phases

def phase_singers(st):
    for c in CATS:
        if str(c) in st.get("cats_done", []) or c in SKIP_CATS:
            continue
        html = fetch(f"/{SEC}/cat/{c}.html")
        if html:
            soup = BeautifulSoup(html, "html.parser")
            for a in soup.select(f'a[href*="/{SEC}/singer/"]'):
                sid = num(a["href"], "singer")
                if sid is None:
                    continue
                lines = [x.strip() for x in a.get_text("\n").split("\n") if x.strip() and x.strip() not in ("اغاني", "أغاني")]
                entry = st["singers"].setdefault(str(sid), {"name": lines[-1] if lines else "", "cats": []})
                if c not in entry["cats"]:
                    entry["cats"].append(c)
        st.setdefault("cats_done", []).append(str(c))
    log("singers:", len(st["singers"]))
    st["phase"] = "pages"


def singer_order(st):
    """Singers whose name is also in the catalogue first, then by category count."""
    main = set()
    if os.path.exists("catalog.json.gz"):
        cat = json.load(gzip.open("catalog.json.gz"))
        main = {norm(s[1]) for s in cat["singers"]}
    ids = list(st["singers"])
    return sorted(ids, key=lambda i: (norm(st["singers"][i]["name"]) not in main, -len(st["singers"][i]["cats"]), int(i)))


def norm(s):
    s = re.sub(r"[\u064b-\u0652ـ]", "", s or "")
    for a, b in (("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ى", "ي"), ("ة", "ه")):
        s = s.replace(a, b)
    return re.sub(r"\s+", "", s)


def phase_pages(st):
    order = singer_order(st)
    for n, sid in enumerate(order):
        if sid in st["pages"]:
            continue
        html = fetch(f"/{SEC}/singer/{sid}.html")
        page = {"songs": [], "albums": [], "img": None}
        if html:
            soup = BeautifulSoup(html, "html.parser")
            h1 = soup.find("h1")
            if h1:
                page["name"] = clean(h1.get_text(" "))
            for a in soup.select(f'a[href*="/{SEC}/song/"]'):
                i = num(a["href"], "song")
                if i is None:
                    continue
                li = a.find_parent("li")
                t = clean(li.get_text(" ")) if li else ""
                m = re.search(r"إستماع:\s*([\d,]+)", t)
                page["songs"].append([i, clean(a.get_text(" ")), int(m.group(1).replace(",", "")) if m else 0])
            for a in soup.select(f'a[href*="/{SEC}/album/"]'):
                i = num(a["href"], "album")
                if i is None or any(x[0] == i for x in page["albums"]):
                    continue
                title = clean(a.get_text(" "))
                title = re.sub(r"^(ألبوم|البوم)\s+", "", title)
                m = re.search(r"\s((?:19|20)\d\d)$", title)
                year = int(m.group(1)) if m else None
                if m:
                    title = title[: m.start()].strip()
                title = re.sub(r"\s+0$", "", title)  # /n/ writes a missing year as " 0"
                img = a.find("img")
                page["albums"].append([i, title, year, img.get("src") if img else None])
            for im in soup.find_all("img"):
                src = im.get("src") or ""
                if "/uploads/singers/" in src or "/files/singers/" in src or "/singers/" in src:
                    page["img"] = src
                    break
        st["pages"][sid] = page
        if n % 200 == 0:
            log("pages", len(st["pages"]), "/", len(order), "requests", requests)
            save_state(st)
    st["phase"] = "albums"


def phase_albums(st):
    todo = []
    for sid, page in st["pages"].items():
        for al in page["albums"]:
            todo.append(str(al[0]))
    for n, aid in enumerate(todo):
        if aid in st["albums"]:
            continue
        html = fetch(f"/{SEC}/album/{aid}.html")
        songs = []
        if html:
            soup = BeautifulSoup(html, "html.parser")
            for a in soup.select(f'a[href*="/{SEC}/song/"]'):
                i = num(a["href"], "song")
                if i is not None and i not in songs:
                    songs.append(i)
        st["albums"][aid] = songs
        if n % 300 == 0:
            log("albums", len(st["albums"]), "/", len(todo), "requests", requests)
            save_state(st)
    st["phase"] = "hosts"


def song_audio(song_id):
    html = fetch(f"/{SEC}/song/{song_id}.html")
    if not html:
        return None
    soup = BeautifulSoup(html, "html.parser")
    for tag in soup.find_all(["audio", "source"], src=True):
        return tag["src"]
    for a in soup.find_all("a", href=True):
        if a["href"].lower().endswith(".mp3"):
            return a["href"]
    return None


def phase_hosts(st):
    """One song per singer (their best-known): where is the audio, does it answer?"""
    good_hosts = st.setdefault("good_hosts", {})
    for n, (sid, page) in enumerate(st["pages"].items()):
        if sid in st["hosts"] or not page["songs"]:
            continue
        best = sorted(page["songs"], key=lambda s: -s[2])[:3]
        verdict = {"ok": False, "host": None}
        for song in best:
            url = song_audio(song[0])
            if not url:
                continue
            host = urllib.parse.urlparse(url).netloc
            verdict["host"] = host
            if host in good_hosts and good_hosts[host] >= 5:
                verdict["ok"] = True  # a server that has answered many times
                break
            if audio_ok(url):
                verdict["ok"] = True
                good_hosts[host] = good_hosts.get(host, 0) + 1
                break
        st["hosts"][sid] = verdict
        if n % 200 == 0:
            log("hosts", len(st["hosts"]), "/", len(st["pages"]), "requests", requests)
            save_state(st)
    st["phase"] = "done"
    st["done"] = True


# ---------------------------------------------------------------- output

def write_archive(st):
    """archive.json.gz: singers with their songs and albums (only singers whose audio answers)."""
    song_album = {}
    albums = {}
    for sid, page in st["pages"].items():
        for aid, title, year, img in page["albums"]:
            albums[aid] = [aid, title, year, int(sid), img]
            for song in st["albums"].get(str(aid), []):
                song_album.setdefault(song, aid)
    singers, songs, kept_albums = [], [], set()
    dropped = 0
    for sid, page in st["pages"].items():
        h = st["hosts"].get(sid)
        if h is not None and not h["ok"]:
            dropped += len(page["songs"])
            continue
        name = page.get("name") or st["singers"].get(sid, {}).get("name", "")
        singers.append([int(sid), name, st["singers"].get(sid, {}).get("cats", []), page["img"]])
        for i, title, listens in page["songs"]:
            aid = song_album.get(i)
            year = albums[aid][2] if aid in albums else None
            if aid in albums:
                kept_albums.add(aid)
            songs.append([i, title, int(sid), listens, aid, year])
    out = {
        "v": 1,
        "section": SEC,
        "generated": time.strftime("%Y-%m-%d"),
        "singers": singers,
        "albums": [albums[a] for a in sorted(kept_albums)],
        "songs": songs,
        "dropped_songs": dropped,
        "hosts": st.get("good_hosts", {}),
    }
    with gzip.open(OUT, "wt", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    log("archive:", len(singers), "singers,", len(songs), "songs,", len(out["albums"]), "albums; dropped", dropped)


def main():
    st = load_state()
    phases = {"singers": phase_singers, "pages": phase_pages, "albums": phase_albums, "hosts": phase_hosts}
    try:
        while st["phase"] in phases:
            log("phase", st["phase"])
            phases[st["phase"]](st)
            save_state(st)
    except OutOfTime:
        log("out of time; progress saved")
    except Refused:
        log("the site keeps refusing; progress saved, next run continues")
    save_state(st)
    if st.get("done") or os.environ.get("ARCHIVE_PARTIAL"):
        write_archive(st)
    log("requests this run:", requests, "phase now:", st["phase"])


if __name__ == "__main__":
    main()
