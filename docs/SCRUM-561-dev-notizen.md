# SCRUM-561 — Developer-Notizen (Notizzettel, überlebt Kompressionen)

Architect-Notizen: docs/SCRUM-561-notizen.md. Design: docs/SCRUM-561-design.md.
Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-561, Branch feature/SCRUM-561-goodwill.

## Org-Fakten (Test-Org)
- Phase 1+2+3 DEPLOYT und verifiziert (24.12.): Objekt+12 Felder, Layout, Tab, ListView SCRUM561_Ueberfaellig, Account-Delta, 4 PS, Agent_Field_Access (468 Felder, --check gruen).
- Required-Lookup Case__c braucht <deleteConstraint>Restrict</deleteConstraint> (sonst "must specify either cascade delete or restrict delete" — Haus: Commission_Event__c.Deal__c).
- ListView-Member im Manifest: VOLLQUALIFIZIERT "Goodwill_Geste__c.SCRUM561_Ueberfaellig" (bare Name und Objekt-Strich-Form werden BOTH nicht gefunden; nur der Punkt-Form matcht die Zip-Konvention).
- Org verweigert XML-KOMMENTARE in listView-meta.xml?? — Messung: Datei mit Kommentar -> ConversionError "Invalid XML tags or unable to find matching parent xml file"; ohne Kommentar -> Succeeded. Demo_Devic/Ueberfaellige_Chancen haben keine Kommentare. REGEL: listView-Dateien ohne Kommentare ablegen.
- Owner-Spalte in Custom-Object-ListViews: NICHTResolvebar (CORE.USERS.ALIAS, CORE.USERS.FULL_NAME, OWNER, OwnerId alle "Could not resolve list view column"). ListView ohne Owner-Spalte (Abweichung vom Design, dokumentiert).
- PS-Description max 255 Zeichen ("data value too large") — Haus-Memory bestätigt.
- Account-Layout relatedLists: <fields>Name</fields> ist UNGUELTIG ("Invalid field:Name in related list") — nur Custom-Feld-API-Namen.

## Repo-/House-Shape-Fakten (verifiziert in wt-561 @ ad3ba3b)
- Object-Shape: objects/Followup_Obligation__c (AutoNumber, ReadWrite, enableHistory).
- Picklist-Shape: Followup_Obligation__c/fields/Status__c.
- Formula-Checkbox-Shape: Demo_Devic__c/fields/Overdue_Today__c (formula im XML, &lt; escapen).
- Currency-Shape: precision 18, scale 2 (Open_Value__c).
- Lookup-Shape: Followup_Obligation__c/fields/Opportunity__c (referenceTo, relationshipLabel, relationshipName).
- Guard-PSA-Query Haus-Shape: DemoDevicWriteoffGuard.cls (SELECT Id FROM PermissionSetAssignment WHERE PermissionSetId = :id AND AssigneeId IN :runningUser).
- Trigger = dünne Delegation: FollowupObligationTrigger.trigger.
- Scheduler-Shape: CaseReminderScheduler.cls (global, execute startet Batch; Cron nur Doku + Org-Schritt System.schedule).
- Batch-Shape: CaseReminderBatch.cls (without sharing, QueryLocator, @testVisible-Konstruktor/Counter).
- FeedItem-im-Batch: OpportunityOverdueNotification.cls (ParentId=OwnerId, Body-Text, Test.isRunningTest()-Guard).
- PS-Shape: SCRUM459_FollowupObligation_Rep (objectPermissions + fieldPermissions; required-Felder OHNE Eintrag).
- System-PS-Shape: SCRUM445_Discount_System (nur fieldPermissions editable=true auf Trigger-Writes).
- ListView-Shape: Demo_Devic__c/listViews/SCRUM468_Overdue (filterScope Everything, Filter field/operation/value, value 1 bei Checkbox).
- ReportType-Shape: SCRUM550_Monatsreport_Servicestunden (baseObject Custom, sections/columns mit table=BaseObject, Feld-Referenzen Lookup__c.Name).
- Report-Shape: SCRUM550 (groupingsDown Felder NICHT in columns; Object__c$Field-Tokens; params co=1; scope organization; timeFrameFilter INTERVAL_CUSTOM 2000-2099 oder INTERVAL_THISMONTH wie SCRUM536; showGrandTotal/showSubTotals).
- Report-Member im Manifest: folder-qualifiziert Service/<Name>; ReportType-Member ohne __c, Report-Referenz <reportType> mit __c (SCRUM550/560-Muster).
- Tab-Shape: tabs/CaseRebuildRun__c.tab-meta.xml (customObject=true, motif).
- Account-Layout-Delta: relatedLists-Block mit <fields>…</fields> + <relatedList>Objekt__c.Lookup__c</relatedList> (Beispiel Demo_Reservation bei Account-Account Layout ~Zeile 752).
- Manifest-Version: 67.0 (scr560-phase4).

