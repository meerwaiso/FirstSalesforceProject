# SCRUM-497 — Developer notes (measured, not planned)

Author: Developer-Agent, branch `feature/SCRUM-497-customer-duplicate-warning`,
Test-Org only. One line per hard-won finding; commands in parentheses.

## Deploy order that compiled
1. `manifest/scr497-phase1-core.xml` — CustomerDuplicateRow, CustomerDuplicateReport,
   CustomerDuplicateService (Service depends on both; Report on Row).
2. `manifest/scr497-phase2-guard.xml` — AccountDuplicateController, CustomerDuplicateGuardTrigger
   (trigger references the service; controller must exist before the LWC).
3. `manifest/scr497-phase3-tests.xml` — the three TEST-SCRUM497 classes.
4. `manifest/scr497-phase4-ui.xml` — LWC bundles `customerduplicates`, `duplicatescheck`,
   then the two AppPage FlexiPages (FlexiPages reference the bundles, so they come last;
   same package works because the deploy resolves the bundle first).
All four with `--test-level NoTestRun`; the test verdict came from `scripts/apex-gate.sh`
(see below), not from the deploy.

## Pre-existing org/repo breakage found (NOT caused by SCRUM-497)
- `CustomerTransferScheduler.cls:154` references `LOOKBACK_CALENDAR_DAYS`, which does not exist
  on `CustomerTransferSettings__NS.CustomerTransferDefaults` (fields there: `dryRun`,
  `LOOKBACK_DAYS`, `MAX_CANDIDATES`, `activeRun`, `logRecipient`, `minTokenOverlap`, …).
  `LeadOwnerTakeoverScheduler` carries the same constant. Consequence: every `validate` and
  every `RunLocalTests` deploy in this repo fails with a 14-class recompilation chain.
- Measured: `validate` on the untouched repo (`origin/master` head `cc9c871`) fails the same way,
  and the deployed org copy of `CustomerTransferScheduler` fails with
  `Dependent class is invalid and needs recompilation: Class CustomerTransferDefaults does not exist`
  plus 14 dependents. So the breakage is in the org too, and it predates this ticket.
- Workaround used here: deploys with `--test-level NoTestRun`, test verdict via
  `scripts/apex-gate.sh` (stage 3 = `sf apex run test`), which is the house instrument.

## CLI facts measured this ticket
- `Trigger.before` / `Trigger.after` do NOT compile; the members are `Trigger.isBefore` /
  `Trigger.isAfter` (probe: `scripts/apex-probe.sh` with a bare assignment).
- LWC metadata: `<property>` in a `targetConfig` has no `picker` attribute; the property name
  must exist on the component; the `@property` decorator needs
  `import { property } from 'lwc'` — so the two surfaces became two bundles
  (`customerduplicates` for the record page + overview page, `duplicatescheck` for the
  before-the-save page) instead of one component with a mode property.
- LWC template root must be `<template>` (`LWC1079: Expected root tag to be template`),
  and only one root (`LWC1075: Multiple roots found`).
- `sf project deploy report` has no `--detailed` flag.
- `--test-level RunLocalTests` on any Apex package in this repo dies in the LOOKBACK chain above;
  `RunSpecifiedTests` prints `Total: 0` when classes fail to compile — read the component failures,
  not the test summary.

## Apex language facts measured this ticket
- `new List<Account>(){ x }` (record-list literal with braces) does not parse;
  declare the list and `.add()`.
- `System.UserInfo.getUserId()` exists (probe printed a UserRecord Id);
  `System.UserManagement.getCallerUserRecordId()`, `System.currentUserRecordId()` do not.
  The guard therefore uses `System.UserInfo.getUserId()` as the feed author, and the
  Queueable validates it with an `instanceof Id` check before touching the User object
  (a wrong Id must never throw inside the worker — ADR-8).
- `rows.size() > 0` used instead of `List.empty()` (no `.empty()` on List).
- No `Database.AllowsCallouts` needed: the guard never writes anything (ADR-2, ADR-8).

## Verdicts read back
- Apex gate (`scripts/apex-gate.sh --base origin/master --tests SCRUM497…`): 36 executed,
  36 passed, 0 failed; coverage 100 % (CustomerDuplicateService) / 62 % (CustomerDuplicateReport).
- Deploys phase 1–4: all `Status: Succeeded` against Test-Org.
- Read-back queries (Tooling API, `sf data query --use-tooling-api`): `ApexClass` returns the
  seven SCRUM-497 classes; the trigger, both LWC bundles and both AppPages deployed in phase 4.

