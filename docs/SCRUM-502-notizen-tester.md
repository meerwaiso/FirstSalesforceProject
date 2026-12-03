# SCRUM-502 — Tester notizen (2026-12-03)

Board at start: Testen / tester-agent (read back with jira_get_issue, 16:5x).
Worktree: `wt-scr502`, branch `feature/SCRUM-502-warning-per-rule` (PR #232, Architect-approved head `5abe971`).

## Org facts (read this round, all read-only)
- Default org / `resolveOrg()`: Test-Org = `resourceful-bear-6f1u4j-dev-ed.trailblaze.my.salesforce.com`
  (`sf org list --json`: Test-Org → that host, Prod-Org → `orgfarm-0effda4ab9-dev-ed.develop`). The old
  `mlops-test-…` host from the SCRUM-497 rounds no longer exists — the org was recreated, so every host
  in earlier notes is stale; always resolve from the CLI.
- Test-Org `SELECT COUNT() FROM Account` = 325 (`totalSize`, records empty). `SELECT COUNT() FROM User` = 8.
- Test-Org `PermissionSetAssignment` census 2026-12-03 18:2x: **182 rows org-wide**; 0 rows whose `AssigneeId`
  is any of the 8 Users (`WHERE AssigneeId='<id>'` works — `PermissionSetName` is NOT a column, INVALID_FIELD).
  Prod-Org read-only: 9 Users, 211 PSA rows. `sf data query --use-tooling-api` on PermissionSet/PSA returns
  0 rows WITHOUT error, so a Tooling-API query is not evidence of absence here.

## LWC route facts (probe `_probe502b.spec.ts`, 16:5x, one session)
- `/lightning/cmp/c__customercreate` **opens the component**: body has the page's own button `Save customer anyway`
  and textboxes labelled `Customer name`, `City`, `Website`. (This is the SCRUM-497 defect's opposite result in
  the recreated org — the create entry point works here.)
- `/lightning/cmp/c__customerduplicates` opens the cleanup page: headline `Customers that probably belong together`,
  bounds `2000` and `50` printed, `Nothing is merged` present, business pair rows linkable as
  `United Oil & Gas, UK`, `United Oil & Gas, Singapore` (trio members ⇒ 3 pair rows).
- Verified locators (one per element): `getByRole('textbox', { name: 'Customer name' })`,
  `getByRole('textbox', { name: 'City' })`, `getByRole('textbox', { name: 'Website' })`,
  `getByRole('button', { name: 'Save customer anyway' })`, page texts `Probable duplicates found` /
  `No probable duplicate found` / `Saved:` — all already proven by the SCRUM-497 spec, reused here.

## Apex gate (mine, 16:53–16:56)
- `scripts/apex-gate.sh --base origin/master --tests SCRUM497ControllerTest,SCRUM497ReportTest,SCRUM497GuardImportTest,SCRUM497DuplicatePairTest,SCRUM497DuplicateFlsTest,SCRUM497TesterRulesTest,SCRUM497TesterAccessTest,SCRUM497TesterCleanupTest`
  → `scratch/apex-gate-scr502-tester1.json`: **APEX GATE: green — validate, in sync, run**; Outcome Passed,
  **36 tests, Pass Rate 100 %, 0 failures**, Test Run Id `707WU00001Y9tDL`, 14 758 ms, org-wide coverage 87 %,
  `AccountDuplicateController` 97 %.
- Named methods that carry the SCRUM-502 criteria (`SCRUM497ControllerTest`):
  `createRecord_websitePair_warnsAndSaves_neverBlocking` 509 ms,
  `createRecord_namePairMuellerMueller_oneWarningAndSaved` 605 ms,
  `createRecord_stranger_getsNoWarning_andIsSaved` 553 ms,
  `cleanupList_printsItsOwnBounds` 82 ms, `cleanupList_listsTheBusinessPair_countsTheFixturePair` 932 ms,
  `precheck_findsTheUmlautPair_andSavesNothing` — plus `SCRUM497GuardImportTest` (import not interrupted).

## Delta shape (git diff origin/master...5abe971)
- `AccountDuplicateController`: the 4-arg `precheck(..., platformAlerts)` overload is DELETED, the 3-arg
  `@AuraEnabled precheck` is now the shipped entry point, and `createRecord(name, city, website)` returns
  `rows/id/saved/name` with `Database.DMLOptions dml; dml.DuplicateRuleHeader.allowSave = true; Database.insert(one, dml)`.
- `lwc/customercreate/customercreate.js`: `PLATFORM_ALERT_ORIGINS`/`platformAlerts` deleted; precheck → render → createRecord.
- No new field, no Permission Set, no layout change ⇒ criterion "rights unchanged" testable by census.

## Open items at this point
- The entry-point E2E (`SCRUM-502-warning-per-rule.spec.ts`) is being run now.
- Edit-path criterion ("same check applies to a new value edited on the object home") not instrumented yet.

## Create-page DOM dump (probe `_probe502f.spec.ts`, 18:2x, scratch/probe502f-dump.json)
- Header `Wahrscheinliche Dublettes for the typed customer`; warning sentence
  `Probable duplicates found — review them, then save anyway if they are different customers.`
- Rule-B candidate (TEST-SCRUM502-R4 / Testcity / http://www.uos.com) renders THREE rows, one per trio member,
  each an `<a href="…my.salesforce.com/001WU…">` — 3 distinct record ids. Row columns:
  `Existing customer | Same normalised name / city / website | Rule`; rule column reads `WEBSITE`.
- Negative wording on a non-matching candidate: `No probable duplicate found` (probe502d, 17:5x).
- Locator lesson: `locator('a[href]').filter({hasText: name}).getAttribute('href')` TIMES OUT on these anchors
  (actionability never settles inside the LWC); `locator('a[href]').evaluateAll(…getAttribute('href')…)` reads
  them. Navigate with `page.goto(href)` and assert `page.url()` contains that record id.

## Census read 2026-12-03 18:2x (read-only, for the coverage table)
- Test-Org: 325 Accounts, 8 Users, 182 PermissionSetAssignment rows. Per user: Admin 76,
  devops-agent@cline.test 93, the six system users 1-4 each — sum 182. So `AssigneeId` rows exist
  for EVERY user; an assertion "0 PSA per user" is wrong, the falsifiable measure is the org-wide census.
- Test-Org has NO Mueller/Müller Account (LIKE 'Mueller%' = 0, LIKE 'Müller%' = 0) — the Rule A pair
  is MY fixture (TEST-502-Mueller GmbH + TEST-502-M\u00fcller GmbH, same BillingCity 'Testcity'),
  not business data. The Apex pair test builds its own pair the same way.
- Test-Org HAS the uos.com trio: 3 Accounts with Website 'http://www.uos.com' (United Oil & Gas Corp. New York,
  , UK no city, , Singapore) = 3 pairs by Rule B — the create page warns all three (probe502f dump, 3 anchors).
- Prod-Org (read-only): 13 Accounts, 3 of them on 'http://www.uos.com' (the trio, PO's number reproduced),
  0 names like Mueller/Müller ⇒ the Prod Rule-A row matches ZERO records ⇒ untested there, covered by the
  Test-Org fixture pair. Prod 9 Users, 211 PSA rows.

## Defect on the create path (probe502g/h, reproduced 3x, story head bc3490e)
- /lightning/cmp/c__customercreate after 'Save customer anyway' prints
  "The customer could not be saved." for a warned candidate AND for an unmatched candidate.
- The record landed every time: SELECT COUNT() FROM Account WHERE Name='TEST-SCRUM502-R4' -> 1
  (fresh id 001WU00002NK6ChYAL); TEST-SCRUM502-HP-A -> 1; TEST-SCRUM502-HP-B -> 1.
- Cause at source: AccountDuplicateController.createRecord returns keys rows/id/saved/name
  (grep classes/AccountDuplicateController.cls -> m['saved']); customercreate.js reads
  res.created === true (grep lwc/customercreate/customercreate.js -> res.created) -> undefined -> failure branch.
- Regression for the shipped SCRUM-497 E2E: master tests/e2e/SCRUM-497-customer-duplicates.spec.ts:216
  asserts toContain('Saved:') -> red on this head.
- Expected wording: a save confirmation naming the saved record, because the record is stored.
