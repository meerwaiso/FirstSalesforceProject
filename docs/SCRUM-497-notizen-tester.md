# SCRUM-497 Tester notizen

Measurement log for the Tester pass. One line per hard-won fact; the command that
produced it is named. Read this file first after every compaction.

## Ticket state / handoff facts (read back, not recalled)
- Ticket SCRUM-497: status `Testen`, assignee `tester-agent` (read back via jira_get_issue fields=status,assignee, 2026-12-01).
- Branch `feature/SCRUM-497-customer-duplicate-warning`, head `6a79822` (pushed by Developer, approved by Architect).
- PR #229. Worktree used: `FirstSalesforceProject/wt-scr497` (the Developer's, already on the ticket branch; I did not create a second one because git refuses two worktrees per branch).

## Org read-backs by me (Test-Org, 2026-12-01)
- `sf data query --use-tooling-api "SELECT DeveloperName, Type, ManageableState, MasterLabel FROM FlexiPage"` -> 11 FlexiPages, exactly one RecordPage (`BetreuungsuebergabePage`, User), two SCRUM-497 AppPages: `Customer_Duplicate_Overview` (= "Kunden-Dublettes-Uebersicht"), `New_Customer_checked` (= "New Customer (checked)"), both `unmanaged`. No `Duplicate_Check_Before_Save` -> matches the Architect's round-3 read.
- `sf data query --use-tooling-api "SELECT Name, BillingCity, Website FROM Account WHERE Name LIKE 'TEST-SCRUM497%'"` -> **0 records**. No SCRUM-497 fixtures exist in the org, so every name-rule criterion (AC2/AC6) needs fixtures I seed myself.
- WebLink read-back pending (query with `Protected` rejected: `unexpected token: 'Protected'`; retry without it).

## Expected counts handed to me (must travel into the coverage table, PO comment 24143 / Architect 24144)
- Live Test-Org: 324 Accounts, 11 with BillingCity, 25 with Website.
- Deployed `cleanupList()` (Architect probe 17:30): **3 rows listed, all `WEBSITE`** = United Oil & Gas Corp. <-> UK <-> Singapore; `fixtureRows` 3155 counted not listed; `fixtureFamilies` e2e, probe, tempfirma, test; `truncated=false`; limit 2000 / maxBucket 50; NAME_CITY 0, NAME_NO_CITY 0 business pairs.
- Developer's round-3 figures (2000 rows / 81+1919 / truncated=true) do NOT reproduce on this head - report the Architect table, and never a row count as a pair count.
- 8 Users; 0 of 95 repo Permission Set files grant Account object-level rights (CRUD = OWD only).
- Rule A (name+city) live = 0 pairs. The "1 pair" the Developer measured is wrong: UOS Corp (New York) and UOS Singapore have different cities, that pair is a WEBSITE pair.
- Rule C live = only another ticket's fixture pair (PROBE-384-AC2), business count 0.

## AC list (13 criteria, ticket comments 24125/24126/24127 + PO 24142)
AC1 pre-save warning + name/city/website + link | AC2 name variants Mueller/MUELLER/extra space | AC3 website rule | AC4 negative 0 hits | AC5 never blocks + existing fields unchanged | AC6 same check on edit, self never listed | AC7 import stays whole, N/summary X flagged (X>0) | AC8 cleanup list + link + >=1 real pair measured | AC9 nothing automatic | AC10 rights unchanged (10a measured 8 Users, 10b UNTESTED) | AC11 reachability both halves | AC12 link target must be opened | AC13 cleanup list = 3 business pairs.

## Measured this pass (2026-12-01, commands named)
- **An Apex test run sees only the records the test itself inserts.** `AccountDuplicateController.cleanupList()` inside a test returned `scanned=0` (run `707WU00001XkO5W`), while the same call outside a test scanned 324. So AC13's LIVE counts must be measured in an execution context (`sf apex run` / the AppPage in a session), never inside `@isTest`; the gate test covers the mechanism on inserted fixtures.
- Apex compile fixes that cost real iterations: `Field` is not a usable type (`Invalid type: Field` - use the token form `Account.BillingCity.getDescribe().isAccessible()` inside `System.runAs`); a test class needs the house header `@isTest` + `private class X {`, otherwise "Defining type for IsTest methods must be declared as IsTest"; single-quoted assertion strings must not contain an apostrophe (`ticket's` -> "Variable does not exist: ticket").
- Deploy form that works for the three tester classes: `sf project deploy start --target-org Test-Org --test-level NoTestRun --json -x scratch/md497.xml` -> `Succeeded`, 0 errors, 3 components OK. `--metadata ApexClass:...` alone returned status Failed / 0 components (bad invocation).
- Gate form that works: `bash scripts/apex-gate.sh --base origin/master --tests SCRUM497TesterRulesTest,SCRUM497TesterAccessTest,SCRUM497TesterCleanupTest --out scratch/apex-gate-testerN.json` (the script takes `--out`, not `--json`).
- Budget: `ApexTestQueueItem WHERE CreatedDate = LAST_N_DAYS:1` -> 431 rows in the window (of ~7500/24 h).
- **AC12 measured negative:** in the shared session `/lightning/c/Customer_Duplicate_Check` and `/lightning/c/Customer_Duplicate_Check.app` BOTH land on `/lightning/page/home` (probe497b, `_probe497b.spec.ts`). The route derived from the DeveloperName does not serve the AppPage, so AC12/AC11 cannot pass on that URL - the Custom Link target has to come from clicking the Action in the session.
- WebLink URL is NOT readable from the CLI: `sf project retrieve start --metadata "WebLink:Account.*"` -> "Entity of type WebLink named Account.* cannot be found"; no `*.weblink-meta.xml` exists in the repo (the two Custom Links live only in the org Setup); `SELECT ... FROM Field WHERE CompoundName='Account'` via `--use-tooling-api` returns no rows. So the URL can only be proven by navigating the Action in a real session.
- Record page buttons measured (probe on Account `001WU0000242xNLYAY`): "Show more actions" plus record-level "Show Actions" - the Action labels themselves are read after expanding (see probe497c).

