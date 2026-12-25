#!/usr/bin/env python3
"""untested-class-gate.py — finds new Apex classes that no test can reach.

A new class that no other class and no trigger mentions is run by no test, and the Apex gate then
fails with "Test coverage of selected Apex Class is 0%" after about five minutes (SCRUM-564,
25.12.2026: a scheduler, two CI runs). Typical cases: schedulers, controllers used only by a
Lightning component, batches started by hand. Org-free, well under a second.

  scripts/untested-class-gate.py --base origin/master [--head HEAD]

It only proves "certainly untested". A class that is mentioned can still lack coverage.
"""
import argparse
import re
import subprocess
import sys

NOISE = re.compile(r"/\*.*?\*/|//[^\n]*|'(?:\\.|[^'\\\n])*'", re.S)
NO_CODE = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s*)*(?:(?:public|global|private|virtual|abstract|with|without|inherited|sharing)\s+)*(?:interface|enum)\b", re.I)
IS_TEST = re.compile(r"@\s*istest\b", re.I)


def git(*args, stdin=None):
    p = subprocess.run(["git", *args], capture_output=True, input=stdin)
    if p.returncode:
        sys.exit(f"untested-class-gate: git {args[0]} failed: {p.stderr.decode()[:300]}")
    return p.stdout


def sources(head):
    """path -> source without comments and strings, for all classes and triggers of the commit."""
    paths = [p for p in git("ls-tree", "-r", "--name-only", head).decode().splitlines() if re.search(r"\.(cls|trigger)$", p)]
    raw = git("cat-file", "--batch", stdin="".join(f"{head}:{p}\n" for p in paths).encode())
    out, i = {}, 0
    for p in paths:
        nl = raw.index(b"\n", i)
        size = int(raw[i:nl].split()[-1])
        out[p] = raw[nl + 1:nl + 1 + size].decode("utf-8", "replace")
        i = nl + 1 + size + 1
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", default="origin/master")
    ap.add_argument("--head", default="HEAD")
    a = ap.parse_args()
    new = [p for p in git("diff", "--name-only", "--diff-filter=A", f"{a.base}...{a.head}").decode().splitlines() if p.endswith(".cls")]
    if not new:
        print("untested-class-gate: no new class")
        return 0
    raw = sources(a.head)
    code = {p: NOISE.sub(" ", s) for p, s in raw.items()}
    bad = []
    for p in new:
        if IS_TEST.search(code[p]) or NO_CODE.search(code[p]):
            continue
        name = p.rsplit("/", 1)[-1][:-4]
        pat = re.compile(r"\b" + re.escape(name) + r"\b", re.I)
        # Strings count for the search: Type.forName('X') reaches a class too.
        if not any(q != p and pat.search(re.sub(r"/\*.*?\*/|//[^\n]*", " ", raw[q], flags=re.S)) for q in code):
            bad.append(name)
    if bad:
        print("untested-class-gate RED — no class and no trigger uses: " + ", ".join(bad))
        print("  CI will fail with 0% coverage. Add a test that calls each one, for a scheduler:")
        print("  Test.startTest(); new MyScheduler().execute(null); Test.stopTest(); plus an assert on the effect.")
        return 1
    print(f"untested-class-gate: ok, {len(new)} new class file(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
