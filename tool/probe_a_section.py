"""Probe the site's second section (/a/...): do its songs play, how are its
pages built, how big is it, and how much of it is already in the catalogue?

Writes probe/report.json and probe/report.txt (pushed to the ci-probe branch).
"""
import gzip
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict

from bs4 import BeautifulSoup

BASE = "https://www.albumaty.com"
UA = ("Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36")
PAUSE = 1.3
_refused = 0
_last = 0.0
out = []
report = {}


def say(*a):
    line = " ".join(str(x) for x in a)
    print(line, flush=True)
    out.append(line)


def fetch(path):
    global _last, _refused
    url = path if path.startswith("http") else BASE + path
    wait = PAUSE - (time.time() - _last)
    if wait > 0:
        time.sleep(wait)
    _last = time.time()
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "ar,en;q=0.8"})
        with urllib.request.urlopen(req, timeout=30) as r:
            _refused = 0
            return r.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as e:
        if e.code == 403:
            # Refused (Cloudflare): wait, and stop the whole probe if it keeps refusing.
            _refused += 1
            if _refused >= 3:
                say("site keeps refusing (403): stopping here")
                os.makedirs("probe", exist_ok=True)
                json.dump(report, open("probe/report.json", "w"), ensure_ascii=False, indent=1)
                open("probe/report.txt", "w").write("\n".join(out))
                sys.exit(0)
            time.sleep(60)
            return fetch(path)
        return None if e.code == 404 else f"HTTP {e.code}"
    except Exception as e:
        return f"ERR {e}"
    finally:
        pass


def audio_check(url, referer=True):
    """Like the app: first bytes with the app's headers (spaces encoded)."""
    url = urllib.parse.quote(url, safe=":/?&=%#'|,()")
    h = {"User-Agent": UA, "Range": "bytes=0-15"}
    if referer:
        h["Referer"] = BASE + "/"
    try:
        req = urllib.request.Request(url, headers=h)
        with urllib.request.urlopen(req, timeout=20) as r:
            head = r.read(16)
            return {
                "status": r.status,
                "type": r.headers.get("Content-Type"),
                "range": r.headers.get("Content-Range"),
                "mp3": head[:3] == b"ID3" or (len(head) > 1 and head[0] == 0xFF and (head[1] & 0xE0) == 0xE0),
            }
    except urllib.error.HTTPError as e:
        return {"status": e.code}
    except Exception as e:
        return {"error": str(e)[:120]}


def ids(soup, kind):
    found = []
    for a in soup.select(f'a[href*="/{kind}/"]'):
        m = re.search(rf"/{kind}/(\d+)", a.get("href", ""))
        if m:
            found.append((int(m.group(1)), a.get_text(" ", strip=True), a.get("href")))
    return found


def song_audio(song_path):
    html = fetch(song_path)
    if not html or html.startswith(("HTTP", "ERR")):
        return {"page": html}
    soup = BeautifulSoup(html, "html.parser")
    links = sorted({a.get("href") for a in soup.find_all("a", href=True) if a["href"].lower().endswith(".mp3")})
    srcs = sorted({s.get("src") for s in soup.find_all(["audio", "source"], src=True)})
    title = soup.find("h1")
    res = {"title": title.get_text(" ", strip=True)[:80] if title else None, "mp3_links": links[:3], "audio_src": srcs[:3]}
    url = (links or srcs or [None])[0]
    if url:
        if url.startswith("/"):
            url = BASE + url
        res["check"] = audio_check(url)
        if res["check"].get("status") not in (200, 206):
            res["check_no_referer"] = audio_check(url, referer=False)
    return res


