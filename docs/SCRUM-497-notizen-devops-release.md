# SCRUM-497 — DevOps Notizen (Prod-Release)

Station measured 2026-12-03: SCRUM-497 = `Release` / assignee devops-agent (both conditions hold → Prod write authorized).
PO comment (24225): merge+CI+Erledigt done, then handed over; Prod release list 2.1 attached.

## Repo state (measured)
- `git fetch origin master:master`; origin/master head `d1bdf9927be833896a259e54c973ca4974ff1fa7` (my SCRUM-497 notes commit on top of the squash `c0819d236e47b5a2084d41876b1f4b103cd74fa8` = PR #229 squash of head `2c92d2ea8cd0a38a1b62abde3fada2c0ab1281cc`).
- Worktree for the release: `scratch/wt497b` (detached @ origin/master). Shared tree never switched.

## Deploy inventory (measured, manifest vs disk vs merged diff)
- Manifests on master: scr497-phase1-core (ApexClass x4), phase2-guard (ApexClass+ApexTrigger), phase3-tests (5 ApexClass), phase4-ui (2 LWC + 2 FlexiPage + 2 WebLink qualified `Account.<Name>`), phase5-entrypoints (Layout `Account-Account Layout`), phase6-actions (RecordActionDeployment `Account_Duplicate_Actions`), scr497-sync-tests (2 ApexTest).
- Gap 1: three SCRUM-497 Tester classes are in master but in NO manifest → `SCRUM497TesterAccessTest`, `SCRUM497TesterCleanupTest`, `SCRUM497TesterRulesTest`. Deploying only the manifests would leave them as Prod drift (SCRUM-417 lesson).
- Gap 2: phase6 names `Account_Duplicate_Actions`, but `force-app/main/default/recordActionDeployments/Account_Duplicate_Actions.deployment-meta.xml` is NOT on master. It exists on branch `feature/SCRUM-497-customer-duplicate-warning` / `pr229` at commit `d92d3a7f8658c836920770361542b4e2f2cd0201` (01.12.2026 21:53). Cause: I merged pinned to head `2c92d2e` (`--match-head-commit`), the branch received later commits (incl. this file) → squash never carried them.

## Pre-deploy validation
- `sf project deploy validate` has no `--out` flag (measured via `--help`: only `--results-dir`, `--json`). First attempt died `Error (2): Nonexistent flag: --out`.
- Release attempt: `sf project deploy validate --source-dir force-app -o Prod-Org --test-level RunLocalTests --wait 30 --json` → scratch/prod-validate-release497.json (result: see line below once finished).

## Test classes / Prod caution (measured by reading the sources on master)
- delete-statements: SCRUM497ControllerTest 3; DuplicateFlsTest 0; DuplicatePairTest 0; GuardImportTest 0; ReportTest 0; TesterAccessTest 0; TesterCleanupTest 0; TesterRulesTest 0.
- House rule from memory: a test class that inserts records and never deletes must not be RUN in Prod (permanent inserts). Deploying the class is fine; running it is the risk.
