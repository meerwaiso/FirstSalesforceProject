#!/usr/bin/env bash
# apex-gate.sh — the Apex gate: this branch's code, compiled, covered AND run for real.
#
#   scripts/apex-gate.sh --base origin/master --tests SCRUM483FooTest,SCRUM483BarTest
#   scripts/apex-gate.sh --base origin/master                 # no ticket tests -> RunLocalTests; if only
#                                                             # code changed, stage 1 takes related-tests.py
#   scripts/apex-gate.sh                                      # no base: whole force-app, RunLocalTests
#   scripts/apex-gate.sh --base origin/master --validate-only # presentation metadata only:
#                                                             # stage 1 with NoTestRun, no stage 2/3
#
# Three stages, each answers a question the others cannot:
#
#   1 VALIDATE  the branch's force-app/ delta, check-only, with the tests. Compiles the
#               branch's code and applies the Prod rule: every Apex class/trigger in the
#               delta needs 75 % coverage. Nothing is saved in the org.
#   2 IN SYNC   does Test-Org hold exactly the branch's Apex (Body compare per class and
#               trigger in the delta)? If not, stage 3 would test other code.
#   3 RUN       `sf apex run test` in Test-Org — the runtime verdict.
#
# Why all three (measured on SCRUM-483 head 02e44d6, 28.11.2026, identical code in the org):
#   stage 1 alone said 9/9 passed — tests that run inside a deploy do not raise
#   MIXED_DML_OPERATION the way a normal run does; stage 3 failed 8 of 9 with exactly that.
#   Stage 3 alone ran stale code for three rework rounds (27.11.), because nobody had
#   deployed the reworked classes; stage 2 now refuses that run instead of trusting it.
#   Stage 1 found what neither had shown: a class at 50.6 % coverage, which Prod refuses.
#
# Agents: run exactly this before a handoff, after deploying your branch to Test-Org.
# Exit code: 0 only when every stage that ran is green. Verdict JSON: --out (stage 1).
set -uo pipefail

BASE="" ORG="Test-Org" TESTS="" VALIDATE_ONLY=0 OUT="apex-gate.json" WAIT=30 RESULTS="apex-test-results"
while [ $# -gt 0 ]; do
  case "$1" in
    --base)    BASE="${2:?}"; shift 2 ;;
    --org)     ORG="${2:?}"; shift 2 ;;
    --tests)   TESTS="${2:-}"; shift 2 ;;
    --out)     OUT="${2:?}"; shift 2 ;;
    --results) RESULTS="${2:?}"; shift 2 ;;
    --wait)    WAIT="${2:?}"; shift 2 ;;
    --validate-only) VALIDATE_ONLY=1; shift ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
FAILED=()
FILES=()
TARGET=()
if [ -n "$BASE" ]; then
  # Added, modified, renamed — a deletion cannot be validated as source.
  mapfile -t FILES < <(git diff --name-only --diff-filter=AMR "$BASE...HEAD" -- force-app)
  if [ "${#FILES[@]}" -eq 0 ]; then
    echo "apex-gate: nothing under force-app/ changed against $BASE — nothing to test."
    exit 0
  fi
  ARGS=()
  for f in "${FILES[@]}"; do ARGS+=(--source-dir "$f"); done
  sf project generate manifest "${ARGS[@]}" --output-dir "$DIR" --name package.xml >/dev/null 2>"$DIR/gen.err" \
    || { echo "apex-gate: could not build the delta manifest:" >&2; cat "$DIR/gen.err" >&2; exit 1; }
  TARGET=(--manifest "$DIR/package.xml")
  echo "apex-gate: ${#FILES[@]} changed file(s) under force-app/ -> $(grep -c '<members>' "$DIR/package.xml") component(s)"
else
  TARGET=(--source-dir force-app)
  echo "apex-gate: no base given — validating the whole force-app/"
fi

if [ "$VALIDATE_ONLY" = 1 ]; then
  if printf '%s\n' "${FILES[@]}" | grep -qE '\.(cls|trigger)$'; then
    echo "apex-gate: --validate-only refused — the delta contains Apex" >&2; exit 2
  fi
  VLEVEL=(--test-level NoTestRun)
  echo "apex-gate: --validate-only — check-only validate with NoTestRun, no test stages"
