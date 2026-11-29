# SCRUM-457 — DevOps-Notizen (Prod release 29.11.2026)

Survives the compaction — read it first, whenever you land on this ticket again.

## Identity

- Release unit = SCRUM-457's Absence unit: `Absence__c` (object + 4 fields), `AbsenceSyncTrigger`, `AbsenceSyncHandler`,
  8 Account mirror/formula fields, the `Fehlzeit` section of the Account layout, the
  `Sales/Fehlzeiten_nach_Kunde` report, `SCRUM457_AbsenceRead/Write/Teamleitung`.
  `SCRUM457_DeputyAccess` does NOT ship (dropped in Test-Org — the branch has the file, the org never got it).
- Source of truth for the unit: branch `origin/feature/scr457-absence`, head `6f0a867`; its phase manifests `manifest/scr457-01..07`.
- Release branch `release/SCRUM-457-prod-release`, cut off `origin/master`. NOT a merge candidate.
- Prod release tag: `release/2026-11-29-SCRUM-457`.

## Measured facts (29.11.2026, own commands)

- `scripts/fls-check.sh Absence__c Start__c Prod-Org` → exists (Date), FieldPermissions granted by the 3 PS,
  **`PermissionSetAssignment` → nobody**. The FLS wall was live before the PS assignment.
  (Form: `fls-check.sh <Object> <Field> <orgAlias>` — the third argument is the alias, NOT `-o Prod-Org`.)
- Prod before the release: `ApexTrigger WHERE TableEnumOrId='Absence__c'` → 0, `ApexClass …AbsenceSync…` → 0,
  `PermissionSet WHERE Name LIKE 'SCRUM457%'` → 0. The release is a real missing step (the PO measured the same).
- Deploys (all `--test-level NoTestRun`, all `-o Prod-Org`):
  - `0Afg500000HGVeoAOB` — 22/22 components, 0 errors (manifest `manifest/scr457-prod-release.xml`).
  - `0Afg500000HGWYPCA5` — re-deploy of the same manifest from the release branch, 21/21, 0 errors.
  - `0Afg500000HGXz7CAH` — layout-only redeploy from the manifest `manifest/scr457-prod-layout-corrected.xml`.
- Pre-deploy metadata validate: `sf project deploy validate --manifest manifest/scr457-prod-release-metadata.xml -o Prod-Org -l RunRelevantTests --wait 40`
  → checkOnly true, 19 components, 0 errors, no testResults (manifest without Apex; a new Apex class can never pass check-only — coverage 0 % < 75 %).
- **Layout trap, measured**: the branch's `Account-Account Layout.layout-meta.xml` is from 31.10.2026 and does NOT contain
  `Company_Size__c` (SCRUM-476) or `Is_Key_Account__c` (SCRUM-471). Deploying it to Prod removed both from the live page:
  pre-deploy read-back 50 fields → post-deploy 49. Fixed by a redeploy built from the **live Prod blob**
  (`sf project retrieve start --metadata "Layout:Account-Account Layout" -o Prod-Org` in a worktree) + the `Fehlzeit` section
  inserted after the `Wartungsvertrag` section → 51 fields, `comm` diff vs pre-deploy shows only `Absence_Anzeige__c` added.
  Same trap class as the SCRUM-468 `Fehlzeit` note in `salesforce-deploy-diagnostics`.
- Prod read-backs after the release: `AbsenceSyncTrigger` present on `Absence__c`; 3 PS present;
  `PermissionSetAssignment` → 6 rows (`devops-agent@cline.de` + `meerwais.osmani.3ecaf61ebe28@agentforce.com`, 2 each);
  `SELECT Name, Absence_Anzeige__c, Absence_Start__c, Absence_Ohne_Deputy__c FROM Account LIMIT 2` → 2 rows, values empty;
  `SELECT Id FROM Absence__c` → 0 records in Prod.
  Note: `FieldDefinition WHERE EntityDefinition.QualifiedApiName='Absence__c'` answered 0 rows **while the fields exist** —
  `fls-check.sh` (which asks `FieldPermissions`) and a real SOQL read are the reliable read-backs for just-created custom fields.
- Prod Apex run (separate phase): `sf apex run test -o Prod-Org -l RunSpecifiedTests -t SCRUM457AbsenceSyncTest -y`
  → 15 tests, 14 Pass, 1 Fail, orgId `00Dg500000DkTtzEAF`, username `devops-agent@cline.de`, 16 s.
  Failure: `teamLeadRecordsAbsenceForAColleague` line 427 —
  `System.DmlException: Insert failed … MIXED_DML_OPERATION, DML operation on setup object is not permitted after you have updated a non-setup object (or vice versa): Account, original object: PermissionSetAssignment`.
  Cause in the class: `insert new PermissionSetAssignment(...)` (setup object) then `insert accts;` (Account = non-setup)
  outside `System.runAs`. Test-artifact defect → own Bug, Tester domain. NOT a feature defect.

## Decisions / traps for the next agent

- `Absence__c`, its trigger, handler and the PS exist in **Prod since this release**; SCRUM-457 was Erledigt but never released,
  which is why the SCRUM-487/488 Prod Drift Gate reddened on `Absence__c` (15 unresolved components, root `Absence_Dates_Ordered: Entity 'Absence__c' not found`).
- The unit is NOT on `master`. `manifest/scr457-prod-release*.xml` + this file are on `master`; the force-app content comes with the
  SCRUM-488 merge (Architect chain: 457 release → 488 merge → 487 merge).
- **For whoever merges/deploys the Account layout next:** use the Prod-Org layout blob (`retrieve start`), not the 31.10. branch blob —
  the branch blob drops `Company_Size__c` and `Is_Key_Account__c`.
- Org aliases: Prod-Org = `devops-agent@cline.de` (orgId 00Dg500000DkTtzEAF), Test-Org = `devops-agent@cline.test` (IS-DEFAULT).
  Any org write WITHOUT `-o Prod-Org` silently hits Test-Org.
- `sf org assign permset` flags: `-n <PS>` repeatable, `-b <Username>` repeatable, NO `-u`; `-b` takes Username, not User.Name.