## Counts that must travel forward (from the Architect's org measurement, 2026-12-01)
324 Accounts, 11 with a city, 25 with a website; Rule-A live pairs **0**; live duplicate
pairs today **3** (`uos.com`, United Oil & Gas); the 78 pairs from `TEST-SCRUM471-*` fixtures
of another ticket are NOT business data; 8 Users can create Account; 0 of 95 repo Permission
Set files grant object-level Account rights (CRUD comes from OWD only, OWD is not
source-retrievable). Because 313 of 324 customers carry no city, AC2/AC6 need
`TEST-SCRUM497-*` fixtures, never live data. AC8's expected live pair count is 3.

## Apex test run (measured, gate run 707WU00001XjIlg, 2026-12-01 15:13 CET)
- Verdict 17/17 passed, 0 skipped; coverage: Service 87,55 % (33/265 lines open), Report 75,00 %,
  Controller 94,59 %, Trigger 90,00 %, Row n/a (0 code locations). Gate threshold 75 %, no warnings.
- pairsFor(left, right) does NOT deduplicate: passing the SAME list as both sides returns
  both directions of one pair (2 rows for 2 records). Feed the guard's shape instead - left =
  the changed records, right = the candidates (candidatesFor excludes the changed ones).
- Fixture prefixes are per test class (TEST-497FLS-, TEST-497REP-, TEST-497UI-); only SCRUM497GuardImportTest
  keeps TEST-SCRUM497-* because it counts its own wildcard. One run shares the org, so shared prefixes self-pollute.
- A test that reads a saved record must select it by Name, not by list position - list order is not guaranteed.

## Round 2 (2026-12-01, after the Architect rejection)

- Rule C (PO comment 24132) lives in the SAME rule engine `CustomerDuplicateService`:
  `noCityNameRuleHit` (both `normCity` blank, `normName` equal, no edit-distance slack),
  own reason token `NAME_NO_CITY` so the Tester can count pairs per rule. Candidate
  retrieval needed a THIRD SOQL (`where BillingCity = null`, bounded by MAX_CANDIDATES),
  only fired when a city-less record is being saved. `overview()` got a third bucket
  `byNameNoCity` keyed on `normName`. (Rule C not yet measured: gate pending.)
- `createRecord` shape verified from official docs BEFORE writing
  (developer.salesforce.com/docs/platform/lwc/guide/reference-create-record.html):
  `recordInput = { apiName, fields }`, resource `POST /ui-api/records`. New LWC bundle
  `customercreate` (AppPage `New_Customer_checked`) calls `AccountDuplicateController.precheck`
  before `createRecord`; the save handler re-runs the check when the input moved (`needsCheck`).
- Setup / record-page measurement (2026-12-01):
  `sf project retrieve start -o Test-Org --metadata "FlexiPage:*" "NavigationMenu:*" -r _scratch_retrieve_setup`
  returned 10 FlexiPages, all AppPage/UtilityBar, NONE bound to Account — there is no Account
  record page in the org to place a component on; the same call reported
  `Entity type 'NavigationMenu' is not available in this organization`, so the Setup
  Navigation Menu cannot be retrieved or source-deployed from here. Both measured, not assumed.

### Rule C + per-rule live counts (measured 2026-12-01, gate run 707WU00001XjWAJ)

- Gate: `scripts/apex-gate.sh --base origin/master --tests SCRUM497DuplicatePairTest,...ReportTest`
  -> `APEX GATE: green - validate, in sync, run`, Outcome Passed, Tests Ran 20, Pass Rate 100%,
  Fail/Skip 0. Coverage: CustomerDuplicateService 87%, AccountDuplicateController 95%,
  CustomerDuplicateReport 75%, CustomerDuplicateGuardTrigger 90%, CustomerDuplicateRow 0%
  (no executable lines).
- Per-rule counts measured with `scripts/apex-probe.sh -f _scratch_probe_counts.apex`
  (the O(n^2) engine over all 248 non-TEST- records exceeds the Apex CPU limit, so the
  probe queries each rule's own candidate set, which is what the guard does anyway):
  248 records not named TEST-*, 11 with a city, 12 with a website, 237 without a city.
  Rule B (website): 6 rows = 3 pairs (United Oil & Gas Corp. / UK / Singapore) - matches PO 3.
  Rule A (name+city): 2 rows = 1 pair (United Oil & Gas Corp. <-> United Oil & Gas, Singapore)
  - PO had 0, the measured number is 1 and is reported as measured.
  Rule C (both cities blank, identical normalised name): 1 pair (probe384ac2 x2) AFTER
  excluding every other ticket's fixture family; 3057 pairs if those families are counted
  (testfirma394*, tempfirma394*, testfirmascrum396* x26, scrum412e2eakte* x37, testfix467*).
  They are NOT all named TEST-*, so a TEST- filter alone is not a clean fixture filter.
- AC10a numbers measured: `sf data query -o Test-Org -q "SELECT Id, Username FROM User"` = 8 Users;
  `SELECT ... FROM PermissionSet WHERE Name LIKE 'Account%'` = 0 rows (again), so Account CRUD
  still comes from the built-in OWD defaults only - untouched by this branch.