## Measured in the second half of the pass (2026-12-01, after 18:30)
- **Deployed cleanup engine, own context** (`sf apex run --file tests/e2e/probes/SCRUM497CleanupRows.apex`, 18:32): `scanned=325`, rows **3 all reason=WEBSITE** — United Oil & Gas Corp.↔UK, Corp.↔Singapore, UK↔Singapore; `fixtureRows=3155` counted NOT listed; `truncated=false`; `limit=2000`; `maxBucket=50`. Links come out as `https://resourceful-bear-...-dev-ed.trailblaze.my.salesforce.com/001WU...` (bare Id on the *server* host, no /lightning/).
- **AppPage routes, measured in the session** (`_probe497h.spec.ts`, 18:4x): `/lightning/c/Customer_Duplicate_Overview` AND `/lightning/c/Customer_Duplicate_Overview.app` both end at **title "Home | Salesforce", body = Seller Home** (not `/lightning/page/home`). Same for `New_Customer_checked`. So neither AppPage is reachable for the session user, and the "is it home?" check has to test the *title/body*, not only the URL marker — the Sales Home landing contains recently-viewed records ("United Oil & Gas, UK", "TEST-SCRUM497-UI-CREATED"), which is what contaminated the AC13 row readings earlier.
- **Custom Links**: `SELECT Name, LinkType, OpenType FROM WebLink WHERE EntityDefinitionId='Account'` (--use-tooling-api) → 3 rows: `Billing` (openType newWindow, other ticket), `Open_Duplicate_Check_Page` (url/replace), `Open_Kunden_Dublettes_Uebersicht` (url/replace). The story's two must be filtered by name (`/duplic|dublett/i`) — a `links.length === 2` assertion on Account is wrong.
- **AppPage census** (`SELECT DeveloperName, MasterLabel, Type, ManageableState FROM FlexiPage` --use-tooling-api → 11 rows): story's two are `Customer_Duplicate_Overview` / "Kunden-Dublettes-Uebersicht" and `New_Customer_checked` / "New Customer (checked)", both **AppPage, unmanaged**. `FlexiPage` has NO `Name` column (INVALID_FIELD at column 8) — the Architect's column list (DeveloperName, Type, ManageableState, MasterLabel) is the working one.
- **Users** (`SELECT Id, Username, Alias FROM User`): 8 Users; session user is `devops-agent@cline.test` / Alias **devo** — a NON-admin (System Administrator is `MOsma`). `PermissionSetAssignment` query → **0 rows org-wide**: no permission set is assigned to anybody, which is why the two WebLink fields (Custom Links are fields on Account) are invisible for `devo`.
- **AC11 measured negative**: on the record page of `United Oil & Gas Corp.` with "Show more actions" clicked, the visible action labels contain New Contact / New Case / Change Owner / Edit / Follow / Log a Call etc., and **neither Custom Link name appears** (`Open_Duplicate_Check_Page`, `Open_Kunden_Dublettes_Uebersicht`); 0 duplicate-ish anchors in 54 anchors.
- `sf data query --use-tooling-api` FAILS for plain sObjects (`SELECT Id FROM Account WHERE Name='United Oil & Gas Corp.'` → Command failed); it is only for Tooling entities (WebLink, FlexiPage, ApexTestQueueItem). Two helpers in the spec: `sfQuery` (plain) and `sfToolingQuery`.
- Apex cleanup test: `precheck(name, city, website)` on an ALREADY saved customer also returns the customer's own row (no selfId), and that row carries reason **NAME_NO_CITY** (identical name, blank city), not WEBSITE. Self-exclusion is only proven via `precheck(selfId)` in the create flow.
- Playwright TS: `page.url` is a METHOD here (`page.url()`); `String(page.url)` prints the function source and silently breaks URL assertions.
- Gate: `apex-gate.sh --base origin/master --tests SCRUM497TesterRulesTest,SCRUM497TesterAccessTest,SCRUM497TesterCleanupTest --out scratch/apex-gate-tester9.json` → **Outcome Passed, Tests Ran 10, Pass Rate 100%** (deploy `Succeeded`, 0 errors, 3 components).
