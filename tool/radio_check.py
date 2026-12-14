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
by_country = search({"countrycode": "PS", "hidebroken": "false", "limit": 500})
print(f"Radio Browser {BASE}: {len(by_country)} stations listed for PS\n")

out, report = [], []
for st in sources:
    ccs = st.get("cc", ["PS"])
    cands = {}
    for c in by_country:
        cands[c["stationuuid"]] = c
    for q in st["q"]:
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
for c in by_country:
    if c["stationuuid"] not in known:
        print(" ", c.get("name"), "|", c.get("url_resolved"), "| ok" if c.get("lastcheckok") else "| down")
