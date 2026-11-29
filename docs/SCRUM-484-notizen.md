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