# 0c) Sections: which path sections exist on the site (sitemaps + one-letter prefixes).
if os.environ.get("PROBE_MODE") == "sections":
    from collections import Counter
    pat = re.compile(r"albumaty\.com/((?:[a-z0-9_-]+/)*?)(song|singer|album|cat)/(\d+)")
    other = Counter()
    for sm in ["/sitemap_%d.xml" % i for i in range(7)] + ["/rss.php", "/rssart.php"]:
        x = fetch(sm) or ""
        c = Counter()
        lo, hi = {}, {}
        for m in pat.finditer(x):
            k = (m.group(1) or "/") + m.group(2)
            c[k] += 1
            v = int(m.group(3))
            lo[k] = min(lo.get(k, v), v); hi[k] = max(hi.get(k, v), v)
        for m in re.finditer(r"<loc>https?://[^/]+(/[^<]*)</loc>", x):
            if not pat.search("albumaty.com" + m.group(1)):
                other[re.sub(r"\d+", "N", m.group(1))[:60]] += 1
        say(sm, len(x), {k: (c[k], lo[k], hi[k]) for k in c})
    say("other sitemap paths:", other.most_common(15))
    say("\n== one-letter sections: /X/song/1.html and /X/singer/1.html")
    for L in "abcdefghijklmnopqrstuvwxyz":
        res = []
        for kind in ("song", "singer"):
            h = fetch(f"/{L}/{kind}/1.html")
            if h is None:
                res.append(f"{kind}:404")
            elif h.startswith(("HTTP", "ERR")):
                res.append(f"{kind}:{h[:20]}")
            else:
                t = BeautifulSoup(h, "html.parser").find("title")
                res.append(f"{kind}:200 «{(t.get_text(' ', strip=True) if t else '')[:50]}»")
        say(L, " | ".join(res))
    h = fetch("/nghmat") or ""
    sp = BeautifulSoup(h, "html.parser")
    pref = Counter(re.sub(r"\d+", "N", a["href"].split("albumaty.com")[-1])[:30] for a in sp.find_all("a", href=True))
    say("/nghmat:", (sp.find("title").get_text(" ", strip=True) if sp.find("title") else None), pref.most_common(12))
    for sec in ["/n/", "/a/"]:
        h = fetch(sec) or ""
        sp = BeautifulSoup(h, "html.parser")
        say(sec, "title:", sp.find("title").get_text(" ", strip=True) if sp.find("title") else None, "len", len(h))
    os.makedirs("probe", exist_ok=True)
    open("probe/report.txt", "w").write("\n".join(out))
    sys.exit(0)

# 0b) Dump: raw HTML of a few pages, to write the archive reader against.
if os.environ.get("PROBE_MODE") == "dump":
    os.makedirs("probe", exist_ok=True)
    pages = [("singer-683", "/a/singer/683.html"), ("album-175", "/a/album/175.html"),
             ("song-3012", "/a/song/3012.html"), ("cat-2", "/a/cat/2.html"), ("cat-2-p2", None)]
    if os.environ.get("PROBE_SECTION") == "n":
        pages = [("n-singer-6105", "/n/singer/6105.html"), ("n-song-20169", "/n/song/20169.html"),
                 ("n-cat-11", "/n/cat/11.html"), ("n-nghmat", "/nghmat"), ("n-album", "ALBUM"), ("n-cat-11-p2", "PAGE2")]
    for name, path in pages:
        if path == "ALBUM":
            sp = BeautifulSoup(open("probe/n-singer-6105.html").read(), "html.parser")
            al = [a["href"] for a in sp.find_all("a", href=True) if "/n/album/" in a["href"]]
            say("n album links on the singer page:", al[:5])
            if not al:
                sp = BeautifulSoup(open("probe/n-cat-11.html").read(), "html.parser")
                singers = [a["href"] for a in sp.find_all("a", href=True) if "/n/singer/" in a["href"]]
                say("n singers in cat 11:", len(singers), singers[:3])
                continue
            path = al[0]
        if path == "PAGE2":
            sp = BeautifulSoup(open("probe/n-cat-11.html").read(), "html.parser")
            nxt = [a["href"] for a in sp.find_all("a", href=True) if re.search(r"/n/cat/11[^0-9]", a["href"] + " ") and a["href"].rstrip("/") not in ("/n/cat/11.html", BASE + "/n/cat/11.html")]
            say("n cat 11 page links:", nxt[:10])
            if not nxt:
                continue
            path = nxt[0]
        if path is None:
            soup = BeautifulSoup(open("probe/cat-2.html").read(), "html.parser")
            nxt = [a["href"] for a in soup.select('a[href*="/a/cat/2"]') if a["href"].rstrip("/") not in ("/a/cat/2.html",)]
            say("cat-2 page links:", nxt[:10])
            if not nxt:
                continue
            path = nxt[-1]
        h = fetch(path)
        if name.startswith("n-song"):
            sp = BeautifulSoup(h or "", "html.parser")
            src = [t.get("src") for t in sp.find_all(["audio", "source"], src=True)]
            say("n song audio:", src[:2], [audio_check(x) for x in src[:1]])
        open(f"probe/{name}.html", "w").write(h or "")
        say(name, path, len(h or ""))
    open("probe/report.txt", "w").write("\n".join(out))
    sys.exit(0)