## Deploy-Plan
1. Phase 1: Objekt (manifest/scr561-phase1-object.xml)
2. Phase 2: Felder (scr561-phase2-fields.xml)
3. Phase 3: Referencing — Layout, Tab, ListView, Account-Layout-Delta, 4 PS (scr561-phase3-referencing.xml)
4. Phase 4: Apex — Trigger, Handler, Scheduler, Batch + 2 Testklassen (scr561-phase4-apex.xml, RunSpecifiedTests)
5. Phase 5: ReportType + Report (scr561-phase5-report.xml)
- Validate: sf project deploy start --dry-run --test-level NoTestRun -x manifest/… (NUR Metadata-Phasen; Apex-Phase hat eigene Tests).
- Test-Org-Zuweisung nach Deploy: alle 4 PS an devops-agent + Meerwais Osmani (sf org assign permset -n <PS> -b <USERNAME>), Readback PermissionSetAssignment.
- Org-Schritt: System.schedule('SCRUM-561 GoodwillReminder', '0 0 5 * * ?', new GoodwillReminderScheduler()) via sf apex run.
- Org-Schritt: Report-Level-Sharing Service/Goodwill_Monatsuebersicht für alle Nutzer (UI/Kommentar an DevOps für Prod).

## Offene Verifikationen
- Report-Monatsfilter: HOUSE hat INTERVAL_THISMONTH (SCRUM536, Lead.Owner_Change_On__c) → verwende timeFrameFilter dateColumn Goodwill_Geste__c$CreatedDate interval INTERVAL_THISMONTH (laufender Monat, Spec-Intent).
- Formula-Field in fieldPermissions: erst bei Phase-3-Deploy prüfen; falls abgelehnt → Eintrag entfernen.
- Case__c.Case_Number als ReportType-Spalte: Shape SCRUM550 nutzt Account__c.Name; Case_Number-Token bei Custom-Object-ReportType verifizieren (falls Deploy ablehnt: Case__c.Case_Number vs CASE_NUMBER anpassen).

## Befunde 24.12. (Test-Run 707WU00001cc0WK: 5/15 rot → fixiert)
- **ORG-QUECK LAST_N_MONTHS**: `CreatedDate = LAST_N_MONTHS:1/2/12` liefert in
  der Test-Org 0 Zeilen (anon. Apex gemessen; LAST_N_DAYS:30/365, TODAY,
  THIS_MONTH funktionieren). Handler-SummenQuery deshalb auf
  LAST_N_DAYS:365 umgestellt (beide Aggregates). Ursache ungeklärt —
  wenn ein Report/LV später LAST_N_MONTHS braucht: messen, nicht trusten.
- **Before-Trigger-Write reflektiert NICHT im in-memory-SObject** (gemessen:
  after insert, g.Status__c == null in-memory, DB-Wert korrekt). Tests
  muessten per DB-Read asserten (ac5/ac6/guard_wert fixes).
- **Database.executeBatch laeuft auf deserialisierter KOPIE** (House SCRUM436
  Zeile 249/276): @testVisible-Zaehler (getReminded) bleibt 0 → ac7
  assertet jetzt ueber FeedItem-Side-Effect.
- Probe-Falle: anonyme User-Anlage scheitert an LICENSE_LIMIT_EXCEEDED —
  Func-Tests duerfen nur im Test-Kontext User anlegen (dort ok).
- PS-Zuweisung TEST-ORG erledigt: 4 PS x 2 User (devops-agent@cline.test,
  meerwais.osmani@resourceful-bear-6f1u4j.com) = 8 Assignments,
  Readback PermissionSetAssignment 24.12.
- Phase-4-Apex war bereits in der Org (Klassen+Trigger verifiziert),
  Handler war IDENTICAL zu lokal vor dem LAST_N_DAYS-Fix.

## Status-Log
- 24.12.: Ticket übernommen (Assignee developer-agent, Status In Bearbeitung — verifiziert per jira_get_issue). Worktree wt-561 angelegt bei ad3ba3b (= origin).
- 24.12.: Phase 1+2+3 deployt+verifiziert. Phase 4/5 Dateien committed (dcac6bd), Test-Run 5/15 rot → 3 fixiert (s. Befunde), Re-Deploy + Re-Test offen.- 24.12. (2. Runde): Review REQUEST_CHANGES (Kommentar 25025): Guard c
  verglich nur 5 Intake-Felder -> fremder User mit System-PS konnte
  Freigeber/Freigabedatum/Erledigungsdatum/Account ueberschreiben.
  Fix: Guard c0 vergleicht ALLE Felder (geaenderteFelder(), 12 Felder +
  OwnerId); Nicht-Owner ohne Teamleiter-PS: jede Aenderung = addError;
  Teamleiter an fremder Geste: nur Status__c/Ablehnungsgrund__c.
  Negativtest in guard_fremde_geste_unveraenderlich + Read-back.
  Test-Run 707WU00001ccIuv = 15/15 Pass. CI Run 51636100909 (Head
  129b02c) = success. LEHRE: Wenn das Design "jede Feldaenderung" sagt,
  muss der Guard alle Felder vergleichen — nicht die im Kopf gezaelte
  Teilmenge.
