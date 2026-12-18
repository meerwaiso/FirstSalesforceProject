#!/usr/bin/env python3
"""Release-Deploy in einem Durchgang: so wenig Testlaeufe wie moeglich, danach Read-back.

    python3 scripts/release-deploy.py --org Prod-Org \
        --manifest manifest/scrumNNN-phase1-fields.xml --manifest manifest/scrumNNN-phase3-apex-ps.xml

Warum: Der Release von SCRUM-538/539 (18.12.2026) brauchte ueber zwei Stunden fuer
Sekunden an echtem Deploy. Salesforce fuehrt pro Org nur eine Operation zur Zeit aus,
und jede Validierung mit RunRelevantTests zog bei Account-Bezug 938-967 Tests (~35 min).
Validiert wurde in vier Phasen einzeln, auch das code-freie Layout (36 min), das danach
ohnehin mit NoTestRun deployt wurde.

Was das Skript tut:
  1. Fuegt alle --manifest-Dateien zu EINEM package.xml zusammen. Innerhalb eines
     Deploys ordnet Salesforce selbst (Felder vor Layout, Klasse vor Trigger).
  2. Ohne ApexClass/ApexTrigger: direkter Deploy mit NoTestRun (Prod erlaubt das fuer
     Pakete ohne Apex). Sekunden statt einer Validierung.
  3. Mit Apex: EINE Validierung mit den Testklassen des Pakets (RunSpecifiedTests;
     scripts/ci-prod-validate.sh, async, Id-Datei, Abbruch
     bei Zeitende), danach Quick Deploy derselben Job-Id: die Tests laufen nicht noch
     einmal. Scheitert der Quick Deploy, bricht das Skript ab und sagt warum; es startet
     keinen zweiten vollen Testlauf von selbst.
  4. Read-back: Komponentenzahl des Deploys, und fuer jede ApexClass/ApexTrigger der
     Body in der Org (Tooling API) gegen die Datei im Repo.

Exit 0 nur, wenn Deploy UND Read-back stimmen. Eine Org, deren Name "prod" enthaelt,
wird nur von einem Stand deployt, der origin/master entspricht.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

NS = "http://soap.sforce.com/2006/04/metadata"
CODE_TYPES = {"ApexClass", "ApexTrigger"}
ROOT = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip() or "."


def log(msg):
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def sf_json(args, timeout=None):
    """sf ... --json; sf schreibt Warnungen vor das JSON, deshalb ab der ersten '{'."""
    p = subprocess.run(["sf", *args, "--json"], capture_output=True, text=True, timeout=timeout, cwd=ROOT)
    raw = p.stdout + p.stderr
    i = raw.find("{")
    if i < 0:
        raise RuntimeError(f"sf {' '.join(args[:3])}: keine JSON-Antwort\n{raw[-1500:]}")
    d, _ = json.JSONDecoder().raw_decode(raw[i:])
    return d


def merge_manifests(paths):
    types, version = {}, "0"
    for p in paths:
        root = ET.parse(p).getroot()
        for t in root.findall(f"{{{NS}}}types"):
            name = t.find(f"{{{NS}}}name").text.strip()
            types.setdefault(name, set()).update(m.text.strip() for m in t.findall(f"{{{NS}}}members"))
        v = root.find(f"{{{NS}}}version")
        if v is not None and float(v.text) > float(version):
            version = v.text.strip()
    if not types:
        raise SystemExit("Die Manifeste enthalten keine Komponenten.")
    lines = ['<?xml version="1.0" encoding="UTF-8"?>', f'<Package xmlns="{NS}">']
    for name in sorted(types):
        lines.append("    <types>")
        lines += [f"        <members>{m}</members>" for m in sorted(types[name])]
        lines += [f"        <name>{name}</name>", "    </types>"]
    lines += [f"    <version>{version if version != '0' else '62.0'}</version>", "</Package>", ""]
    return types, "\n".join(lines)


def check_master(org):
    if "prod" not in org.lower():
        return
    subprocess.run(["git", "fetch", "-q", "origin", "master"], cwd=ROOT)
    head = subprocess.run(["git", "rev-parse", "HEAD"], capture_output=True, text=True, cwd=ROOT).stdout.strip()
    master = subprocess.run(["git", "rev-parse", "origin/master"], capture_output=True, text=True, cwd=ROOT).stdout.strip()
    dirty = subprocess.run(["git", "status", "--porcelain", "--", "force-app", "manifest"],
                           capture_output=True, text=True, cwd=ROOT).stdout.strip()
    if head != master or dirty:
        raise SystemExit(f"{org}: deployt wird nur von origin/master ohne lokale Aenderungen "
                         f"(HEAD {head[:7]}, origin/master {master[:7]}, geaendert: {bool(dirty)}).")


def deploy_result(d):
    r = d.get("result", d)
    st = r.get("status") or d.get("status")
    det = r.get("details") or {}
    fails = det.get("componentFailures") or []
    if isinstance(fails, dict):
        fails = [fails]
    return st, r, fails


def print_failures(fails, r):
    for f in fails[:30]:
        print(f"   FEHLER {f.get('componentType')} {f.get('fullName')}: {f.get('problem')}")
    tf = ((r.get("details") or {}).get("runTestResult") or {}).get("failures") or []
    if isinstance(tf, dict):
        tf = [tf]
    for f in tf[:30]:
        print(f"   TEST   {f.get('name')}.{f.get('methodName')}: {(f.get('message') or '')[:200]}")
    if r.get("errorMessage"):
        print(f"   {r['errorMessage'][:500]}")


def local_body(kind, name):
    sub, ext = ("classes", "cls") if kind == "ApexClass" else ("triggers", "trigger")
    for base, _, files in os.walk(os.path.join(ROOT, "force-app")):
        if base.endswith(sub) and f"{name}.{ext}" in files:
            return open(os.path.join(base, f"{name}.{ext}"), encoding="utf-8").read()
    return None


def norm(s):
    return re.sub(r"\s+", " ", s.replace("\r\n", "\n")).strip()


def read_back(org, types, expected_total, r):
    ok = True
    deployed = r.get("numberComponentsDeployed")
    total = r.get("numberComponentsTotal")
    log(f"Read-back: {deployed}/{total} Komponenten deployt (Manifest: {expected_total} Member)")
    if deployed is None or total is None or int(deployed) != int(total) or int(total) == 0:
        print("   FEHLER: Komponentenzahl stimmt nicht")
        ok = False
    for kind in sorted(CODE_TYPES & set(types)):
        names = sorted(types[kind])
        for i in range(0, len(names), 50):
            chunk = names[i:i + 50]
            q = f"SELECT Name, Body FROM {kind} WHERE Name IN ({','.join(repr(n) for n in chunk)})"
            d = sf_json(["data", "query", "-t", "-o", org, "-q", q], timeout=300)
            got = {x["Name"]: x.get("Body") or "" for x in (d.get("result") or {}).get("records") or []}
            for n in chunk:
                lb = local_body(kind, n)
                if lb is None:
                    print(f"   FEHLER {kind} {n}: nicht im Repo")
                    ok = False
                elif n not in got:
                    print(f"   FEHLER {kind} {n}: nicht in {org}")
                    ok = False
                elif norm(got[n]) != norm(lb):
                    print(f"   FEHLER {kind} {n}: Body in {org} weicht vom Repo ab")
                    ok = False
        log(f"Read-back {kind}: {len(names)} geprueft")
    return ok


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--org", required=True)
    ap.add_argument("--manifest", action="append", required=True, help="mehrfach angebbar")
    ap.add_argument("--test-level", default="RunSpecifiedTests",
                    help="nur fuer Pakete mit Apex. Standard RunSpecifiedTests mit den Testklassen des Pakets: "
                         "schnell, deckt die 75-%%-Regel je Klasse ab und laesst Quick Deploy zu. RunRelevantTests "
                         "ergab in der Test-Org 0 Tests und damit keinen Quick Deploy; RunLocalTests scheitert in "
                         "Prod am bekannten roten Test aus ci/prod-known-test-failures.txt")
    ap.add_argument("--tests", help="kommagetrennt; Standard: alle @isTest-Klassen im Paket")
    ap.add_argument("--wait", type=int, default=75, help="Minuten je Operation")
    ap.add_argument("--dry-run", action="store_true", help="nur zeigen, was passieren wuerde")
    a = ap.parse_args()

    check_master(a.org)
    types, xml = merge_manifests(a.manifest)
    total = sum(len(v) for v in types.values())
    code = bool(CODE_TYPES & set(types))
    work = tempfile.mkdtemp(prefix="release-deploy-")
    pkg = os.path.join(work, "package.xml")
    open(pkg, "w").write(xml)
    log(f"{len(a.manifest)} Manifest(e) -> 1 Paket, {total} Member, Typen: {', '.join(sorted(types))}")
    log("Weg: " + (f"EINE Validierung ({a.test_level}) + Quick Deploy" if code else "Deploy mit NoTestRun (kein Apex im Paket)"))
    if a.dry_run:
        print(xml)
        return 0
    if code and a.test_level == "RunSpecifiedTests" and not a.tests:
        tc = [n for n in sorted(types.get("ApexClass", ())) if re.search(r"@istest", (local_body("ApexClass", n) or "")[:4000], re.I)]
        if not tc:
            raise SystemExit("Paket mit Apex, aber ohne Testklasse: --tests angeben oder die Testklassen ins Manifest.")
        a.tests = ",".join(tc)
        log(f"Testklassen aus dem Paket: {a.tests}")
    t0 = time.time()

    if not code:
        d = sf_json(["project", "deploy", "start", "--manifest", pkg, "-o", a.org, "--test-level", "NoTestRun",
                     "--wait", str(a.wait)], timeout=a.wait * 60 + 300)
        st, r, fails = deploy_result(d)
        log(f"Deploy {r.get('id')}: {st}")
        if st != "Succeeded":
            print_failures(fails, r)
            return 1
    else:
        out, idf = os.path.join(work, "validate.json"), os.path.join(work, "job-id")
        cmd = ["bash", os.path.join(ROOT, "scripts/ci-prod-validate.sh"), "--org", a.org, "--manifest", pkg,
               "--test-level", a.test_level, "--wait", str(a.wait), "--out", out, "--id-file", idf]
        if a.tests:
            cmd += ["--tests", a.tests]
        log("Validierung gestartet (laeuft hinter anderen Operationen der Org an)")
        rc = subprocess.run(cmd, cwd=ROOT).returncode
        if rc != 0 or not os.path.exists(out):
            log("Validierung ohne Ergebnis (Zeitende oder Abbruch). Nichts deployt.")
            return 1
        st, r, fails = deploy_result(json.load(open(out)))
        job = open(idf).read().strip()
        log(f"Validierung {job}: {st}, Tests {r.get('numberTestsCompleted')}/{r.get('numberTestsTotal')}, "
            f"Fehler {r.get('numberTestErrors')} ({(time.time() - t0) / 60:.0f} min)")
        if st != "Succeeded":
            print_failures(fails, r)
            log("Validierung nicht erfolgreich. Nichts deployt.")
            return 1
        if not r.get("numberTestsTotal"):
            log("Validierung lief ohne Tests: Salesforce laesst dafuer keinen Quick Deploy zu. Nichts deployt.")
            return 1
        d = sf_json(["project", "deploy", "quick", "--job-id", job, "-o", a.org, "--wait", str(a.wait)],
                    timeout=a.wait * 60 + 300)
        st, r2, fails = deploy_result(d)
        if not isinstance(st, str):
            st = d.get("name") or "Fehler"
        log(f"Quick Deploy {job}: {st}")
        if st != "Succeeded":
            print_failures(fails, r2)
            print(f"   {d.get('message') or ''}"[:600])
            log("Quick Deploy abgelehnt. Kein zweiter Testlauf von selbst: Ursache klaeren, dann bewusst entscheiden.")
            return 1
        r = d.get("result", d)
        if r.get("numberComponentsDeployed") is None:  # quick deploy liefert manchmal nur die Id
            r = deploy_result(sf_json(["project", "deploy", "report", "-o", a.org, "-i", job], timeout=600))[1]

    ok = read_back(a.org, types, total, r)
    log(f"{'FERTIG' if ok else 'READ-BACK FEHLGESCHLAGEN'} nach {(time.time() - t0) / 60:.1f} min")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