# 0) Health: a few requests only, with the reply headers (who answers, blocked?)
if os.environ.get("PROBE_MODE") == "health":
    for path in ["/", "/singer/158.html", "/a/singer/683.html"]:
        url = BASE + path
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "ar,en;q=0.8"})
            with urllib.request.urlopen(req, timeout=30) as r:
                say(path, r.status, dict(r.headers)["Server"] if "Server" in r.headers else "", len(r.read()))
        except urllib.error.HTTPError as e:
            body = e.read()[:300].decode("utf-8", "replace")
            say(path, e.code, {k: v for k, v in e.headers.items() if k.lower() in ("server", "cf-ray", "cf-mitigated", "retry-after", "x-powered-by")}, body.replace("\n", " ")[:200])
        time.sleep(3)
    os.makedirs("probe", exist_ok=True)
    open("probe/report.txt", "w").write("\n".join(out))
    sys.exit(0)

# 1) Mustafa Amar in both sections ------------------------------------------
say("== Mustafa Amar: /a/singer/683 vs /singer/158")
a_html = fetch("/a/singer/683.html")
a_soup = BeautifulSoup(a_html, "html.parser")
a_songs = ids(a_soup, "song")
a_albums = ids(a_soup, "album")
say("/a/ singer page:", len({i for i, _, _ in a_songs}), "song links,", len({i for i, _, _ in a_albums}), "album links")
say("sample song hrefs:", [h for _, _, h in a_songs[:3]])
say("sample album hrefs:", [h for _, _, h in a_albums[:3]])
m_soup = BeautifulSoup(fetch("/singer/158.html"), "html.parser")
m_titles = {t for _, t, _ in ids(m_soup, "song")}
a_titles = {t for _, t, _ in a_songs}
norm = lambda s: re.sub(r"[\s\u064b-\u0652ـ]+", "", s.replace("أ", "ا").replace("إ", "ا").replace("آ", "ا").replace("ى", "ي").replace("ة", "ه"))
mn = {norm(t) for t in m_titles}
both = [t for t in a_titles if norm(t) in mn]
say("titles in both sections:", len(both), "of", len(a_titles), "→", both[:8])

# 2) Do /a/ songs play? -------------------------------------------------------
say("\n== Audio of /a/ songs (Mustafa Amar, spread over his albums)")
random.seed(7)
sample = random.sample(sorted({(i, h) for i, _, h in a_songs}), min(12, len(a_songs)))
results = []
for i, h in sample:
    r = song_audio(h if h.startswith("/") or h.startswith("http") else "/" + h)
    results.append({"id": i, **r})
    say(i, json.dumps(r, ensure_ascii=False))
report["amar_audio"] = results

say("\n== Audio of /a/ songs across the whole id range")
spread = []
for i in [1, 900, 5000, 12000, 20000, 30000, 50000, 60000, 70000, 75000, 230000, 232500]:
    r = song_audio(f"/a/song/{i}.html")
    spread.append({"id": i, **r})
    say(i, json.dumps(r, ensure_ascii=False))
