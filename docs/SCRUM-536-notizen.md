# SCRUM-536 Notizen (Developer)

## Arbeitsumgebung
- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-536`, Branch `feature/SCRUM-536-fair-lead-distribution`
- Commits: `7e338c3` (Design Architect) → `70b2c89` (Phase 1: Countries__c + 2 Picklist-Werte)
- Org: **Test-Org** (alias), CLI-User devops-agent@cline.test, Instanz resourceful-bear-6f1u4j-dev-ed
- Input: `docs/SCRUM-536-design.md`, Jira-Kommentare 24690 (ADR) + 24691 (PO bestätigt O-1/O-2/O-5)

## Befunde (verifiziert)
- **F1:** Lead hat **KEIN** `CountryCode`-Feld! Describe Test-Org zeigt nur `Country` (type string). Der Design-Name existiert nicht → implementiert mit `l.Country`. **Abweichung in PR + Jira dokumentieren.**
- **F2:** `Absence__c` ist org-only (nicht im Source), OWD **Private**, kein PS granted Read darauf. → `SCRUM487_Trace_System` bekommt objectPermission allowRead + FLS auf `Absent_User__c`/`Start__c`/`End__c` (editable=false). Ohne das sieht der Config-Load 0 Abwesenheiten (449-Falle: still falsch statt laut kaputt).
- **F3:** `Owner_Distribution__c` hatte 9 Werte in Test-Org; + `Country`, + `Reassigned_Deactivation` = 11 (Commit 70b2c89).
- **F4:** Queue-Metadata: `queues/<Name>.queue-meta.xml` mit `<queueSobject><sobjectType>Lead</sobjectType></queueSobject>`. Bestehende Org-Queues (Billing, First_Level_Support, …) sind Case-only.
- **F5:** Report: `reportType` = `LeadList`, `scope` = **org** (LeadList verlangt org, nicht organization), groupingsDown `Lead.Owner_Region__c` + `OWNER`, timeFrameFilter `Lead.Owner_Change_On__c` INTERVAL_THISMONTH. Member folder-qualifiziert: `Sales/SCRUM536_Lead_Fairness`. **VERIFIED:** `INTERVAL_THISMONTH` ist ein gültiger UserDateInterval-Token (CLI `@salesforce/types` metadata.d.ts Enum, 2026-12-16 — die SCRUM-442-Falle war `INTERVAL_LAST3MONTHS`, existiert nicht). Columns dürfen kein Gruppierungsfeld wiederholen (Org lehnt gleiches Feld als Column+Grouping ab, SCRUM-477/505) → Columns nur COMPANY + Lead.Owner_Distribution__c.
- **F6:** Config-Tabellen in Test-Org **leer** (0 Region-Rows) → Fixtures nötig für AC2/3/4/6; 0 Records = UNTESTED, nicht PASS.

## Entscheidungen (aus Design, hier zur Erinnerung)
- D1: Country-first, Postal-Fallback (ADR-2). Kollision zweier Regionen pro Land → `'?!'`-Suffix, zählbar.
- D2: Queue ersetzt Fallback-Person. `SalesLeadFallback__c.Fallback_User__c`-Feld + PS-Einträge **bleiben** (Drift-Gate), Code liest sie nicht mehr.
- D3: Redistribution = Batch + stündlicher Scheduler (Haus-Pattern 483), kein User-Trigger.
- D4: `redistributionRun`-Transaktionsflag: ohne ihn stempelt `markHandMove` die Owner-Writes des Batches als 'Hand' → leads dauerhaft geschützt (AC13-Kollisions).
- D5: Absence-Read einmal pro Transaktion (Cache-Pattern 487).
- D6: Kein zweites Roster — `DiscountApprovalManager__c` (Rep__c, Region__c, Rotation_Seq__c) + `Absence__c` wie sie sind.
- D8: Last resort weder Rep noch Queue lesbar → nur `Owner_Distribution__c='Config_Zugang'`, Owner unangetastet.

## Status
- [x] Phase 1 Felder + Picklist (70b2c89)
- [x] Apex core: Config/Service/Handler rewritten; LeadRedistributionBatch + Scheduler (+metas 62.0)
- [x] PS erweitert: Config_Set (+Countries__c, +Rep__c, +DAM-CRUD), Config_Read (+Countries__c), Trace_System (+2 classAccesses, +Absence-Read, +Countries-Read)
- [x] Queue `SalesOps_Fallback` + Report `Sales/SCRUM536_Lead_Fairness` + ListView-Spalte Countries__c
- [x] 487-Tests adaptiert: ac01/ac02/ac10 erwarten jetzt die QUEUE (`fallbackQueueId()`-Helper); fallbackUser-Fixture entfernt; FlsTest-Kommentare korrigiert (Prämisse = FLS-Gate, nicht fehlende Zeile); BulkTest UNVERÄNDERT (keine Fallback-Assertion, Postal-Pfad)
- [x] Neue Tests: SCRUM536CountryMappingTest (cm01–cm04), SCRUM536AbsenceSkipTest (as01–as05), SCRUM536RedistributionTest (rd01–rd03, Haus-483-Shape: Deaktivierung+Batch innerhalb startTest, Leads while-active geseedet — INACTIVE_OWNER_OR_USER), SCRUM536FairDistributionFlsTest (fls01–fls03) — alle mit System.runAs (FLS-Gate)
- [ ] Manifest `manifest/scr536-full.xml`, validate → deploy, Org-Readback (Queue da? Report da? PS-Assignment), PR, Handoff an Architect

## Deploy-Reihenfolge
1. Felder zuerst (bereits committed, Deploy zusammen mit Phase 2 ok — CustomField vor Layout/PS gilt innerhalb eines Deploys; SFDX sortiert selbst, aber Manifest-Reihenfolge: CustomObject/CustomField → ApexClass → PermissionSet → Queue → Report)
2. `sf project deploy validate --manifest manifest/scr536-full.xml --test-level RunSpecifiedTests -o Test-Org` (nur eigene + adaptierte 487-Testklassen)
3. erst dann `deploy start`

## Stolperfallen (aus Memory, hier konkret)
- `--tests` Liste: COMMA ODER SPACE-quoted = EIN Name → pro Klasse ein `--tests`-Flag.
- Testklassen, die neue/geänderte Felder anfassen, MÜSSEN `System.runAs` enthalten (FLS-Gate CI).
- Business-DML unter runAs(PS-User), User+PSA-Setup außerhalb (Mixed DML: Setup DML strikt zuerst, späteres DML unter einem statischen Closer).
- `sf`-Output über head/tail pipe → Exit-CodeMaskierung; ohne Pipe laufen.
- JSON-Output von sf hat Update-Notice davor → `raw[raw.find('{'):]`.