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
