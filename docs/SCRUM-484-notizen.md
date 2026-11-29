# SCRUM-484 — Notizen (Developer, 2026-11-28/29)

Verified facts — each with the command that produced it.

- `Layout WHERE TableEnumOrId = '<ObjektaApiName>'` answers 0 for a CUSTOM object even when the layout exists.
  After the deploy the query `SELECT Id, Name, TableEnumOrId FROM Layout WHERE Name IN ('Fallback Person Layout','Handover Trail Layout')`
  returned 2 rows with TableEnumOrId = 01IWU00000CUFQw2AP / 01IWU00000CUFQv2AP (15-char object Ids).
  => the absence test in the bug report cannot prove presence; measure via the UI or by Name.
- `sf data query -t --query "... FROM ListView"` -> `Error: sObject type 'ListView' is not supported.`
  Read the list view back with `sf project retrieve start --metadata "ListView:SalesDepartureHandover__c.My_Handovers"`.
- The org normalises ListView `<columns>` to the BARE field name: deployed `SalesDepartureHandover__c.From_User__c`,
  Retrieve returns `From_User__c`. The repo must carry the Retrieved version, otherwise the gate's in-sync stage
  answers "Test-Org holds a different version" and stays red (commit 83746f2 carries the retrieved file).
- A Lightning ListView cannot filter a User lookup on the running user: `$User.ID` is only valid in
  Mobile Configuration filters. House pattern (SCRUM-432, Case.Wiedervorlage_Heute_Offen__c): read-only
  Checkbox formula `To_User__r.Id = $User.Id`, ListView filters on that field. Formula fields do not go into a page layout.
- SDR refuses an XML comment before the root element in Field/ListView files
  (`Component conversion failed: Invalid XML tags or unable to find matching parent xml file`); house files have none.
  Comments inside `<Layout>`/`<PermissionSet>` files are fine (they are placed after the declaration by the house, too).
- The PermissionSet schema is ORDER-sensitive: a `<fieldPermissions>` block after `<tabSettings>`/`<label>` is rejected
  (`Element fieldPermissions is duplicated at this location`). Put it directly behind the last existing fieldPermissions,
  before `<objectPermissions>`.
- `deploy validate` exits 0 even when it failed => never chain `validate && deploy`; read the report.
- ListView metadata carries no sort element in this org (no house list view and no Retrieved list view has one),
  so "newest first" is not fixable in a list view — it would need a Report.
- Manifest `manifest/scr484-ui.xml` (explicit <members> per component, house scr472-phase2 shape): deploying these files
  by `--source-dir` deploys nothing for metadata and then the in-sync stage goes red.

