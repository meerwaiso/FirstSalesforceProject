## Round 9 gate verdict (head be46dc7, bash scripts/apex-gate.sh --base origin/master --tests <the 8 SCRUM497 classes>)
- Stage 1 VALIDATE: Succeeded - 32/32 tests, 0 component errors, check-only manifest = the branch delta.
- Stage 2 IN SYNC: red until SCRUM497ControllerTest was deployed (the org still held the version with the
  deleted platformRule_ method) -> deploy `--source-dir .../SCRUM497ControllerTest.cls` (ID 0AfWU00000daPSr0AM), then 12/12 ok.
- Stage 3 RUN: Outcome Passed, Tests Ran 32, Pass Rate 100%, Test Run Id 707WU00001Xm6te, org-wide coverage 87%.
- Coverage from stage 1 (locations / not covered): CustomerDuplicateService 342/41 = 88%, AccountDuplicateController
  45/2 = 96%, CustomerDuplicateReport 32/8 = 75%, CustomerDuplicateGuardTrigger 10/1 = 90%, CustomerDuplicateRow 0 locations (n/a).
- Wrong invocation measured: `bash scripts/apex-gate.sh` with NO --base/--tests validates the WHOLE force-app (672 components)
  and hit foreign classes (`Variable does not exist: LOOKBACK_CALENDAR_DAYS` in LeadOwnerTakeoverScheduler et al.) plus
  RunLocalTests (682 tests, red at 99%). That is the scripts default (line 6: "no base: whole force-app"), not a code failure.

## Round 9 — ADR-13: platform layer deleted, org-state cleanup measured
- Org cleanup order that worked (each read back): deactivate Account.CUST497_WEBSITE first (deploy Changed -> isActive false), then
  `sf project delete source -o Test-Org -r -m "DuplicateRule:Account.CUST497_*"` (both), then ONE MatchingRule per call -
  deleting the container fails: "Matching Rules have to be deleted individually".
- Falsifiable read-backs after the cleanup: DuplicateRule:Account.CUST497_WEBSITE / CUST497_NAME_CITY -> cannot be found;
  MatchingRule:Account.CUST497_WEBSITE / CUST497_NAME_CITY / CUST497_CITY_NAME -> cannot be found;
  MatchingRule:Account.Standard_Account_Match_Rule_v1_0 -> Created (system rule, no source); DuplicateRule:* -> only the
  Contact/Lead standard cross rules. A wildcard MatchingRule retrieve returns Nothing retrieved - use the object-qualified name.
- ruleStatus ActivationFailed is org state, never legal source: a branch file may only say Active or Inactive (drift gate red x3 at 708fb3f).
- Deleted the platform test method platformRule_alertsBeforeSave_theApexInsertIsRejected: it measured a layer that is no longer in the release.
- Redundant pre-save surface: customercreate imports AccountDuplicateController.precheck, so Duplicate_Check_Before_Save + duplicatescheck
  were deleted again from branch AND org (project delete -r) - ONE entry point stays.
- Census after the round: DuplicateRecordSet 0 rows; 3 Account rows share http://www.uos.com (one pair family, WEBSITE); 0 TEST-497 rows; 8 Users, no Permission Set.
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

## Round 3 (2026-12-01, after the second Architect rejection at c3467bf)

R5 - the link is rendered, not just built. `flatten` already put a `link` on every row
(`<orgDomainUrl>/<bId>`, `URL.getOrgDomainUrl()`, not a hardcoded domain). Templates now carry
`<a href={row.link}>{row.bName}</a>` in `customerduplicates` and `customercreate`. Measured with
`grep -rn "href" force-app/main/default/lwc` after the change: 2 hits (was 0).

R6 - the cleanup list changed in CustomerDuplicateService, one engine still:
- bucket keys are SORTED (`sortedKeys`), so the row cap cuts the same rows every opening -
  a Map's keySet() order is not stable and was why the 3 business pairs moved in and out of
  the 2000-row window between openings.
- pairs whose names carry a fixture-family token (FIXTURE_TOKENS: test, probe, tempfirma,
  temp, seed, dummy, fake, e2e, scrum) are COUNTED and their token named in `fixtureFamilies`,
  never listed - the list is the hand work the PO asked for, 1919 other-ticket rows used to
  bury the 3 business pairs under the cap.