report["spread_audio"] = spread

# 3) Album page structure -----------------------------------------------------
say("\n== /a/ album pages")
say("album links on the singer page:", sorted({h for _, _, h in a_albums})[:30])
for test in ["/a/album/175.html", "/a/album/6543.html"]:
    h = fetch(test)
    if h and not h.startswith(("HTTP", "ERR")):
        sp = BeautifulSoup(h, "html.parser")
        say(test, "songs:", len({i for i, _, _ in ids(sp, "song")}), "h1:", sp.find("h1").get_text(" ", strip=True) if sp.find("h1") else None)
        say("  text:", re.sub(r"\s+", " ", sp.get_text(" ", strip=True))[300:700])
    else:
        say(test, h)
al_id, _, al_href = a_albums[0]
al = BeautifulSoup(fetch(al_href if al_href.startswith(("/", "http")) else "/" + al_href), "html.parser")
say("album", al_id, "songs:", len({i for i, _, _ in ids(al, "song")}), "h1:", (al.find("h1").get_text(" ", strip=True) if al.find("h1") else None))
say("text sample:", al.get_text(" ", strip=True)[:300])

# 4) Size: singers listed in /a/ categories ---------------------------------
say("\n== /a/ categories: singers per category (with pages)")
singers = {}
per_cat = {}
for c in range(1, 36):
    seen = set()
    page = f"/a/cat/{c}.html"
    pages = [page]
    done = set()
    while pages and len(done) < 40:
        p = pages.pop(0)
        if p in done:
            continue
        done.add(p)
        html = fetch(p)
        if not html or html.startswith(("HTTP", "ERR")):
            break
        s = BeautifulSoup(html, "html.parser")
        for i, t, _ in ids(s, "singer"):
            if "/a/singer/" in _ or True:
                pass
        for a in s.select('a[href*="/a/singer/"]'):
            m = re.search(r"/a/singer/(\d+)", a["href"])
            if m:
                sid = int(m.group(1))
                seen.add(sid)
                name = [x.strip() for x in a.get_text("\n").split("\n") if x.strip() and x.strip() != "اغاني"]
                singers.setdefault(sid, name[-1] if name else "")
        for a in s.select(f'a[href*="/a/cat/{c}"]'):
            href = a["href"]
            if href not in done and re.search(rf"/a/cat/{c}[^0-9]", href + " ") and href != page:
                pages.append(href if href.startswith(("/", "http")) else "/" + href)
    per_cat[c] = (len(seen), len(done))
    say("cat", c, "singers", len(seen), "pages read", len(done))
say("distinct /a/ singers in categories:", len(singers))
report["a_singers"] = len(singers)

# 5) Overlap with the catalogue by singer name --------------------------------
cat = json.load(gzip.open("catalog.json.gz"))
main_names = {norm(s[1]): s for s in cat["singers"]}
named = [(sid, name) for sid, name in singers.items() if name]
in_main = [n for _, n in named if norm(n) in main_names]
say("/a/ singers whose name is in the catalogue:", len(in_main), "of", len(named))
report["a_singers_in_main"] = len(in_main)

# 6) A few /a/ singer pages: song counts, to estimate the total --------------
say("\n== Song counts on 25 random /a/ singer pages")
counts = []
for sid in random.sample(sorted(singers), min(40, len(singers))):
    s = BeautifulSoup(fetch(f"/a/singer/{sid}.html") or "", "html.parser")
    n = len({i for i, _, _ in ids(s, "song")})
    counts.append(n)
    say(sid, singers[sid], n)
if counts:
    avg = sum(counts) / len(counts)
    say(f"average {avg:.1f} songs per singer → about {int(avg * len(singers))} songs over {len(singers)} singers")
    report["estimate_songs"] = int(avg * len(singers))

os.makedirs("probe", exist_ok=True)
json.dump(report, open("probe/report.json", "w"), ensure_ascii=False, indent=1)
open("probe/report.txt", "w").write("\n".join(out))