Deploy: `sf project deploy start -x manifest/scr484-ui.xml --test-level NoTestRun --target-org Test-Org` —
Created My_Handovers (ListView), both Layouts, the formel field; Changed SCRUM483_Handover_Log.
Branch feature/SCRUM-483-departure-handover (PR #206), head 83746f2; gate green 11/11, org coverage 67 %.

## Tester re-check 2026-11-29 (AC3/AC8 against head 423e48b) - still red, both causes measured

- Apex gate on this head: green, 15 tests, Pass Rate 100 percent, Test Run Id 707WU00001XGmn4
  (bash scripts/apex-gate.sh --base origin/master --tests SalesDepartureHandoverTest,SalesDepartureHandoverFlsTest,Scr483TesterRegressionTest,Scr483TesterFallbackFlsTest).
- SELECT COUNT() FROM SalesDepartureHandover__c -> totalSize 0 after that run (the e2e afterAll sweeps
  TEST-SCRUM483-E2E rows; the object holds no rows outside fixtures).
- AC3 "the session user reads the row, enters the successor, saves, and the value persists after reload":
  still fails at record-page.ts expectFieldVisible, getByText('Fallback-person') not found (15000 ms).
  aria snapshot of the SAME page: the Details tab holds ONLY Fallback-Nr. FALLBACK-0010, Owner, Created By,
  Last Modified By, and the section heading reads "Handover-Fallback-Responsibility" -> the record page
  renders the object's PRE-EXISTING layout.
- Cause measured: SELECT Id, Name, TableEnumOrId FROM Layout WHERE TableEnumOrId IN
  ('01IWU00000CUFQw2AP','01IWU00000CUFQv2AP') -> 4 rows, TWO layouts per custom object:
  Handover-Fallback-Responsibility Layout 00hWU00000b8scEYAQ (old, the one rendered) + Fallback Person Layout
  00hWU00000bA0UUYA0 (new, ignored); Austritt-Uebergabe Layout 00hWU00000b8scDYAQ (old) + Handover Trail Layout
  00hWU00000bA0UTYA0 (new). A second layout per custom object does not change the record page.
- AC8 "the tab opens for the session user and the row shows German labels and the real persons": fails at spec
  :294 expect(snap).toContain('devops-agent'). Assertions BEFORE it pass: nav label Austritt-Uebergaben visible,
  getByRole('row') count > 1 (rowCount == trailOrgCount + 1 == 2) -> the row renders; the page-level ariaSnapshot()
  returns the shell without the row text. Not filed as a product defect: the row is in the accessible tree,
  the assertion route is wrong.
- Unverified, stated as such: the German column labels inside My_Handovers were never read from a rendered page.
  Field labels from the branch's field-meta: From_User__c=Gibt ab, To_User__c=Uebernimmt,
  Handed_Over_At__c=Uebergab at, Accounts_Handed_Over__c=Customers uebergeben, Status__c=Status.

## Round 2 (2026-11-29, after the Tester measured the record page)

- A custom object created in the org ALREADY has a default layout. Deploying a new `Layout` for that object
  adds a SECOND layout; the record page renders the pre-existing one, the new one is ignored.
  Measured: `SELECT Id,Name,TableEnumOrId FROM Layout WHERE TableEnumOrId IN ('01IWU00000CUFQw2AP','01IWU00000CUFQv2AP')`
  returned 4 rows before, 2 after (one per object).
- For a CUSTOM object `Layout.TableEnumOrId` holds the 15-char object Id, never the API name — so
  `TableEnumOrId = '<ObjektaName>__c'` answers 0 even when the layout exists.
- Fix route that worked: retrieve the rendered layouts, merge the items into them (house ADR-7: the repo file
  comes from Retrieve), deploy via manifest, and delete the duplicates with
  `sf project delete source -m "Layout:<Name>" -r --target-org Test-Org` (the `-t` flag fails:
  `NonSourceTrackedOrgError - This org does not have source tracking`).
- Layout section style `TwoColumnsTopToBottom` takes exactly two `<layoutColumns>`; a third block is rejected
  (OwnerId moved into column 2 instead).
- Head de56d69; gate green 11/11 again (Apex untouched).

## Round 2 (2026-11-29, head de56d69 -> b5c1c05 -> spec head fc85e4e) - the layout fix changes both measurements

- Org now has ONE layout per object: `sf data query -o Test-Org -t --json -q
  "SELECT Id,Name,TableEnumOrId FROM Layout WHERE TableEnumOrId IN ('01IWU00000CUFQw2AP','01IWU00000CUFQv2AP')"`
  -> 2 rows (`Austritt-Uebergabe Layout` 00hWU00000b8scDYAQ / SalesDepartureHandover__c 01IWU00000CUFQv2AP,
  `Handover-Fallback-Responsibility Layout` 00hWU00000b8scEYAQ / SalesHandoverFallback__c 01IWU00000CUFQw2AP).
  NOTE: `sf data query` needs `-t` for Layout and ListView alike — plain `data query` says
  `INVALID_TYPE: sObject type 'Layout' is not supported`, and `ListView` has NO `TableEnumOrId` column at all.
- AC3 failure MOVED: `getByLabel('Fallback-person', {exact:true})` resolves to 2 nodes (label + input),
  so the shared helper's `toHaveCount(1)` guard in record-page.ts cannot bind an input on a page that
  shows BOTH SCRUM-483 fields. Spec now clicks the field's own `Edit Fallback-person` button and takes
  the first labelled input; the SOQL read-back below (Fallback_User__c == otherUser.Id AND
  Deputy_Name__c unchanged) is the falsifier against binding the wrong field.
- AC8 row CONTENT is unreachable via `page.ariaSnapshot()` AND `page.locator('body').ariaSnapshot()`:
  both return the shell (stops at the global header). Rows ARE reachable via `page.getByRole('row')`
  (count 2 with one seeded row); row text must be read from the row locators (innerText + ariaSnapshot,
  capped 20 s).
- Org field labels for the trail object, read back with
  `sf sobject describe -o Test-Org -s SalesDepartureHandover__c`:
  From_User__c="Gibt ab", To_User__c="Uebernimmt", Handed_Over_At__c="Uebergab at",
  Accounts_Handed_Over__c="Customers uebergeben", Open_Opportunities_Handed_Over__c="Open Opportunities uebergeben",
  Closed_Opportunities_Kept__c="Closed Opportunities kept", Target_Rule__c="Target-Rule", Note="Note" (Info__c),
  Status="Status" (picklist values Done/Blocked/Failed), Name="Lauf-Nr.", Ist_Meine_Uebertragung__c="Ueberblick: meine Uebertragung".
  `My_Handovers` columns (branch, retrieved bare form): From_User__c, To_User__c, Handed_Over_At__c,
  Accounts_Handed_Over__c, Open_Opportunities_Handed_Over__c, Closed_Opportunities_Kept__c, Target_Rule__c,
  Status__c, Info__c — 9 columns, no sort element (the developer's `newest first` gap).

## Round 2 outcome (2026-11-29, spec head 4f5c3e0, run 11:04) - 1 passed / 1 failed

- smoke green first: 2 passed (17.3 s), session OK.
- AC8 now PASSES on `/lightning/o/SalesDepartureHandover__c/list?filterName=My_Handovers` (1.4 m).
  Header row (row-locator aria_snapshot): Lauf-Nr./"Gibt ab"/"Uebernimmt"/"Uebergab at"/
  "Customers uebergeben"/"Open Opportunities uebergeben"/"Closed Opportunities kept"/"Target-Rule"/
  "Status"/"Note"/Action; data row: devops-agent links x2, 3, 2, 1, Fallback, Blocked,
  TEST-SCRUM483-E2E trail. rowCount 2 == trailOrgCount 1 + 1.
- AC8's DEFAULT view is a separate finding: `?filterName=Recent` ignores the ListView; its header is
  `Row Number | Lauf-Nr. | Action` and its only data row carries the `HANDOVER-0019` link alone.
  So the office reaches the German overview only by the named filter.
- AC3 read-half VERIFIED in the UI: the Details tab now shows
  `Note` = textbox "TEST-SCRUM483-E2E config row" and `Fallback-person User` = combobox "devops-agent".
  AC3 enter-half NOT VERIFIED: the combobox is `<input readonly role="combobox" aria-haspopup="listbox"
  aria-expanded="false" placeholder="Search People..." data-value="devops-agent">`; `locator.fill()`
  is refused ("element is not editable", 56 retries), and after `click()` + `keyboard.type("Osmani Meerwais")`
  the failure-time page snapshot still shows `combobox "Fallback-person": devops-agent` with only
  `button "Clear Fallback-person Selection"` and no offered option, so `getByRole('option', /Osmani/i)`
  found nothing (15000 ms). Panel IS in edit mode (`button "Cancel"`, `button "Save"` present).
  Second correction attempt reached on this artifact -> stopped running, measured the DOM instead.
- Org after the run: `SELECT COUNT() FROM SalesDepartureHandover__c` 0, `SalesHandoverFallback__c` 0
  (the spec's afterAll swept the TEST-SCRUM483-E2E namespace).

## Round 3 (Developer, 2026-11-29 11:20 - measured, nothing deployed)

- The object nav CANNOT be pointed at a named list view by metadata. `CustomTab` has no `listName`
  element: `sf project deploy validate -x manifest/probe.xml --test-level RunRelevantTests --target-org Test-Org`
  answers `Error parsing file: Element {...}listName invalid at this location in type CustomTab` at line 5 (and at
  line 6 when moved after `<motif>`) — job 0AfWU00000dV4SH0A0. The org's own tab metadata for both handover objects
  (retrieved with `--metadata "CustomTab:SalesDepartureHandover__c"`, same for `CustomerTransfer__c`) holds only
  `customObject` and `motif`. So `?filterName=<ListView name>` is a navigation route, not a nav default.
- Active `User` records in Test-Org (measured: `SELECT Id, Name, Username FROM User WHERE IsActive = true` -> 8 rows):
  the human is `Meerwais Osmani` 005WU000017tBhRYAU, the agent user is `devops-agent` 005WU000017tEKLYA2.
  No active User Name STARTS with "Osmani" — the Lookup picker offered no option when the Tester typed
  `Osmani`, which is consistent with a name-prefix search (the prefix behaviour itself is UNVERIFIED,
  the Name list is the measured part).
- Apex untouched this round; the Tester's gate on head 9d4182d (15 tests, Pass Rate 100 %, Run Id
  707WU00001XGmn4) still describes the branch: no production component was changed after 423e48b except
  the two merged layouts (de56d69) and docs.

## Round 4 (Developer, 2026-11-29 ~11:55 - the Report + the User grant)

- A Report on a CUSTOM object needs a custom ReportType (house `reportTypes/SCRUM417_OpportunityHistory.reportType-meta.xml`).
  Deployed pair: `reportTypes/SCRUM483_Meine_Uebergabes.reportType-meta.xml` (baseObject `SalesDepartureHandover__c`)
  + `reports/Sales/SCRUM483_Meine_Uebergabes.report-meta.xml`, manifest `manifest/scr484-ui-round4.xml`
  -> validate `Successfully validated` (0AfWU00000dV5kv0AC after two rejected reportType probes), deploy 1 Changed + 2 Created.
- reportType tokens measured against the validator: bare `SalesDepartureHandover__c` and `SalesDepartureHandover__cList`
  -> `invalid report type`; `CustomEntity$SalesDepartureHandover__c` resolves but the deploy answers `Report is Obsolete`;
  the created type `SCRUM483_Meine_Uebergabes__c` validates. The org names the type WITHOUT `__c`
  (retrieve `ReportType:SCRUM483_Meine_Uebergabes` works, `...__c` answers `cannot be found`), while the Report file keeps `__c`.
- The org DROPS `<object>User</object>` from a PermissionSet: repo carries the entry in `SCRUM483_Fallback_Config`
  (deploy job 0AfWU00000dV5xp0AC, `Changed`, 0 component errors) and in `SCRUM483_Handover_System`, but the retrieved
  org files list only Account / Opportunity / SalesDepartureHandover__c / SalesHandoverFallback__c. So the Architect's
  User grant is a NO-OP in this org; picker candidate visibility is not FLS-governed there. Two artefacts, same shape.
- The org adds `<params><name>co</name><value>1</value></params>` to a new Report; the repo now carries the retrieved
  (org-normalised) Report file (commit a909766), same house pattern as `Offene_Werte_Verlauf`.
- APEX GATE green on head a909766: 11/11, Outcome Passed, Pass Rate 100 % (Apex classes untouched since 423e48b).
- Trail rows in Test-Org after the Tester's afterAll sweep: `SELECT ... FROM SalesDepartureHandover__c` -> 0 records.

## Round 5 (Developer, 2026-11-29 ~12:55 - SCRUM-485: the AC4 method never ran)

- The class declared 12 test methods, `scripts/apex-gate.sh` ran 11: `noManagerNoFallback_and_missingMappingRow_stayBlockedAndVisible`
  had no `@isTest` (the annotation above the T3 banner belongs to `moveRefused_...`). RunSpecifiedTests answered
  `Method ... does not exist in the apex class 01pWU00000Tpn9GYAR` - a skipped method is silent in the summary.
- With `@isTest` added, the targeted run failed (measured, Test Run Id 707WU00001XI2BG, Fail 6907 ms):
  `MIXED_DML_OPERATION ... SalesDepartureHandover__c, original object: PermissionSetAssignment` at
  `SalesDepartureHandoverService.logRow:271` <- `SalesDepartureHandoverScheduler.execute:67` <- test line 842.
  So the offending DML is inside the CALLED class: moving the `update new List<User>{...}` was neither needed
  nor possible (INACTIVE_OWNER_OR_USER / INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY), the FIX is to move the
  CALL: `System.runAs(runner) { new SalesDepartureHandoverScheduler().execute(null); }` inside the same Test region.
- Targeted re-run after the move: Pass 7247 ms. Full delta gate on head 6b797af:
  `Succeeded - tests 12/12, 0 failed, 0 component error(s)`, `Tests Ran 12, Pass Rate 100 %`, APEX GATE: green.
- AC4/AC10/AC12 assertions now execute (the AC10 "owns nothing -> no row" half and the AC12 mapping-missing half are
  asserted in this method, so all three ACs get a verdict for the first time).
