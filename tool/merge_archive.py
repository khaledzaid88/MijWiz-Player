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


def main(cat_path="catalog.json.gz", arc_path="archive.json.gz", out_path="catalog2.json.gz"):
    cat = json.load(gzip.open(cat_path))
    arc = json.load(gzip.open(arc_path))

    main_by_name = {}
    for row in cat["singers"]:
        main_by_name.setdefault(norm(row[1]), row)

    # Singers: merged by name, or new.
    singer_map = {}  # archive singer id -> catalogue singer id
    new_singers = 0
    for sid, name, cats, img in arc["singers"]:
        twin = main_by_name.get(norm(name))
        acats = [f"a{c}" for c in cats]
        if twin is not None:
            singer_map[sid] = twin[0]
            while len(twin) < 4:
                twin.append(None)
            if len(twin) == 4:
                twin.append(ARCHIVE + sid)
            twin[2] = list(twin[2]) + [c for c in acats if c not in twin[2]]
            if not twin[3] and img:
                twin[3] = img
        else:
            singer_map[sid] = ARCHIVE + sid
            cat["singers"].append([ARCHIVE + sid, name, acats, img])
            new_singers += 1

    # Albums.
    for aid, title, year, sid, img in arc["albums"]:
        if sid in singer_map:
            cat["albums"].append([ARCHIVE + aid, title, year, singer_map[sid], img])

    # Songs: skip what the singer already has in the main section.
    have = {(row[2], norm(row[1].split(" - ")[0])) for row in cat["songs"]}
    added = skipped = 0
    for sid_song, title, sid, listens, aid, year in arc["songs"]:
        if sid not in singer_map:
            continue
        owner = singer_map[sid]
        key = (owner, norm(title.split(" - ")[0]))
        if key in have:
            skipped += 1
            continue
        have.add(key)
        row = [ARCHIVE + sid_song, title, owner, 0, listens or 0]
        if year:
            row.append(year)
        cat["songs"].append(row)
        added += 1

    cat["archive"] = {"generated": arc.get("generated"), "songs": added, "dropped": arc.get("dropped_songs", 0)}
    raw = json.dumps(cat, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    with gzip.open(out_path, "wb", compresslevel=9) as f:
        f.write(raw)
    merged = sum(1 for v in singer_map.values() if v < ARCHIVE)
    print(f"archive merged: {added} songs added, {skipped} already in the main section; "
          f"{merged} singers joined, {new_singers} new; total songs {len(cat['songs'])}", flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
