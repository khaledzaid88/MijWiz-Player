#!/usr/bin/env python3
"""Finds each MijWiz radio station's stream in the open Radio Browser directory,
tests that it plays, and writes docs/radio/stations.json (working streams only).
Run weekly by .github/workflows/radio.yml; prints a report of every station."""
import json, re, socket, sys, urllib.parse, urllib.request
from datetime import date

UA = "MijWiz/2.0 (personal radio list check)"
socket.setdefaulttimeout(15)

def get(url, limit=None):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Icy-MetaData": "0"})
    with urllib.request.urlopen(req, timeout=15) as r:
        data = r.read(limit) if limit else r.read()
        return r.status, r.headers.get("Content-Type", ""), data, r.geturl()

def api_base():
    try:
        _, _, data, _ = get("https://all.api.radio-browser.info/json/servers")
        for s in json.loads(data):
            name = s.get("name")
            if name:
                return "https://" + name
    except Exception as e:
        print("servers lookup failed:", e)
    return "https://de1.api.radio-browser.info"

BASE = api_base()

def search(params):
    url = BASE + "/json/stations/search?" + urllib.parse.urlencode(params)
    try:
        return json.loads(get(url)[2])
    except Exception as e:
        print("  search failed", params, e)
        return []

def norm(s):
    s = (s or "").lower()
    s = re.sub("[أإآ]", "ا", s).replace("ة", "ه").replace("ى", "ي")
    return re.sub(r"[\s\-_.]+", "", s)

def plays(url):
    """True if the URL answers with audio (or a playlist that points to audio)."""
    try:
        status, ctype, data, final = get(url, 16384)
    except Exception as e:
        if url.startswith("https://") and "CERTIFICATE" in str(e):
            return plays("http://" + url[8:])
        return False, str(e)[:60]
    ctype = ctype.lower()
    if status != 200:
        return False, f"HTTP {status}"
    if "mpegurl" in ctype or "scpls" in ctype or url.endswith((".m3u", ".pls")):
        text = data.decode("utf-8", "ignore")
        if ".m3u8" in url or "#EXT-X" in text:
            return True, "hls"
        inner = re.findall(r"(https?://\S+)", text)
        return (plays(inner[0]) if inner else (False, "empty playlist"))
    if ctype.startswith("audio/") or "ogg" in ctype or "aac" in ctype or "octet-stream" in ctype:
        return (len(data) > 1024, ctype)
    if data[:3] == b"ID3" or data[:2] in (b"\xff\xfb", b"\xff\xf3", b"\xff\xf2", b"\xff\xf1", b"\xff\xf9"):
        return True, "mpeg bytes"
    return False, ctype or "not audio"

sources = json.load(open("tool/radio_sources.json", encoding="utf-8"))

def orb_stations():
    """Online Radio Box's Palestine pages carry each station's own stream link."""
    found = []
    for page in ["https://onlineradiobox.com/ps/", "https://onlineradiobox.com/ps/?p=1", "https://onlineradiobox.com/ps/?p=2"]:
        try:
            html = get(page)[2].decode("utf-8", "ignore")
        except Exception as e:
            print("ORB page failed", page, e)
            continue
        for tag in re.findall(r"<button[^>]+station_play[^>]*>", html):
            stream = re.search(r'stream="([^"]+)"', tag)
            name = re.search(r'radioName="([^"]+)"', tag)
            if stream and name:
                found.append({"stationuuid": "orb:" + name.group(1), "name": name.group(1), "url_resolved": stream.group(1),
                              "countrycode": "PS", "lastcheckok": 1, "votes": 0, "bitrate": 0, "homepage": "", "favicon": ""})
    print(f"Online Radio Box: {len(found)} stations")
    return found

def tunein(q):
    try:
        data = json.loads(get("https://opml.radiotime.com/Search.ashx?" + urllib.parse.urlencode({"query": q, "render": "json"}))[2])
    except Exception:
        return []
    out = []
    for it in data.get("body", []):
        if it.get("type") != "audio" or it.get("item") != "station":
            continue
        # Only stations that TuneIn places in Palestine.
        try:
            info = json.loads(get("https://opml.radiotime.com/Describe.ashx?" + urllib.parse.urlencode({"id": it.get("guide_id", ""), "render": "json"}))[2])
            loc = " ".join(str((b or {}).get("location", "")) for b in info.get("body", []))
        except Exception:
            loc = ""
        if not re.search(r"Palestin|Ramallah|Jerusalem|Hebron|Nablus|Bethlehem|Gaza|Jenin|Qalqilya|Tulkarm|Jericho|فلسطين|القدس", loc, re.I):
            continue
        try:
            tune = json.loads(get(it["URL"] + ("&" if "?" in it["URL"] else "?") + "render=json")[2])
            urls = [b.get("url") for b in tune.get("body", []) if b.get("url")]
        except Exception:
            urls = []
        for u in urls[:1]:
            out.append({"stationuuid": "tunein:" + it.get("guide_id", u), "name": it.get("text", ""), "url_resolved": u,
                        "countrycode": "PS", "lastcheckok": 1, "votes": 0, "bitrate": int(it.get("bitrate") or 0),
                        "homepage": "", "favicon": it.get("image", ""), "subtext": it.get("subtext", "")})
    return out

