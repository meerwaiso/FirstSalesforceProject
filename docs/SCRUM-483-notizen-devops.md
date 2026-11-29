# SCRUM-483 / 484 / 485 — DevOps-Notiz (measured, not planned)

Station 1 (merge, 2026-11-29). Alle Angaben below were read back after the call that wrote them.

## Merge

- PR #206 squash-merged, merge commit `955b818e5624b70541810deb39f7adffabb3dde1`, `mergedAt 2026-11-29T12:16:10Z`, head pinned with `--match-head-commit f96b08a`.
- Proof the merged tree is the CI-verified head: `git diff --name-only f96b08a master` -> **0 files**. `git diff --name-only 7ff66e6 master` -> **86 files** = PR `changedFiles` 86.
- `git merge-base --is-ancestor f96b08a master` -> **NO**: a squash merge keeps the tree, not the history. The tree diff above is the proof, not the ancestor check.
- `origin/master` and local `master` = `955b818`. Synced with `git fetch origin master:master`; the shared checkout was never switched (still `feature/SCRUM-424-first-response`, foreign files untouched).
- `feature/SCRUM-483-departure-handover` still on the remote at `f96b08a` = the merged head, nothing orphaned. Branch deletion not configured, so the branch stays.
- No CI run on `master`: `.github/workflows/ci.yml` triggers on `pull_request` + `workflow_dispatch` only. The green PR-head run IS the master verdict.

## Gate verdicts on head f96b08a (CI run 46259608648)

- All 5 jobs `completed` / `success`, none skipped: `Metadata, Apex & Session Smoke` (steps `FLS gate`, `Apex gate`, `Playwright session smoke` success), `Prod-Org Drift Gate` 14m54s, `Lint & Format (advisory)`, `README aus Release Notes`, `Apex tests independent of the org`.
- Drift Gate verdict line: `No component drift, no test failure beyond the expected pre-release ones.` -> **no waiver needed, none granted**. Foreign failures it listed (SCRUM410CustomerTransferTest, SCRUM449OpportunityRiskTest) were classified expected-pre-release.
- Approval on record: Architect comment 23923 / PR review `6102526930` on head `96f4e7f`. Delta `96f4e7f` -> `f96b08a`: docs + e2e spec + `SalesDepartureHandoverTest.cls` (the SCRUM-485 test fix). No production class changed after approval.
- Board correction: SCRUM-483 was `In Bearbeitung` / developer-agent while 484+485 read `Deployment` / devops-agent; corrected to `Deployment` / devops-agent before the merge, then `Erledigt` / po-agent.

## Station 2 owed at Prod-Org (only once PO moves SCRUM-483 to `Release`)

1. `System.schedule` CRON entry in Prod-Org — the Scheduler class is on master, the job itself is a runtime object (house pitfall SCRUM-442).
2. Assign the four `SCRUM483_*` Permission Sets in Prod-Org (`sf org assign permset -n <PS> -b <user>`, no `-u`), read back `PermissionSetAssignment` rows AND one provenance field through a real session. Unassigned = `No such column`.
3. One `SalesHandoverFallback__c` row in Prod-Org — Test-Org holds 0 fallback rows, so the fallback path is untested there until that row exists.
4. Pre-deploy `sf project deploy validate --manifest <diff> --target-org Prod-Org -l RunRelevantTests` (default `RunLocalTests` blows a 600s call). `validate` rejects `--test-level NoTestRun`; only `deploy start` takes it.
5. Release tag `release/2026-11-29-SCRUM-483`; resolve the sha BEFORE `git tag -a` (pushed tags cannot be re-pointed), read back `git cat-file -p refs/tags/<tag>`.
6. `docs/RELEASE-NOTES.md` on master is **not** touched by PR #206: the release note stating the one-hour window in plain words is owed here, and any commit touching it must rebuild `README.md` via `scripts/build-readme.sh` in the SAME commit (CI job `README aus Release Notes` is blocking).
7. Entry point for PO: Report `Uebertritte von mir` (folder Sales) is on master -> navigable, no bookmark. `git ls-tree -r master | grep -c SalesDepartureHandover` -> 42.

## Counts (measured by Architect/Tester, comments 23889/23930 — not by me)

Test-Org: 12 customers, 15 open / 18 closed opportunities for Meerwais; 267 / 89 for the devops-agent pair; 0 fallback rows, 0 trail rows before the fixtures. A criterion measured against zero is untested.

