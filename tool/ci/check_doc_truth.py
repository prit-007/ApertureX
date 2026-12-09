#!/usr/bin/env python3
"""Verify docs/PARITY.md and docs/IMPLEMENTATION_PLAN.md have no stale Part II claims."""

from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
FORBIDDEN = ("Partial — none", "Not started — none")

errors = []
for rel in ("docs/PARITY.md", "docs/IMPLEMENTATION_PLAN.md"):
    path = ROOT / rel
    if not path.exists():
        continue
    text = path.read_text(encoding="utf-8")
    for needle in FORBIDDEN:
        if needle in text:
            errors.append(f"{rel}: found stale claim {needle!r}")

if errors:
    for err in errors:
        print(f"ERROR: {err}", file=sys.stderr)
    sys.exit(1)

print("Doc truth check passed.")