def streema_stations():
    """Streema's Palestine station pages play each station from its own address."""
    slugs = []
    for page in ["https://streema.com/radios/country/Palestine", "https://streema.com/radios/country/Palestine?page=2"]:
        try:
            html = get(page)[2].decode("utf-8", "ignore")
        except Exception as e:
            print("Streema page failed", page, e)
            continue
        for m in re.findall(r'href="/radios/([A-Za-z0-9_\-]+)"', html):
            if m not in slugs and not m.startswith(("country", "genre", "Palestine", "Ramallah", "Hebron", "Nablus", "Bethlehem", "Gaza", "Jerusalem", "Jenin", "Qalqilya")):
                slugs.append(m)
    found = []
    for slug in slugs[:60]:
        try:
            html = get("https://streema.com/radios/" + slug)[2].decode("utf-8", "ignore")
        except Exception:
            continue
        title = re.search(r"<title>(.*?)</title>", html, re.S)
        name = (title.group(1) if title else slug).split("|")[0].strip()
        urls = re.findall(r'(https?://[^"\'<>\s]+)', html)
        streams = [u for u in urls if not re.search(r"streema\.com|google|facebook|twitter|cloudfront|\.(png|jpe?g|svg|css|js|webp|gif)(\?|$)", u)
                   and re.search(r"stream|listen|live|radio|:\d{4}|\.mp3|\.aac|\.m3u|\.pls|;", u)]
        for u in dict.fromkeys(streams):
            found.append({"stationuuid": "streema:" + slug + ":" + u, "name": name + " " + slug.replace("_", " "), "url_resolved": u,
                          "countrycode": "PS", "lastcheckok": 1, "votes": 0, "bitrate": 0, "homepage": "", "favicon": ""})
    print(f"Streema: {len(slugs)} station pages, {len(found)} candidate addresses")
    return found

ORB = orb_stations() + streema_stations()
by_country = search({"countrycode": "PS", "hidebroken": "false", "limit": 500})
print(f"Radio Browser {BASE}: {len(by_country)} stations listed for PS\n")

out, report = [], []
for st in sources:
    ccs = st.get("cc", ["PS"])
    cands = {}
    for c in by_country + ORB:
        cands[c["stationuuid"]] = c
    for q in st["q"]:
        if any(ord(ch) < 128 for ch in q):
            for c in tunein(q + " Palestine") + tunein(q):
                cands[c["stationuuid"]] = c
        for c in search({"name": q, "hidebroken": "false", "limit": 50}):
            if (c.get("countrycode") or "").upper() in ccs:
                cands[c["stationuuid"]] = c
    terms = [norm(q) for q in st["q"]]
    must = [norm(m) for m in st.get("must", [])]
    excl = [norm(x) for x in st.get("exclude", [])]
    matches = []
    for c in cands.values():
        n = norm(c.get("name"))
        if not any(t and t in n for t in terms):
            continue
        if must and not all(m in n for m in must):
            continue
        anyw = [norm(a) for a in st.get("any", [])]
        if anyw and not any(a in n for a in anyw):
            continue
        if any(x and x in n for x in excl):
            continue
        matches.append(c)
    matches.sort(key=lambda c: (-(c.get("lastcheckok") or 0), -(c.get("votes") or 0), -(c.get("bitrate") or 0)))
    found = None
    tried = []
    for c in matches[:6]:
        url = c.get("url_resolved") or c.get("url")
        if not url:
            continue
        ok, why = plays(url)
        tried.append(f"{c.get('name')} → {why}")
        if ok:
            found = (c, url)
            break
        # GitHub's machines can't reach some hosts (no IPv6) that phones can:
        # trust the directory's own recent check then.
        if "unreachable" in why and c.get("lastcheckok") and not str(c.get("stationuuid", "")).startswith(("orb:", "tunein:")):
            found = (c, url)
            tried.append("accepted on the directory's check")
            break
    if not found:
        # Not in any directory: try the station's own address on the hosting
        # most Palestinian stations use, and any address noted in the sources.
        guesses = list(st.get("try", [])) + [f"https://rstream.hadara.ps/proxy/{g}/stream" for g in st.get("slugs", [])]
        for g in guesses:
            ok, why = plays(g)
            tried.append(f"{g} → {why}")
            if ok:
                found = ({"name": g, "homepage": "", "favicon": "", "codec": "", "bitrate": 0, "stationuuid": "guess:" + g}, g)
                break
    if found:
        c, url = found
        out.append({
            "id": st["id"], "name": st["name"], "city": st["city"], "freq": st["freq"], "genre": st["genre"],
            "stream": url, "homepage": c.get("homepage") or "", "logo": c.get("favicon") or "",
            "codec": c.get("codec") or "", "bitrate": c.get("bitrate") or 0,
            "directoryName": c.get("name"), "uuid": c.get("stationuuid"),
        })
        report.append(f"OK    {st['id']:<16} {c.get('name')} | {url}")
    else:
        report.append(f"--    {st['id']:<16} {len(matches)} matches; " + "; ".join(tried[:3]))

import os
os.makedirs("docs/radio", exist_ok=True)
print("\n".join(report))
json.dump({"checked": date.today().isoformat(), "stations": out},
          open("docs/radio/stations.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print(f"\n{len(out)} of {len(sources)} stations have a working stream.")
print("\nOther PS stations in the directory (not in our list):")
known = {s["uuid"] for s in out}
for c in by_country + ORB:
    if c["stationuuid"] not in known:
        print(" ", c.get("name"), "|", c.get("url_resolved"), "| ok" if c.get("lastcheckok") else "| down")
