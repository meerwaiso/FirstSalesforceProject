# SCRUM-503 / SCRUM-502 — Tester re-test notes (2026-12-05)

Scope from the user: re-test PR #232, branch `feature/SCRUM-502-warning-per-rule`, head `ba6391b`,
in Test-Org. SCRUM-503 = the create form must show the success message, not "could not be saved".
SCRUM-502 = the per-rule duplicate warning must still work on the same head. Verdicts go into Jira
comments only — NO handover to another agent in this round.

## What I verified before running anything

- `gh pr view 232`: head `ba6391b46a00…`, state OPEN, all 5 CI checks SUCCESS
  (run 47386737708, completed 2026-12-04T17:46:26Z).
- Product diff between the head tested on 03.12 (`5abe971`) and the head tested now (`ba6391b`):
  **exactly one file**, `force-app/main/default/lwc/customercreate/customercreate.js`, +4/−2.
  Everything else in the range is notes, probe specs and the gate JSON. So the SCRUM-502 re-test is
  a regression check on unchanged Apex/Controller code, and the SCRUM-503 check is that one JS diff.
- **The org really carries the fix** — `sf project retrieve start -m LightningComponentBundle:customercreate`
  from Test-Org, then grep the retrieved file: line 157 `if (res && res.saved === true)`,
  line 162 `'Saved: ' + this.savedName`, no `res.created`, no `firstError`.
  Retrieved-vs-branch diff after that: only a trailing-newline difference (retrieve normalisation),
  i.e. org == branch. Worktree restored with `git checkout --` afterwards.
- `--output-dir` layout gotcha (measured, cost one wrong path in the spec): with
  `--output-dir scratch/org-bundle-503` the bundle lands at `scratch/org-bundle-503/lwc/customercreate/customercreate.js`,
  **not** under `…/force-app/main/default/…`. And `--output-dir` refuses a path outside the project
  (`OutputDirOutsideProjectError`), so /tmp is not an option.
- `PermissionSet` in the **standard** API has no `DeveloperName` column (`INVALID_FIELD`); `Name` works.
  The traversal filter `PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM504%'` **does** work
  and returns 4 — that is the control that proves a 0 for SCRUM497/502/503 is evidence, not a dead filter.

## Org census, re-measured 2026-12-05 (read-only)

| measure | 2026-12-03 | 2026-12-05 |
|---|---|---|
| Test-Org Accounts | 325 | **325** |
| Test-Org Users | 8 | **8** |
| Test-Org PermissionSetAssignment | 182 | **186** |
| Prod-Org Users | 9 | **9** |
| Prod-Org PermissionSetAssignment | 211 | **214** |
| Test-Org Accounts named TEST-SCRUM50*/TEST-502* | — | **0** (no fixture left from the 03.12 round) |

The PSA movement is **SCRUM-504**, not these tickets: `SCRUM504_LastContact` and
`SCRUM504_LastContact_System` exist in both orgs and carry 4 assignments in Test-Org.
No Permission Set named SCRUM497*/SCRUM502*/SCRUM503* exists in either org (105 SCRUM* sets in
Test-Org, 100 in Prod, none of them these three stories).

**Consequence for the spec:** `SCRUM-502-warning-per-rule.spec.ts` asserted the org-wide PSA census
`.toBe(182)` / `.toBe(211)`. That assertion is now a false red — it measures other tickets. Re-baselined
in commit `441c74f` to the measure the ticket's own AC names ("PermissionSetAssignment LIKE SCRUM497% = 0"),
extended to SCRUM502%/SCRUM503%, plus a live-filter control and the user census (8 / 9). The org-wide
total is now logged, not asserted.

## Test artifacts I own this round

- `tests/e2e/SCRUM-503-save-confirmation.spec.ts` — NEW, commits `60a7ac2` + `6e07046`,
  branch `tester/SCRUM-503-save-confirmation`, pushed. Three tests:
  1. warned save (uos.com website) → `Saved:` + the record's name present, `/could not be saved/i` **absent**,
     `SELECT COUNT()` = 1 before sweep;
  2. silent save (nobody has that website) → same three-part contract;
  3. contract test: retrieves the bundle **from the org** and asserts the deployed reader tests
     `res.saved === true`, no `res.created`, no `firstError`, and that the controller really `put('saved'`.
     Test 1 and 2 would have been RED at the defect head `bc3490e` — that is what makes them a guard
     and not a tautology.
- `tests/e2e/SCRUM-502-warning-per-rule.spec.ts` — rights-delta test re-baselined (`441c74f`).