## Station 2 (Prod-Org release, 2026-11-29) — everything below read back after the call that wrote it

- Authorization read back first: SCRUM-483 status `Release`, assignee `devops-agent` — both at once, so the Prod deploy was authorised.
- Pre-deploy validate against Prod-Org: `sf project deploy validate --manifest manifest/scr483-prod-release.xml --target-org Prod-Org --test-level RunRelevantTests` -> job `0Afg500000HG7i6CAD`, "Successfully validated the deployment", **16 of 16 tests passing, 0 failing**.
- Deploy: `sf project deploy start --manifest manifest/scr483-prod-release.xml --target-org Prod-Org --test-level NoTestRun` -> Deploy ID `0Afg500000HG246CAD`, **42/42 components, Status Succeeded, 0 errors**, target `devops-agent@cline.de`. The manifest names the whole force-app delta of squash `955b818` — nothing was trimmed, so no Prod drift is owed.
- Trap reproduced and resolved: right after the deploy `SELECT ...,Handed_Over_From__c,... FROM Account` answered `No such column` — PS deployed but unassigned, not a missing field. After the 8 assignments the same query returns the columns.
- `sf org assign permset -b` takes the User **`Username`**, not `User.Name`: `-b 'Meerwais Osmani'` -> `No record found for SELECT Id FROM User WHERE Username='Meerwais Osmani'`; `-b 'meerwais.osmani.3ecaf61ebe28@agentforce.com'` assigns. Read back: 8 rows, 4 PS x 2 users (`devops-agent@cline.de`, `meerwais.osmani.3ecaf61ebe28@agentforce.com`).
- Org proof in the test run: `sf apex run test ... -r json` -> `orgId 00Dg500000DkTtzEAF`, `username devops-agent@cline.de` (Prod-Org), Test Run Id `707g5000017Tdek`, **16 of 16 methods Pass** (SalesDepartureHandoverTest 7, FlsTest 5, Scr483TesterFallbackFlsTest 2, Scr483TesterRegressionTest 2), 61 s.
- `CronJob` is not queryable ("Invalid type: CronJob" in Apex, "sObject type 'CronJob' is not supported" in SOQL). House route that works: `CronJobDetail` (`SELECT Id,Name`) + `CronTrigger` (`CronExpression,State,NextFireTime,PreviousFireTime,TimesTriggered,CronJobDetail.Name`).
- Collision check before the schedule: 8 schedules live in Prod-Org (01,02,03,04,06 daily + Metalytics 05/20, weekly 01:36, quarter-hourly 6/11/16/23 at :59) — none uses `0 5 * * * ?`. Created: CronJobDetail `08ag500000Q3h3JAAR` "SCRUM-483 Departure Handover", CronTrigger `08eg500000Q5DltAAF`, next fire 2026-11-29T13:05Z, TimesTriggered 0.
- Fallback row created in Prod-Org: `a0Ag5000005XV29EAG` = FALLBACK-0000, `Deputy_Name__c=Fallback_Sales_Management`, `Fallback_User__c=005g5000009C38DAAS` (Meerwais Osmani, the real Prod end-user). `sf data create record --values` pairs are SPACE-separated, so a value containing a space -> `Malformed key=value pair for value: Sales.`
- **Finding for PO/IT:** the mapping object that recognises sales membership is `DiscountApprovalManager__c` (reused from SCRUM-445, `Rep__c` + `Manager__c`). Prod-Org holds **0 rows**, Test-Org 2. With 0 rows the sweep recognises no salesperson, so a real departure in production moves nothing — filling that table is an org step nobody has taken yet.
- `Layout`, `ListView`, `ReportType`, `Report`, `CustomTab` are not queryable sObjects; read back with `sf project retrieve start -o Prod-Org -m "Layout:SalesDepartureHandover__c-Austritt-Uebergabe Layout"` (Layout = DASH before the label, ListView/Report = dot/folder form). `-r` outside the project root is refused (`OutputDirOutsideProjectError`) -> retrieve into a directory inside the worktree and delete it before committing.
- Release note written on master + `README.md` rebuilt in the SAME commit (`scripts/build-readme.sh`, CI job `README aus Release Notes` is blocking): commit A `92a24ac` (RELEASE-NOTES + README + this note + `manifest/scr483-prod-release.xml`), commit B names A. `scripts/build-readme.sh --check` -> "README.md ist aktuell" on both. Release tag `release/2026-11-29-SCRUM-483` at `92a24ac`.
