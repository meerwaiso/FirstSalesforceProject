# SCRUM-483 — Tester notizen (2026-11-28)

Every value below was read back from the org or the branch in this session; the command is named.

## Gate + budget

- `scripts/apex-gate.sh --base origin/master --tests SalesDepartureHandoverTest,SalesDepartureHandoverFlsTest,Scr483TesterRegressionTest,Scr483TesterFallbackFlsTest` → `APEX GATE: green — validate, in sync, run`. stage 1 Succeeded — tests 15/15, 0 failed, 0 component errors; stage 2 in sync (9 components); stage 3 Pass Rate 100 %.
- Coverage read from stage 3: SalesDepartureHandoverService 91 %, Batch 98 %, Job 91 %, Scheduler 92 %, Exception 0 %.
- Gate runs on the tester classes ALONE are meaningless: stage 1's 75 % rule fires on the seven feature classes at 0 % and stage 3 answers `INVALID_INPUT … Scr483TesterRegressionTest` — the delta must carry the dev classes too.
- Budget in a REAL 24 h window (`sf data query -o Test-Org -t -q "SELECT COUNT() FROM ApexTestQueueItem WHERE CreatedDate > <now-24h>"`): 154 of 1110 — not exhausted. `LAST_N_DAYS:1` means since yesterday 00:00 (user correction), not 24 h.
- Branch head at handoff: `454c8d5` on `feature/SCRUM-483-departure-handover`, pushed; PR #206.

## The two UI criteria are not deliverable — measured both sides

- `SalesHandoverFallback__c` record page (`/lightning/r/SalesHandoverFallback__c/a0BWU000018Mx5x2AC/view`, Details tab, `page.ariaSnapshot()`) renders ONLY: `Fallback-Nr. FALLBACK-0003`, Owner, Created By, Last Modified By. The labels `Fallback-person` (= `Fallback_User__c`) and `Note` (= `Deputy_Name__c`) are absent.
  Cause measured: `Layout WHERE TableEnumOrId='SalesHandoverFallback__c'` → 0 records, `FlexiPage WHERE EntityType='SalesHandoverFallback__c'` → 0, `force-app/main/default/layouts/` has no file for the object. House precedent that shows the owed artefact: `layouts/CustomerTransfer__c-Betreuungs-Uebergabe`, `layouts/Followup_Obligation__c-Follow-up Obligation`, `layouts/CaseRebuildRun__c-Korrekturlauf Offene Faelle`.
- `SalesDepartureHandover__c` list (`/lightning/o/SalesDepartureHandover__c/list?filterName=Recent`): `getByRole('row')` = 2 (header + 1 data row) for 1 trail row in the org — the scope count is right — but the row's content (person name, `Status__c='Blocked'`, `Info__c`) appears nowhere in the accessible text.
  Cause measured: `ListView WHERE TableEnumOrId='SalesDepartureHandover__c'` → 0 records; `force-app/main/default/listViews/` is empty.
- The tab label `Austritt-Uebergeben` IS visible in the nav — that half of AC8 passes.
- Labels were read back, never guessed: `Deputy_Name__c` label = `Note`, `Fallback_User__c` label = `Fallback-person` (`force-app/main/default/objects/SalesHandoverFallback__c/fields/*.field-meta.xml`).

## Cron / delay instrument

- Apex SOQL `[SELECT Id, CronExpression FROM CronTrigger]` answers 5 rows. The literals as measured (asterisks survive here, they do not in Jira):
  `0 25 10 ? * 1,2,3,4,5,6,7`, `0 0 3 * * ?`, `0 0 6 * * ?`, `0 15 * * * ?`, `0 0 4 * * ?`.