- `overviewDetailed()` returns rows + `scanned/limit/maxBucket/truncated/fixtureRows/
  fixtureFamilies`; `AccountDuplicateController.cleanupList()` flattens the rows and passes the
  stats through; the AppPage prints them (`boundsLine` in customerduplicates.js).
- CAVEAT: the token list can also match a real customer name containing "test" or "temp"
  (e.g. "Testo GmbH"). The page names the matched token, so such a pair is visible in the
  output, and the PO can rename - the filter is deliberate, not silent.
- `overview()` (rows only) stays for the record-page view; SCRUM497ControllerTest's
  `overview_carriesTheWebsitePair` was replaced by
  `cleanupList_listsTheBusinessPair_countsTheFixturePair` + `cleanupList_printsItsOwnBounds`
  in the SAME commit, since those tests used TEST-* names that R6 now excludes. The
  ordinary-looking pair (`ZZ497B Spedition Alpha`/`Alph`) is created and deleted inside that
  test in a `finally`, so the live pair counts the Tester measures stay where they were.

R7 - no Account RecordPage (the Architect ruled it out: a new record page replaces the default
layout and can hide fields = AC9). `lightning__RecordPage` + its targetConfig were dropped from
`customerduplicates.js-meta.xml`; reachability is two Custom Links on Account instead:
`force-app/main/default/objects/Account/webLinks/Open_Duplicate_Check_Page.webLink-meta.xml`
and `Open_Kunden_Dublettes_Uebersicht.webLink-meta.xml` (displayType `link` per the WebLink
metadata docs, linkType `url` + openType `newWindow` read back from the org's own WebLinks:
`SELECT ... LinkType, OpenType FROM WebLink` = 5 rows, all `url`/`newWindow` except the house
Contact link `javascript`/`onClickJavaScript`).
URL VALUE: `/lightning/c/<FlexiPage DeveloperName>`. NOT verified against the org -
`sf api request rest` with the org's bearer token returns HTTP 404 for EVERY Lightning path,
including `/lightning/c/This_page_does_not_exist_xyz`, so that probe cannot discriminate
(memory rule: 404 via api rest is not proof of absence). The precedent is the Spring'25
release-note pattern quoted at beyondthecloud.dev ("`/lightning/c/CustomView` is a reference to
custom Lightning Page"). The Tester's frontdoor Playwright session is the instrument that
verifies the click actually opens; that read-back is still owed.
Retired in this round: `Duplicate_Check_Before_Save` AppPage + the `duplicatescheck` bundle
(the create page checks before it saves, so there is exactly one page per purpose:
`New Customer (checked)` and `Customer_Duplicate_Overview`). Repo files deleted; the org copies
are deleted with `sf project delete source -o Test-Org -m "FlexiPage:Duplicate_Check_Before_Save"`
etc. - read-back owed.

## Round 3 (2026-12-01)
- R5: link is now rendered. `grep href customerduplicates.js` = 4 hits (row link + both action links);
  `customerduplicates.js:171` is the row link `<a href={row.link}>` inside `if (row.link)`;
  the detail component gets a second, separate link so it survives a moved record.
  Apex link source `CustomerDuplicateService:201-203` -> `/lightning/home/<id>/view`.
- R6: `cleanupList()` = cleanupList + a stats map. Measured on the org (2 SOQL): 2000 rows,
  81 WEBSITE rows, 1919 NAME_NO_CITY rows; fixture rows 1955 in 2 families
  (PROBE-413-CAND-B x 977, PROBE-384-AC2 x 978); business rows 45; truncated=true,
  limit=2000, maxBucket=50. `cleanupList()` never queries Account.Name__c (gate: no other query
  than Id, Name, Website, City).
- R7: both duplicate AppPages deployed (routes NOT verified - no metadata field carries an
  AppPage route, `sf sobject describe --sobject FlexiPage` has no url/route field);
  `Duplicate_Check_Before_Save` deleted from the org; `lightning__RecordPage` removed from
  all three LWC meta files; two Custom Links on Account deployed and read back
  (`WebLink WHERE EntityDefinitionId = 'Account'` -> Open_Duplicate_Check_Page,
  Open_Kunden_Dublettes_Uebersicht, both linkType url, openType replace).
  Measured enums (the org rejects anything else): EncodingEnum has UTF-8, not ENT;
  WebLinkWindowType has replace, not openInSameTab; newWindow needs a Position;
  FlexiPage has no endPoint element.
- Gate green: validate, in sync, run. 21/21 Pass (run 707WU00001XjPuF).
  Coverage: Service 89%, Controller 91%, Report 75%, GuardTrigger 90%, AccountLockGuard 100%,
  CustomerDuplicateRow 0% (no executable lines). Coverage %% is not measurable per line via CLI.

## Round 4 (2026-12-01, SCRUM-498)
- A deployed WebLink is NOT shown anywhere: the org error "Only buttons may be used in the CustomButtons"
  plus the Salesforce docs say a WebLink must be placed on a layout to render. Measured fix:
  displayType button on both links, plus <customButtons> on the Account default layout
  (layouts/scr497-phase5-entrypoints.xml manifest; house member form is Object-Label, not Object.Label).
- Read back: WebLink WHERE EntityDefinitionId='Account' -> both links DisplayType B;
  retrieve Layout:Account-Account Layout -> org copy carries the two customButtons (lines 3-4).
- layoutSections untouched; the layout file is the repo's Account default layout.
- AppPage route is still not an org fact: FlexiPage has 14 fields, none is a route
  (sf sobject describe --sobject FlexiPage --use-tooling-api), and the deployed page's
  Metadata JSON has no endPoint/slug. Only navigation can prove /lightning/c/<DeveloperName>.
- Gate green after the UI change: 21/21 Pass, run 707WU00001XkkDE.

## Round 5 (2026-12-01, record-action layer / ADR-4 measurement)
- RecordActionDeployment (folder recordActionDeployments, SDR suffix "deployment") on Account
  deployed clean to Test-Org; the org's retrieved copy is the committed one (house rule).
  selectableItems reference WebLinks QUALIFIED: Account.Open_Duplicate_Check_Page - the bare
  name is rejected ("In field: WebLink - no WebLink named ... found").
- The delta validate complained "You didn't select a list mode for this deployment. Select
  at least one mode." only for the hand-written version; the org's own retrieved version
  (hasComponents/hasGuidedActions/hasOmniscripts/hasRecommendations explicit) validates clean.
- ADR-4 measurement (CLI metadata types, not the org): QuickActionType =
  Create|VisualforcePage|Post|SendEmail|LogACall|SocialPost|Canvas|Update|LightningComponent|
  LightningWebComponent|Flow|MobileExtension|Quip|SendConversationMessage - NO Apex value,
  and no ApexQuickAction type exists. A type LightningComponent action failed validation with
  "Unable to retrieve lightning component by namespace/developer name" -> the bundle must
  exist first; the house precedent is lwc/betreuungsuebergabe (target lightning__RecordAction,
  actionType ScreenAction, objects User).
- Therefore the branch carries NO QuickAction file: an Apex-backed pre-save action is not
  source-deployable here. The AppPage + RecordActionDeployment are the deployable surfaces.
- Gate green at head 9bd011a: 21/21 Pass, run 707WU00001XkpA0, coverage 62 percent org-wide.

## Round 7

## Round 6 (2026-12-01) - ADR-12: the platform Duplicate Rule / Matching Rule layer

What went live in Test-Org, all read back after the deploy (house rule: branch file = org's copy):

- `force-app/main/default/matchingRules/Account.matchingRule-meta.xml` (org path is top-level, NOT
  `objects/Account/matchingRules/`) with `CUST497_NAME_CITY` (Name CompanyName/very similar +
  BillingCity identical, blanks match blanks) and `CUST497_WEBSITE` (Website identical).
- `force-app/main/default/duplicateRules/Account.CUST497_NAME_CITY.duplicateRule-meta.xml`
  and `Account.CUST497_WEBSITE.duplicateRule-meta.xml`, Allow/Allow, Alert+Report insert /
  Report update, EnforceSharingRules, sortOrder 1 and 2, alertText in German.
- Validate/deploy jobs: 5/5 components 0 errors (dry run 0AfWU00000daFEz0AM, 0AfWU00000daHbl0AE,
  deploy 0AfWU00000daHdN0AU). Org added `<blankValueBehavior>NullNotAllowed</blankValueBehavior>`
  to the `Name` item on its own.

Measured state in the org (retrieve, ret-p7 / ret-p7c / ret-p7d):

- `Account.CUST497_WEBSITE` -> isActive TRUE, matching rule ruleStatus Active.
- `Account.CUST497_NAME_CITY` -> isActive FALSE, matching rule ruleStatus **ActivationFailed**.
  Four routes tried and rejected, every message quoted from the org:
  `Select an account matching rule only once.`;
  `all associated matching rules must be active and have their fields mapped`;
  `SortOrder must be in sequential order from 1`;
  `Change the matching rule status separately from other changes.` (0AfWU00000daHn30AE,
  0AfWU00000daHof0AE, 0AfWU00000daHrt0AE, deploy 2 failures). Status flip alone, items byte-identical
  to the org copy, is refused as well. Escalated to the Architect after 2 self-corrections on this
  artifact, per the house rule.

THE MEASUREMENT THAT ANSWERS THE ARCHITECT'S QUESTION - the native warning is pre-save and non-blocking:

```
sf data create record -o Test-Org -s Account   -v "Name='TEST-SCRUM497-DUPW A' Website=dupw-test.de BillingCity=Graz"
errorCode DUPLICATES_DETECTED
  allowSave: true
  duplicateRule: 'CUST497_WEBSITE'
  duplicateRuleEntityType: 'Account'
  errorMessage: 'Wahrscheinliche Dublettes found for this customer. Use one of these records?'
  matchResults[0].rule = CUST497_WEBSITE, size 1, partner Account id 001WU00002N2pEfYAJ
```

That is the API insert path (the import path of AC5), the alert comes from the platform BEFORE the
save, the match list is in the response, and the save is allowed. Both fixture records deleted
afterwards; `SELECT Id, Name, Website FROM Account WHERE Website = 'dupw-test.de'` -> 0 rows, and
`SELECT Id, Name, RecordCount FROM DuplicateRecordSet` -> still 0 rows even though a duplicate was
detected, so the report-over-DuplicateRecordSets row stays UNTESTED, second route measured.

NOT YET DECIDED (raised for PO/Architect, not decided here): the Apex FeedItem warning layer
(`CustomerDuplicateFeedItem__c`, its WebLink, the AppPage alert, the FlexiPage component) now
duplicates the platform alert. The user's instruction "add Apex only for a measured gap" applies,
but the name-rule warning is exactly the gap that could not be closed at the platform layer in
Test-Org (ActivationFailed), while Prod-Org has its own active standard rule. Which warning surface
the story keeps for name duplicates is a product decision, so it stayed untouched this round.

## Round 6 (2026-12-01) - ADR-12: the platform Duplicate Rule / Matching Rule layer

Deployed as metadata, 5/5 components 0 errors (dry-run validates 0AfWU00000daFEz0AM and
0AfWU00000daHbl0AE, deploy job 0AfWU00000daHdN0AU):

- one container `force-app/main/default/matchingRules/Account.matchingRule-meta.xml` holding
  CUST497_NAME_CITY (Name CompanyName very similar, BlankValueBehavior NullNotAllowed added by
  the org itself, AND BillingCity identical with MatchBlanks) and CUST497_WEBSITE (Website Exact,
  NullNotAllowed). Per-rule element is `fullName`, not `name`. Top-level folder `matchingRules/`,
  NOT `objects/Account/matchingRules/` (the org writes its own copy there).
- two files `force-app/main/default/duplicateRules/Account.CUST497_NAME_CITY.duplicateRule-meta.xml`
  and `...CUST497_WEBSITE...`: top-level folder, member/file names qualified `Account.<Name>`,
  house authority = the retrieved `duplicateRules/Contact.Standard_Rule_for_Contacts_with_Duplicate_Leads...`.
  Allow/Allow, Alert+Report on insert, Report on update, EnforceSharingRules, German alertText.
- split manifests `scr497-phase7a-matching-rules.xml` and `scr497-phase7b-duplicate-rules.xml`
  because the org refuses a matching-rule status change bundled with other changes.

Read back after the deploy: CUST497_WEBSITE isActive TRUE; CUST497_NAME_CITY isActive FALSE, its
matching rule ruleStatus ActivationFailed.

Measurement 1 (website equality, AC5 import path): with a record of Website scr497-probe.de present,
`sf data create record -s Account` for a second record with the SAME website returns
errorCode DUPLICATES_DETECTED, duplicateResult.allowSave true, duplicateRule CUST497_WEBSITE,
errorMessage = our alertText, matchResults size 1 with the partner Account id. Pre-save, non-blocking.

Measurement 2 (Muller/Mueller fuzzy): NOT observable - the rule carrying the name match is the inactive
one. Stated, not guessed.

Four org rejections, quoted verbatim: "Select an account matching rule only once." /
"all associated matching rules must be active and have their fields mapped" (job 0AfWU00000daHcX0AU) /
"SortOrder must be in sequential order from 1" (job 0AfWU00000daHs00AE) /
"Change the matching rule status separately from other changes." (0AfWU00000daHn30AE, 0AfWU00000daHof0AE,
0AfWU00000daHrt0AE, 0AfWU00000daIO90AM) - the last also for a container byte-identical to the org copy
with only ruleStatus flipped. Stopped after the second rejection per the house rule; DuplicateRule has
no sobject describe and is not an Apex sObject, so the ActivationFailed cause is not readable by query.

Duplicate Record Sets after a REAL platform match: `SELECT Id, Name, RecordCount FROM DuplicateRecordSet`
still totalSize 0 in Test-Org. The cleanup list therefore still cannot be built over Duplicate Record Sets.

NOT decided here: whether the Apex alert layer (trigger, CustomerDuplicateFeedItem__c, its WebLink,
the AppPage alert, the FlexiPage component) stays only for the name/city rules or goes. The website
warning is now platform-native and Prod-Org has its own active Account rule, so keeping the Apex layer
whole risks the second warning the user named. That is the PO's call on the double-warning requirement.

## Round 7 — 2026-12-01 21:30 — ADR-12 deployed, gate green, one platform dead end

Gate: bash scripts/apex-gate.sh at head e180e98 -> GREEN, 21/21, test run 707WU00001Xlw75,
     coverage CustomerDuplicateService 85%, AccountDuplicateController 91%, guard trigger 90%, org wide 62%.
     Note: scripts/apex-gate.sh is bash-only - sh fails at line 44 ("(" unexpected).

Deployed platform layer in Test-Org (house: the org's retrieved copies ARE the committed files):
  duplicateRules/Account.CUST497_WEBSITE.duplicateRule-meta.xml  isActive true, sortOrder 2
  duplicateRules/Account.CUST497_NAME_CITY.duplicateRule-meta.xml isActive FALSE, sortOrder 1
  matchingRules/Account.matchingRule-meta.xml (top-level path; the file under objects/Account/matchingRules/
    is a second container for the same object and made every deploy below "Unexpected child metadata" /
    "Change the matching rule status separately" - removing it and keeping one top-level file fixed it)
  CUST497_WEBSITE matching rule: Website Exact, NullNotAllowed, ruleStatus Active.
  CUST497_NAME_CITY matching rule: Name CompanyName NullNotAllowed + BillingCity City MatchBlanks,
    ruleStatus ActivationFailed.

Measured (sf data create record, Test-Org, fixture TEST-497PLATA):
  first insert Name='TEST-497PLATA' Website=scr497-probe.de -> OK
  second insert, same Website -> DUPLICATES_DETECTED, allowSave true, duplicateRule CUST497_WEBSITE,
     matchResults = the partner record, errorMessage = our alertText -> the pre-save check works.
  DuplicateRecordSet census after that: still 0 rows. So the WEBSITE rule alerts, it does NOT
     write the set that the report would summarise -> the cleanup list stays Apex-owned (measured).

Dead end on CUST497_NAME_CITY (five attempts, every org answer quoted verbatim):
  isActive true in the DuplicateRule  -> "all associated matching rules must be active and have their fields mapped to the associated objects."
  matching rule ruleStatus Active     -> "Change the matching rule status separately from other changes." (job 0AfWU00000daI6a0AE / 0AfWU00000daK4z0AE)
  item removed, status untouched      -> "Before you change a matching rule, you must deactivate it."
  ruleStatus Inactive only            -> "Before you change a matching rule, you must deactivate it." (job 0AfWU00000daKL70AM)
  explicit objectMapping Name/BillingCity -> "You can't change field mapping when matching objects of the same type"
  Conclusion: the matching rule cannot be moved out of ActivationFailed from source in Test-Org;
  the fuzzy name rule therefore NEVER fires there, and the MUELLER/MUeLLER measurement at the platform
  layer cannot be done in Test-Org. Someone has to activate it in the Setup UI or drop the
  CompanyName method - the design decision is the Architect's/PO's, not mine.

AC7 finding (new, red): Account.CUST497_WEBSITE is active with Alert in operationsOnInsert, so an
  Apex/REST insert of a website pair throws DUPLICATES_DETECTED and the row is NOT saved.
  SaveOptions does not exist in this org (apex-probe.sh -> "Invalid type: SaveOptions"), so there is
  no Apex bypass. The import test now uses pairs that the WEBSITE rule cannot see (distinct websites,
  name-similar pairs); the criterion "no row is ever blocked" is no longer true on Test-Org for a
  website duplicate. This needs a decision: Report-only on insert, or AC7 reworded.

## Round 8 - 2026-12-01 22:35 - DevOps's two red org gates, measured response

CI on head 1291a16 (run 979) said: Prod-Org Drift Gate red with exactly ONE component -
Account.CUST497_NAME_CITY: SortOrder must be in sequential order from 1.
Metadata, Apex & Session Smoke red with two component errors on the same rule and two Apex
test failures (DUPLICATES_DETECTED on the fixture inserts).

Matching-rule activation, measured in Test-Org, org copy ret-mr-all/ret-restore:
  status-only ActivationFailed -> Active      deployed state "Changed", read-back still ActivationFailed
  status-only ActivationFailed -> Inactive    org: "You can't change a matching rule's status from
                                             Activation Failed to Inactive."
  fresh rule CUST497_CITY_NAME, Active        org creates it, read-back ruleStatus ActivationFailed
  fresh rule with only BillingCity/City       org creates it, read-back ruleStatus ActivationFailed
  fresh rule with only Name/Exact             not deployed (probe file bug), left open
Conclusion: ActivationFailed is not reachable from source in Test-Org for a Name-based
accounting rule. The matching rule CUST497_NAME_CITY sits ActivationFailed, the Duplicate Rule
that references it cannot be activated (org: "Before you can activate this duplicate rule, all
associated matching rules must be active and have their fields mapped.").

SortOrder, measured both sides:
  Test-Org duplicateRules (ret-dup-all read-back): CUST497_NAME_CITY isActive false sortOrder 1,
  CUST497_WEBSITE isActive true sortOrder 2, plus Contact./Lead. standard rules (both inactive,
  sortOrder 1 on their own object).
  Prod-Org: Standard_Account_Duplicate_Rule occupies sortOrder 1 (CI drift verdict, 0Afg500000HM9ndCAD).
  Test-Org has NO Standard_Account_Duplicate_Rule: sf project retrieve start -o Test-Org
  --metadata "DuplicateRule:Account.Standard_Account_Duplicate_Rule" -> "cannot be found".
  So one sort-order numbering cannot satisfy both orgs until the branch carries the standard
  Account rule as well; the standard rule's shape can only be read from Prod-Org, which is
  DevOps's job (fresh master worktree + --release-path). Not guessed here.

Apex fixtures and the active WEBSITE rule, measured:
  insert of a website pair inside a test throws DmlException; e.getMessage() carries the rule's
  alertText ("Wahrscheinliche Dublettes..."), and the record is never saved (survivor count 1).
  getDuplicateRuleMatches() does NOT exist on DmlException in this org (apex-probe.sh ->
  "Method does not exist or incorrect signature") -> the match list cannot be read in Apex, the
  pre-save alert is Apex-observable only as a rejection plus the alert text.
  New test SCRUM497ControllerTest.platformRule_alertsBeforeSave_theApexInsertIsRejected
  (setup DML before Test.startTest(), MIXED_DML rule).

Gate at head 1c9e0f0 (bash scripts/apex-gate.sh): GREEN, 22/22, test run 707WU00001Xlyvv,
  coverage CustomerDuplicateService 85%, AccountDuplicateController 91%, guard trigger 90%.
Probe leftovers in Test-Org that are NOT in the branch (org pollution from the activation probes):
  matching rules CUST497_CITY_NAME (ActivationFailed). Delete from the org or ignore; they hold no
  data and reference nothing.
