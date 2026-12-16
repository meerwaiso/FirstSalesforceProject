# SCRUM-536 Notizen (Developer)

Branch: feature/SCRUM-536-fair-lead-distribution (Design-Commit 7e338c3)
Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-536
Org: Test-Org (CLI-User devops-agent@cline.test, verbunden)
Inputs: docs/SCRUM-536-design.md (autoritativ), Jira 24690 (ADR), 24691 (PO: O-1/O-2/O-5 confirmed)

## Befunde (verifiziert)

- Test-Org: Lead.Owner_Distribution__c = restricted Picklist, genau die 9 Source-Werte.
  +Country +Reassigned_Deactivation additiv. Owner_Change_On__c = DateTime,
  Owner_Distributed__c = Checkbox, Owner_Region__c = Text, Owner_Prev__c = Lookup.
- Absence__c: Felder bestätigt (Absent_User__c, Start__c, End__c, Deputy__c); Objekt NICHT
  im Source; sharingModel = **Private**; KEINE PS grantet Absence__c → Trace_System braucht
  objectPermissions allowRead + Feld-FLS (D5, Design-Abweichung, PR-Doku).
- SRA + DAM sharingModel = ReadWrite.
- DAM-CRUD exists in SCRUM445_DirectManager_Map (CRUD + Rep__c/Manager__c editable).
  Config_Set hat nur DAM.Region__c/Rotation_Seq__c FLS. Config_Read hat DAM objectRead.
- Queue-Meta ist Source-deployabel (4 Haus-Queues in queues/, = die 4 Org-Queues aus B3):
  Format <name>X</name> + <queueSobject><sobjectType>..</sobjectType> + description.
- Report-House-Form (Lead_Nachfassliste/Offene_Leads_nach_Quelle, LeadList, deployed):
  columns <field>OWNER</field>/<field>Lead.X__c</field>; filter criteriaItems column
  Lead.Is_Due__c equals 1; scope <scope>org</scope> fuer LeadList; groupingsDown flach.
- KEIN relative-date-Beispiel im Repo. OFFIZIELLE Doku: timeFrameFilter
  <dateColumn> + <interval>INTERVAL_THISMONTH</interval> (UserDateInterval-Enum). O-3 Oracle.
- Manifest pro Phase in manifest/; Report-Member folder-qualifiziert Sales/<Name>.
- CLI 2.150.6: --tests pro Klasse wiederholen; Validate laeuft IMMER Tests.

## 487-Blast-Radius (gleiche PR-Pflicht)

- SCRUM487OwnerDistributionTest ac01/ac02/ac10: fallbackUser.Id → Queue-Id.
  Queue im Test: Group Insert Type='Queue' DeveloperName='SalesOps_Fallback'
  (Setup-DML, vor Config-Savepoint). mkFallback/SalesLeadFallback__c entfaellt.
- SCRUM487OwnerDistributionFlsTest ac17_negative_config_incomplete: mit deployter Queue
  wuerde Fallback jetzt greifen → Negativfall umbauen (Queue im Test delete, dann
  Config_Zugang erwartet; oder negativen Pfad waehlen). ac17_positive/fl_described ok.
- SCRUM487OwnerBulkTest: unveraendert (nur Region-Pfad).

## Entscheidungen (Dev)

- D1 Queue SalesOps_Fallback als Source (sobjectType Lead). Membership = Org-Step DevOps.
- D2 Group-SOQL in eigenem try/catch in loadOnce (Regionsverteilung überlebt Group-Fehler).
- D3 DAM objectPermissions (Create/Edit/Read) + Rep__c FLS in Config_Set (Design-Komp.8).
- D4 E2E-Spec → Tester (im Handoff notieren).
- D5 Absence__c objectPermissions allowRead in Trace_System (OWD Private).
- D6 fallbackUserId wird nicht mehr gelesen; SalesLeadFallback__c-Feld/PS bleiben (Drift Gate).
- D7 Test-Org-Scheduling mache ich (CronTrigger-Slot-Check vorher), Prod = DevOps S2.
- D8 Batch ohne Eligible+Queue → Owner_Distribution__c='Config_Zugang' ohne Owner-Write
  (Insert-Tier gespiegelt; Design lässt den Fall offen).

## Test-Strategie (Haus-Form 487)

- Fixtures eigene TEST-Records; MIXED_DML: Setup (User/PSA/Group) vor Business-DML,
  Config-Zeilen im runAs-Savepoint, Business unter runAs sales user.
- FLS-Gate: jede neue Testklasse mit System.runAs; startTest/stopTest 1x pro Methode.
- Klassen: SCRUM536CountryMappingTest, SCRUM536AbsenceSkipTest, SCRUM536RedistributionTest,
  SCRUM536FairDistributionFlsTest (AC10 negativ + O-4 Group-Probe).

## Deploy-Reihenfolge

1. Phase 1: Fields (Countries__c, Owner_Distribution__c +2) — validate RunSpecifiedTests
   (487-Klassen) → start.
2. Phase 2: Apex + 3 PS + Queue + Report + Tests — validate → start.
3. Readback: Queue-Id, Picklist-Werte, Report-Retrieve-Diff, PSA CLI-User.
4. Commits pro Phase, explizite Pfade (nie git add .).

## Offen / TODO

- [ ] Code: Config, Service, Handler, Scheduler, Batch + Meta-Files.
- [ ] Feld-Meta, PS-Meta, Queue-Meta, Report-Meta.
- [ ] Tests neu + 487-Anpassungen.
- [ ] Deploy, Readback, PR, Handoff.