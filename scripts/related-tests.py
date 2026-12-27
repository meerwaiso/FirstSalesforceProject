#!/usr/bin/env python3
"""Test classes related to changed Apex: paths on stdin, comma-separated class names on stdout.

  git diff --name-only origin/master...HEAD -- force-app | scripts/related-tests.py

For each changed class or trigger (changed test classes count for themselves):
  - test classes that name it, or name a trigger that uses it, and
  - from the file's git history: test classes of every ticket (SCRUM-560 -> SCRUM560*Test) and
    those committed together with it. A trigger handler is often named by no test:
    AccountVisitInfoHandler is tested by AccountVisitInfoTest through the trigger.
    A commit with more than MAX_TOGETHER test classes is a bulk change and says nothing.
Exit 1, nothing on stdout, if there is no Apex or one file has no related test. The caller
then keeps the full suite: a guess that finds nothing must not turn into fewer tests.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "force-app/main/default"
MAX_TOGETHER = 20


def main():
    changed = sorted({Path(l.strip()) for l in sys.stdin if re.search(r"\.(cls|trigger)$", l.strip())})
    if not changed:
        print("related-tests: no Apex in the delta", file=sys.stderr)
        return 1
    source = {p.stem: p.read_text(encoding="utf-8") for p in (MAIN / "classes").glob("*.cls")}
    triggers = {p.stem: p.read_text(encoding="utf-8") for p in (MAIN / "triggers").glob("*.trigger")}
    tests = {n: s for n, s in source.items() if re.search(r"@istest\s+(?:\([^)]*\)\s*)?(?:\w+\s+)*class\b", s, re.I)}
    found, missing = set(), []
    for path in changed:
        name = path.stem
        if name in tests:
            found.add(name)
            continue
        names = {name} | {t for t, s in triggers.items() if re.search(rf"\b{name}\b", s)}
        word = re.compile(r"\b(?:" + "|".join(map(re.escape, names)) + r")\b")
        hits = {t for t, s in tests.items() if word.search(s)}
        log = subprocess.run(["git", "-C", str(ROOT), "log", "--full-diff", "--name-only", "--format=%x00%s", "--", str(path)],
                             capture_output=True, text=True, check=True).stdout
        for commit in log.split("\0")[1:]:
            subject, *files = commit.splitlines()
            for number in set(re.findall(r"SCRUM-?(\d+)", subject)):
                hits |= {t for t in tests if re.match(rf"SCRUM{number}(?!\d)", t)}
            together = {Path(f).stem for f in files if f.endswith(".cls")} & set(tests)
            if len(together) <= MAX_TOGETHER:
                hits |= together
        print(f"related-tests: {name}: {len(hits)}", file=sys.stderr)
        found |= hits
        if not hits:
            missing.append(name)
    if missing:
        print(f"related-tests: no related test for {', '.join(missing)}", file=sys.stderr)
        return 1
    print(",".join(sorted(found)))
    return 0


sys.exit(main())
