#!/usr/bin/env python3
"""Prints the GitHub release notes for one version from docs/whats-new/versions.json.

Fails if the version has no notes, so every update ships with its «ما الجديد؟».
"""
import json
import sys

PAGE = "https://khaledzaid88.github.io/MijWiz-Player/whats-new/"

version = sys.argv[1]
with open("docs/whats-new/versions.json", encoding="utf-8") as f:
    entries = json.load(f)
entry = next((e for e in entries if e.get("version") == version), None)
if not entry or not entry.get("items"):
    sys.exit(f"::error::docs/whats-new/versions.json has no notes for version {version}")

lines = [f"**MijWiz {version}**" + (f" — {entry['title']}" if entry.get("title") else ""), ""]
lines += [f"- {item}" for item in entry["items"]]
lines += ["", f"[ما الجديد؟]({PAGE}#v{version})", "", "افتح هذه الصفحة على هاتفك واضغط على ملف MijWiz.apk للتثبيت."]
print("\n".join(lines))