- SCRUM-483's cadence `0 5 * * * ?` (Scheduler.cls line 28) is not among them → schedule never registered in Test-Org → AC1/AC7 "within one hour" is NOT COVERED. Registering it is design §Org-Setup step 1, an @devops-agent duty.
- `NextRunTime` is not a column on `CronTrigger` (`No such column NextRunTime`), and `CronExpression` is not writeable (`Field is not writeable: CronTrigger.CronExpression`), so no delay can be observed for an unregistered cadence. `sf data query` cannot reach `CronTrigger` at all (`INVALID_TYPE`) — only Apex SOQL.
- There is no `Schedule` sObject in Test-Org (`sf sobject describe -s Schedule` → NOT_FOUND) and no `CronUtil`/`Scheduler` symbol in Apex (probes via `scripts/apex-probe.sh`). The earlier draft of this instrument was replaced by this measurement.

## Apex run mechanics measured this round

- `sf project deploy … --test-level RunSpecifiedTests` on a SCOPED deploy of test classes answers `success: true` with `numTestsRun: 0` — the verdict must come from the gate's stage 3, never from a scoped deploy.
- Stage 2 of the gate is the only stage that catches commit ≠ deploy: after the cron-block patch it answered `STALE Scr483TesterRegressionTest: Test-Org holds a different version` and stage 3 was SKIPPED, while stage 1 still read `Succeeded — tests 15/15`. Deploying the two tester classes flipped stage 2 to ok and produced the final verdict: `APEX GATE: green — validate, in sync, run`, Test Run Id `707WU00001X8kN3`, Tests Ran 15, Pass Rate 100 %, Fail Rate 0 %, Execution 64792 ms, Org Wide Coverage 67 % (Service 91 %, Batch 98 %, Job 91 %, Scheduler 92 %).
- Intermediate red run on head `ff30274` (Test Run Id `707WU00001X8dib`, Pass Rate 87 %, Fail Rate 13 %) — both failures mine, both fixed by the fixes above: `AC3: the holder of the PS reads the fallback row in user mode: Expected: 1, Actual: 0` and `AC8/idempotency: the second run added NO second trail row: Expected: 1, Actual: 2`.
- A package-wide deploy can answer `success: false` with `numFailures: 0`: the real cause was `result.codeCoverageWarnings` ("Test coverage … is 0%, at least 75 % required") on an unrelated class.
- Two cron ticks in one test need separate `System.runAs(runner)` savepoints: a second synchronous trail-row insert in the same transaction → `MIXED_DML_OPERATION` at Service.cls:271. Same reason: no Contact/Case seeding in the fixture that writes the Tier-1 Blocked row synchronously.
- A `SalesHandoverFallback__c` row seeded by one user was read as 0 rows by another granted user → owner visibility: the row must be seeded INSIDE `System.runAs` of its reader.
- `grantBundle` mirrors the house bundle incl. `SCRUM467_TestObjectAccess`, `SCRUM453_ContactLeft_System`, `SCRUM453_ContactLeft_Read` — the org's AfterUpdate triggers on Account/Opportunity run in the runAs user's mode and touch foreign fields.
- Fixture shape for the two-tick test reuses the AC12 fixture of `SalesDepartureHandoverTest` verbatim; my own single-user fixture was refused twice by MIXED_DML.

## E2E run mechanics

- `waitForLoadState('networkidle')` never used; `domcontentloaded` + `waitForSelector` per house rule.
- Smoke first: `npm run test:e2e:smoke` → 2/2 Pass, 18.5 s → session layer fine, so the spec's 2 failures are feature-side.
- `test-report/` lives INSIDE the worktree; `git worktree remove` deletes the HTML report. Copy of this round's report:
  `/home/fino/.hermes/profiles/tester-agent/cache/e2e-reports/SCRUM-483-20261128-1950/index.html` (plus `playwright-results.json` in the same dir).
- Jira mangles `*` even inside `{code}` blocks — cron and cron-like literals must be written into a repo file, not into a comment.

## Shared tree

Untracked leftovers NOT touched by me: `apex-gate.json`, `pegloc.js`.
