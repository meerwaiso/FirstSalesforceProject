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

## Run

`scratch/rerun-503b.sh`, sequential (the SCRUM-497/502 specs sweep the same `TEST-SCRUM502-*`
fixtures — two overlapping runs produce false reds), log in `.e2e-run/logs/rerun-503-*.txt`.
First launch of the runner was a script bug of mine: it did `cd "$(dirname "$0")"`, which is
`scratch/`, so all three specs died in 1 s with "playwright.config.ts does not exist". Fixed by
pinning ROOT; no test result came from that launch and none is claimed from it.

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