#!/usr/bin/env python3
"""One-off check of a radio station that stopped playing: DNS, the stream over
IPv4, the station's own site (for its player's stream link) and the Radio
Browser entries. Writes probe/report.txt."""
import json, os, re, socket, ssl, urllib.parse, urllib.request

HOST = os.environ.get("RADIO_HOST", "stream.yaboos.fm")
NAME = os.environ.get("RADIO_NAME", "yaboos")
SITE = os.environ.get("RADIO_SITE", "yaboos.fm")
UA = "MijWiz/2.0 (personal radio list check)"
os.makedirs("probe", exist_ok=True)
out = open("probe/report.txt", "w")
def log(*a):
    s = " ".join(str(x) for x in a); print(s); out.write(s + "\n"); out.flush()

for fam, label in ((socket.AF_INET, "A"), (socket.AF_INET6, "AAAA")):
    try:
        log(label, HOST, sorted({i[4][0] for i in socket.getaddrinfo(HOST, 80, fam)}))
    except Exception as e:
        log(label, HOST, "none:", e)

def try_get(url, verify=True, n=4096):
    ctx = None if verify else ssl._create_unverified_context()
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Icy-MetaData": "0"})
    try:
        with urllib.request.urlopen(req, timeout=15, context=ctx) as r:
            data = r.read(n)
            log("  ", url, r.status, r.headers.get("Content-Type"), "final:", r.geturl(), "bytes:", len(data))
            return data
    except Exception as e:
        log("  ", url, "FAILED:", e)

log("\n# stream")
for u in (f"http://{HOST}/live", f"https://{HOST}/live", f"http://{HOST}:8000/live", f"http://{HOST}/", f"http://{HOST}:8000/"):
    try_get(u)
try_get(f"https://{HOST}/live", verify=False)
# certificate names
try:
    with socket.create_connection((HOST, 443), timeout=10) as s:
        c = ssl._create_unverified_context()
        with c.wrap_socket(s, server_hostname=HOST) as t:
            log("  cert:", t.getpeercert(binary_form=False) or "(unparsed)", t.version())
except Exception as e:
    log("  cert check failed:", e)

log("\n# site")
for u in (f"https://{SITE}/", f"http://{SITE}/", f"https://www.{SITE}/"):
    d = try_get(u, n=400000)
    if d:
        t = d.decode("utf-8", "replace")
        links = sorted(set(re.findall(r"""(?:https?:)?//[^\s"'<>]+?(?:\.mp3|\.aac|\.m3u8?|\.pls|/live|/stream|/;|:\d{4}/[^\s"'<>]*)""", t)))
        log("  stream-like links:", links[:40])
        for m in re.findall(r"""(?:src|data-src|url)\s*[=:]\s*["']([^"']+)["']""", t):
            if any(k in m.lower() for k in ("stream", "live", "radio", "icecast", "zeno", "mp3", "aac")):
                log("  src:", m)
        break

log("\n# Radio Browser")
for base in ("https://de1.api.radio-browser.info", "https://nl1.api.radio-browser.info", "https://at1.api.radio-browser.info"):
    try:
        url = base + "/json/stations/search?" + urllib.parse.urlencode({"name": NAME, "limit": 20})
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        rows = json.loads(urllib.request.urlopen(req, timeout=20).read())
        for r in rows:
            log("  ", r.get("name"), r.get("stationuuid"), r.get("url_resolved"), "ok:", r.get("lastcheckok"),
                "last ok:", r.get("lastcheckoktime"), "changed:", r.get("lastchangetime"), r.get("codec"), r.get("bitrate"))
        break
    except Exception as e:
        log("  ", base, "failed:", e)