elif [ -n "$TESTS" ]; then
  VLEVEL=(--test-level RunSpecifiedTests --tests "$TESTS")
  RLEVEL=(--test-level RunSpecifiedTests)
  IFS=',' read -r -a TLIST <<<"$TESTS"
  for t in "${TLIST[@]}"; do RLEVEL+=(--class-names "$t"); done
  echo "apex-gate: tests $TESTS"
else
  VLEVEL=(--test-level RunLocalTests)
  RLEVEL=(--test-level RunLocalTests)
  echo "apex-gate: no ticket tests named — RunLocalTests"
  # A validation runs its tests one after the other: the full suite does not fit into the
  # wait budget (SCRUM-570, 27.12.2026: 966 of 1326 after 30 min, no failure, cancelled;
  # no full validation had finished since 20.12.). Stage 3 runs the same suite in parallel,
  # in minutes. So stage 1 takes the tests related to the changed Apex, which is what the
  # coverage rule needs, and stage 3 still runs every test. Only when the delta is code
  # alone: stage 2 proves the org holds that code, but not fields or rules of the branch.
  if [ "${#FILES[@]}" -gt 0 ] && ! printf '%s\n' "${FILES[@]}" | grep -qvE '^force-app/main/default/(classes|triggers|lwc)/'; then
    if RELATED=$(printf '%s\n' "${FILES[@]}" | python3 "$(dirname "$0")/related-tests.py"); then
      VLEVEL=(--test-level RunSpecifiedTests --tests "$RELATED")
      echo "apex-gate: stage 1 with the related tests ($(tr ',' '\n' <<<"$RELATED" | wc -l) classes), stage 3 with all of them"
      echo "   $RELATED"
    fi
  fi
fi

# ---- stage 1: validate the branch's delta ---------------------------------------
echo -e "\n== 1 VALIDATE (check-only, branch code, 75 % coverage rule)"
if [ "$VALIDATE_ONLY" = 1 ]; then
  # `deploy validate` refuses NoTestRun; `deploy start --dry-run` is the check-only
  # form that accepts it. Nothing is saved. Seconds, not minutes, so it runs
  # synchronously; its JSON has the result.details shape the parser below reads.
  : > "$OUT"
  sf project deploy start --dry-run -o "$ORG" "${TARGET[@]}" "${VLEVEL[@]}" --wait "$WAIT" --json > "$OUT.raw" 2>&1
  RC=$?
  python3 -c 'import json,sys; r=open(sys.argv[1]).read(); json.dump(json.loads(r[r.find("{"):]), open(sys.argv[2],"w"))' "$OUT.raw" "$OUT" \
    || { cat "$OUT.raw"; : > "$OUT"; }
else
  "$(dirname "$0")/ci-prod-validate.sh" --org "$ORG" "${TARGET[@]}" "${VLEVEL[@]}" --wait "$WAIT" --out "$OUT"
  RC=$?
fi
if [ ! -s "$OUT" ]; then
  echo "::error title=Apex gate::stage 1 returned no verdict (exit $RC)"; FAILED+=("1 validate: no verdict")
else
  python3 - "$OUT" <<'PY' || FAILED+=("1 validate")
import json, sys
d = json.load(open(sys.argv[1]))
r = d.get("result") or {}
def as_list(x): return x if isinstance(x, list) else ([x] if x else [])
det = r.get("details") or {}
rt = det.get("runTestResult") or {}
print(f"   {r.get('status')} — tests {r.get('numberTestsCompleted')}/{r.get('numberTestsTotal')}, "
      f"{r.get('numberTestErrors')} failed, {r.get('numberComponentErrors')} component error(s)")
for f in as_list(det.get("componentFailures")):
    msg = f"{f.get('fullName')}: {f.get('problem')}"
    print(f"::error title=Component error::{msg}"); print("   COMPONENT", msg)
for f in as_list(rt.get("failures")):
    msg = f"{f.get('name')}.{f.get('methodName')}: {(f.get('message') or '').splitlines()[0][:300]}"
    print(f"::error title=Apex test failed (validate)::{msg}"); print("   FAIL", msg)
for w in as_list(rt.get("codeCoverageWarnings")):
    msg = f"{w.get('name')}: {w.get('message')}"
    print(f"::error title=Coverage below 75 %::{msg}"); print("   COVERAGE", msg)
sys.exit(0 if r.get("success") else 1)
PY
fi

