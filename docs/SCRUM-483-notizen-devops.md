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
