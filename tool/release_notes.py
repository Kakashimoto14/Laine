"""Prints human-readable release notes for the in-app updater (max 400 characters).

Order: the "## v<VERSION_NAME>" section of RELEASE_NOTES.md, then the newest feat commit
headline (without its "feat(x):" prefix), then a generic line. CI, fix and chore commit
subjects are never used.
"""
import os
import re
import subprocess

version = os.environ.get("VERSION_NAME", "").strip()


def from_file():
    try:
        text = open("RELEASE_NOTES.md", encoding="utf-8").read()
    except OSError:
        return None
    m = re.search(r"^##\s*v?" + re.escape(version) + r"\b[^\n]*\n(.*?)(?=^##\s|\Z)", text, re.M | re.S)
    if not m:
        return None
    lines = [l.strip() for l in m.group(1).strip().splitlines() if l.strip()]
    items = [re.sub(r"^[-*]\s*", "", l) for l in lines]
    return " · ".join(items) or None


def from_git():
    try:
        out = subprocess.run(["git", "log", "-50", "--format=%s"], capture_output=True, text=True, check=True).stdout
    except Exception:
        return None
    for s in out.splitlines():
        m = re.match(r"^feat(\([^)]*\))?!?:\s*(.+)$", s.strip())
        if m:
            body = m.group(2).strip()
            return body[:1].upper() + body[1:]
    return None


notes = from_file() or from_git() or "Improvements and fixes."
print(notes[:400])