if [ "$VALIDATE_ONLY" = 1 ]; then
  echo
  if [ "${#FAILED[@]}" -eq 0 ]; then echo "APEX GATE: green — validate (NoTestRun); test stages not needed."; exit 0; fi
  echo "APEX GATE: red — failed stage(s): ${FAILED[*]}"; exit 1
fi

# ---- stage 2: does the org hold the branch's Apex? ------------------------------
SYNC_OK=1
if [ -n "$BASE" ]; then
  echo -e "\n== 2 IN SYNC (Test-Org holds exactly the branch's Apex?)"
  printf '%s\n' "${FILES[@]}" | grep -E '\.(cls|trigger)$' > "$DIR/apex.txt" || true
  if [ -s "$DIR/apex.txt" ]; then
    python3 - "$DIR/apex.txt" "$ORG" <<'PY' || SYNC_OK=0
import json, os, subprocess, sys
paths = [l.strip() for l in open(sys.argv[1]) if l.strip()]
org = sys.argv[2]
def norm(s): return s.replace("\r\n", "\n").rstrip()
def org_bodies(sobject, names):
    if not names: return {}
    q = f"SELECT Name, Body FROM {sobject} WHERE Name IN ({','.join(repr(n) for n in names)})"
    out = subprocess.run(["sf", "data", "query", "-t", "-o", org, "-q", q, "--json"],
                         capture_output=True, text=True).stdout
    try:
        data = json.loads(out[out.index("{"):])
    except ValueError:
        print("   could not read the org's Apex — a gate that cannot answer stays red"); sys.exit(1)
    if data.get("status") != 0:
        print(f"   query failed: {data.get('message')}"); sys.exit(1)
    return {r["Name"]: r["Body"] for r in data["result"]["records"]}
by_type = {"ApexClass": {}, "ApexTrigger": {}}
for p in paths:
    name, ext = os.path.splitext(os.path.basename(p))
    by_type["ApexClass" if ext == ".cls" else "ApexTrigger"][name] = p
stale = []
for sobject, files in by_type.items():
    bodies = org_bodies(sobject, list(files))
    for name, path in sorted(files.items()):
        mine = norm(open(path, encoding="utf-8").read())
        if name not in bodies:
            stale.append(f"{name}: not in {org}")
        elif norm(bodies[name]) != mine:
            stale.append(f"{name}: {org} holds a different version")
        else:
            print(f"   ok {name}")
for s in stale:
    print(f"::error title=Test-Org does not hold this branch's code::{s} — deploy the branch to {org} first, "
          f"otherwise the test run below measures other code"); print("   STALE", s)
sys.exit(1 if stale else 0)
PY
  else
    echo "   no Apex class or trigger in the delta"
  fi
  [ "$SYNC_OK" = 1 ] || FAILED+=("2 in sync")
fi

# ---- stage 3: the runtime verdict ----------------------------------------------
if [ "$SYNC_OK" = 1 ]; then
  # Every field of this branch visible to the tool users before the tests read it:
  # Agent_Field_Access, merged with the org's copy (scripts/agent-field-access.py).
  # Without this, a field deployed without its permission set assignment fails the
  # run with "No such column" on a field that exists (SCRUM-537, SCRUM-538).
  echo -e "\n== 3a FIELD ACCESS (Agent_Field_Access in $ORG)"
  python3 "$(dirname "$0")/agent-field-access.py" --deploy "$ORG" || FAILED+=("3a field access")
  echo -e "\n== 3 RUN (sf apex run test in $ORG — runtime verdict)"
  mkdir -p "$RESULTS"
  # Coverage tables only for named tests. For the full suite the CLI spent more than five
  # minutes fetching them after the run had ended (2 s without, measured on 1380 tests,
  # 27.12.2026), and stage 1 has already applied the 75 % rule.
  COVERAGE=(); [ -n "$TESTS" ] && COVERAGE=(--code-coverage)
  sf apex run test -o "$ORG" "${RLEVEL[@]}" "${COVERAGE[@]}" --result-format human \
    --output-dir "$RESULTS" --wait "$WAIT" || FAILED+=("3 run")
else
  echo -e "\n== 3 RUN skipped — the org holds other code, its verdict would not be about this branch"
fi

echo
if [ "${#FAILED[@]}" -eq 0 ]; then
  echo "APEX GATE: green — validate, in sync, run."
  exit 0
fi
echo "APEX GATE: red — failed stage(s): ${FAILED[*]}"
exit 1