## RESULT — both tickets PASS (2026-12-05, head ba6391b)

| run | spec | result | log |
|---|---|---|---|
| smoke | session-smoke | **2/2 (16.4 s)** | — |
| 1 | SCRUM-503-save-confirmation | 2 passed / **1 failed — my own assertion** | `rerun-503-20261205-114103.txt` |
| 1 | SCRUM-502-warning-per-rule | **5/5 (4.4 m)** | same |
| 1 | SCRUM-502-edit-path | **1/1 (2.4 m)** | same |
| 2 | SCRUM-503-save-confirmation (after `e070bc2`) | **3/3 (1.8 m)** | `rerun2-20261205-114958.txt` |
| 2 | SCRUM-497-customer-duplicates (regression) | **6/6 (3.0 m)** | same |
| 3 | consolidated, one invocation | **9/9, 0 skipped, 0 flaky (8.3 m)** | `final-*.txt`, report `scratch/report-final/` |
| 4 | Apex gate (mine, after the sweeps) | **green — validate, in sync, run; 36/36, 0 fail, 0 skip**, run `707WU00001YY8s4`, 16 152 ms, org coverage 88 %, controller 97 % | `scratch/apex-gate-scr503-tester-retest.json` |
| 5 | import AC, named methods | `importOfFixtures_savesEveryRowAndFlagsTheDuplicates` Pass 307 ms, `editOfNameCityOrWebsite_savesAndRunsTheGuard` Pass 348 ms, run `707WU00001YXcGT` | `scratch/guard502.txt` |

Jira: SCRUM-503 comment **24299**, SCRUM-502 comment **24300**. No handover (user instruction).

### The one failure, and why it was mine
`expect(js).not.toContain('firstError')` went red on the **comment** that records why the dead
read was dropped (line 165 of the deployed bundle). The deployed code was correct:
`grep -c "res.firstError"` → 0. Fixed in `e070bc2` by asserting the reads
(`res.firstError`, `res.created`) instead of the word. **Lesson for the next spec: `not.toContain`
matches prose — assert the code construct, never the identifier as a bare substring.**

### Second lesson: a hardcoded org-wide census is not this story's evidence
The rights-delta test asserted PSA `182`/`211` (the 03.12 measure). Today: `186`/`214` —
SCRUM-504 assigned `SCRUM504_LastContact` + `SCRUM504_LastContact_System` (4 assignments in
Test-Org) in between. Re-baselined in `441c74f` onto the measure the AC names, with a
**live-filter control** (`PermissionSet.Name LIKE 'SCRUM504%'` > 0) so that a 0 for
SCRUM497/502/503 is evidence and not a query that matches nothing.

### Fixture state at the end
`TEST-SCRUM502*` / `TEST-502*` / `TEST-SCRUM503*` → **0 left**. `TEST-SCRUM497-UI-ANCHOR` →
left in place on purpose: it is that spec's own seed fixture and its AC9 asserts exactly one
exists. 77 `TEST-*` accounts remain org-wide from earlier tickets — not mine to sweep.

### Runner-script bug worth not repeating
`scratch/rerun-503.sh` did `cd "$(dirname "$0")"`, which is `scratch/`, so all three specs died
in 1 s with "playwright.config.ts does not exist" and the launcher reported exit 0. A runner
that lives in `scratch/` must pin ROOT explicitly. **Check the per-spec `E2E RESULT … duration=`
line, not the launcher's exit code** — a 1 s duration means no test ran.


Smoke first, as always: `npm run test:e2e:smoke` → **2 passed (16.4 s)**, session bound to
`resourceful-bear-6f1u4j-dev-ed.trailblaze.my.salesforce.com`.

## Apex side (not re-run by me this round)

`apex-gate-scr503-r2.json` at the head: `checkOnly: true`, status Succeeded, 36/36 tests,
`numFailures: 0`, 18 821 ms, deploy id `0AfWU00000dgOCL0A2`, completed 2026-12-04T17:23:52Z.
The classes carrying the SCRUM-502 criteria are unchanged since (`git diff 5abe971..ba6391b -- force-app`
shows only the JS). `SCRUM497GuardImportTest` carries the import AC
(`importOfFixtures_savesEveryRowAndFlagsTheDuplicates`, `editOfNameCityOrWebsite_savesAndRunsTheGuard`).
I did not re-run the gate: its fixture sweeps must not overlap an E2E run on the same org, and the
code under test is byte-identical to what that gate ran.