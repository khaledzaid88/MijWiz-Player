"""Merges the archive section (archive.json.gz, from build_archive.py) into the
weekly catalogue (catalog.json.gz) → catalog2.json.gz, which MijWiz 3.1+ reads.

Archive ids get ARCHIVE added (1,000,000), so they never clash with the main
section's; the app reads their pages under /a/. A singer in both sections is
one singer (the main section's id); the row gets the archive id as row[4].
A song the singer already has in the main section (same title) is left out.

Rows:
  singers [id, name, cats, image, archiveTwinId?]   archive cats are "a<cat>"
  albums  [id, title, year, singerId, image?]
  songs   [id, title, singerId, durationSec_or_0, listens_or_0, year?]
"""
import gzip
import json
import re
import sys

ARCHIVE = 1_000_000


def norm(s):
    s = re.sub(r"[\u064b-\u0652ـ]", "", s or "")
    for a, b in (("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ى", "ي"), ("ة", "ه")):
        s = s.replace(a, b)
    return re.sub(r"[^\w]", "", s)


OFFSETS = {"a": 1_000_000, "n": 2_000_000}
TWIN_COL = {"a": 4, "n": 5}


def merge(cat, arc, sec, by_name):
    """One section into the catalogue. by_name: normalised name -> singer row."""
    off = OFFSETS[sec]
    col = TWIN_COL[sec]
    singer_map = {}
    new_singers = 0
    for sid, name, cats, img in arc["singers"]:
        twin = by_name.get(norm(name))
        tags = [f"{sec}{c}" for c in cats]
        if twin is not None:
            singer_map[sid] = twin[0]
            while len(twin) <= col:
                twin.append(None)
            if twin[0] != off + sid and twin[col] is None:
                twin[col] = off + sid
            twin[2] = list(twin[2]) + [c for c in tags if c not in twin[2]]
            if not twin[3] and img:
                twin[3] = img
        else:
            row = [off + sid, name, tags, img]
            cat["singers"].append(row)
            by_name[norm(name)] = row
            singer_map[sid] = off + sid
            new_singers += 1
    for aid, title, year, sid, img in arc["albums"]:
        title = re.sub(r"\s+0$", "", title)  # /n/ writes a missing year as " 0"
        if sid in singer_map:
            cat["albums"].append([off + aid, title, year, singer_map[sid], img])
    have = {(row[2], norm(row[1].split(" - ")[0])) for row in cat["songs"]}
    added = skipped = 0
    for song_id, title, sid, listens, aid, year in arc["songs"]:
        if sid not in singer_map:
            continue
        owner = singer_map[sid]
        key = (owner, norm(title.split(" - ")[0]))
        if key in have:
            skipped += 1
            continue
        have.add(key)
        row = [off + song_id, title, owner, 0, listens or 0]
        if year:
            row.append(year)
        cat["songs"].append(row)
        added += 1
    joined = sum(1 for v in singer_map.values() if v < off)
    print(f"/{sec}/: {added} songs added, {skipped} already there; {joined} singers joined, {new_singers} new", flush=True)
    return {"generated": arc.get("generated"), "songs": added, "dropped": arc.get("dropped_songs", 0)}


def main(cat_path="catalog.json.gz", out_path="catalog2.json.gz", *archives):
    """archives: "a=archive.json.gz", "n=archive-n.json.gz" (in that order)."""
    cat = json.load(gzip.open(cat_path))
    by_name = {}
    for row in cat["singers"]:
        by_name.setdefault(norm(row[1]), row)
    info = {}
    for spec in archives or ("a=archive.json.gz",):
        sec, path = spec.split("=", 1)
        info[sec] = merge(cat, json.load(gzip.open(path)), sec, by_name)
    cat["archive"] = info.get("a", {})
    cat["sections"] = info
    for a in cat["albums"]:  # the site writes a missing year as " 0" ("علموك 0")
        if isinstance(a[1], str):
            a[1] = re.sub(r"\s+0$", "", a[1])
    raw = json.dumps(cat, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    with gzip.open(out_path, "wb", compresslevel=9) as f:
        f.write(raw)
    print(f"total songs {len(cat['songs'])}, singers {len(cat['singers'])}", flush=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    # Old form: catalog archive out
    if len(args) == 3 and not any("=" in a for a in args):
        main(args[0], args[2], f"a={args[1]}")
    else:
        main(*args)
