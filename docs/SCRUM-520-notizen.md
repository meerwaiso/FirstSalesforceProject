# SCRUM-520 — Developer-Notizen

Design-Doc: docs/SCRUM-520-design.md (Architect, Commit e075fd2, remote-verifiziert).
Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scrum-520, Branch feature/SCRUM-520-renewal-reminders.

## Befunde / Stand

- Ticket SCRUM-520: Assignee developer-agent, Status "In Bearbeitung" (= Implementierung) — ok ab Start.
- 4 neue Felder: Contract_End_Date**c (Date), Renewal_Source**c (Lookup Opportunity, relName Renewals), Is_Renewal**c (Checkbox), Renewal_Due_90D**c (Formula-Checkbox).
- Klassen: SCRUM520RenewalRebuilder (public with sharing, apiVersion 67.0), SCRUM520RenewalScheduler (dünn, 417-Muster). JEWEILS .cls-meta.xml nötig (Memory: ohne Meta überspringt Deploy die Klasse).
- Report: reports/Sales/SCRUM520_Renewals_Due_90D.report-meta.xml — Shape = SCRUM467_Offer_Renewals_Due_14D (467-proven Tokens: OPPORTUNITY_NAME, ACCOUNT_NAME, FULL_NAME, AMOUNT, STAGE_NAME; scope team; Gate-Field-Filter; groupingsDown Contract_End_Date\_\_c Asc; Grouping-Feld NICHT in columns).
- 3 PS: SCRUM520_Renewal_Rep (Contract_End_Date Edit + rest Read), SCRUM520_Renewal_Manager (4 Read), SCRUM520_Renewal_Write (3 Mechanismus-Felder Edit + Gate Read). PS ohne object-level userPermissions.
- Assignment Pflicht: Rep+Manager+Write an CLI-Target-User UND menschlichen Test-Account (wer lese ich aus), Write zusätzlich an Scheduler-User; Read-back PermissionSetAssignment + Feld über echte Session.
- Layout: nur Classic-Delta auf master-Basis (B10), nie Org-Retrieve committen.
- Tests: SCRUM520RenewalTest (AC1-4/6, Bulk 200), SCRUM520RenewalFlsTest (getDescribe-Assert unter runAs, NICHT try/catch).
- FLS-Gate (SCRUM-442-Regel): jede Testklasse, die neue Felder anfasst, muss System.runAs containern; Business-DML/SOQL inner runAs(PS-User), User+PSA-Setup außerhalb; Setup-DML strikt zuerst, späterer DML unter einem statischen Closer (MIXED_DML in CI RunLocalTests).
- B9: NICHT in OpportunityRiskService.userEditedRecord() registrieren (Regressionstest wie 505).
- Org-Schritte (DevOps, im Handoff benennen): System.schedule('SCRUM-520 Renewal','0 30 3 \* \* ?', new SCRUM520RenewalScheduler()), Report-Level-Sharing, Lightning-Layout-Platzierung.
- Test-Org hat keine Rollen (B4) → AC5 nur User-Scope verifizierbar — im Handoff benennen.

## Drift-Gate-Fix (2026-12-09, ARCHITECT-Rejection zu PR #251)

- Prod-Org Drift Gate rot am Head db90b64: `SCRUM520_TestObjectAccess: no CustomField
named Opportunity.Is_Inactive__c found` — das test-lokale PS war aus der
  Test-Org-Feldliste generiert und enthielt ein Feld, das nur in Test-Org existiert.
  Fix: fieldPermissions-Block `Opportunity.Is_Inactive__c` entfernt (Architect:
  die uebrigen 5 nicht-repo-getrackten Felder existieren in BEIDEN Orgs).
- Regel fuer kuenftig: test-lokale PS duerfen nur Felder referenzieren, die in PROD
  existieren oder vom Branch selbst angelegt werden.
- PS in Test-Org neu deployed + Tests erneut ausgefuehrt (Ergebnis s. Commit-Message).

## Fix-Lauf Bulk-Test (2026-12-09, SCRUM520RenewalTest.bulk_200Deals)

- **Ursache CPU-Limit:** NICHT der Rebuilder, sondern `CustomerDuplicateGuardTrigger`
  (SCRUM-497) auf **Account**: `CustomerDuplicateService.pairsFor` ist O(n²) über die
  Insert-Gruppe — 200 Accounts verbrannten >10s CPU (Stacktrace gemessen).
  Fix: 10 Accounts für 200 Deals (20 Deals/Konto), `Math.mod(i,10)`.
- **`Test.startTest()` nur EIN PAAR pro Test-Methode** — zweite Paare werfen
  `System.FinalException: Testing already started` (gemessen + StackExchange 121073).
  Chunking mit startTest/stopTest pro Chunk ist damit unmöglich.
- **Haus-SCRUM504-ac9-Muster adopted:** schwere DML (Accounts, Deals, je EIN bulker
  Insert) AUSSERHALB des Messfensters; EIN startTest/stopTest umschliesst nur den
  Rebuilder-Lauf.
- **Scheduler-Coverage-Test** (`scheduler_execute_runsRebuilder`, Haus 504 Zeile 291):
  `execute(null)` MUSS unter `System.runAs(closer)` laufen — der Rebuilder ist synchron
  (kein Batch/async-Trenner wie bei 504), sonst MIXED_DML gegen die PSA-DML aus initCloser.
- **Endergebnis:** 9/9 Tests grün (Test-Org, TestRun s. /tmp/scr520-cov3.json),
  Coverage: SCRUM520RenewalRebuilder 99% (76/77), SCRUM520RenewalScheduler 100% (2/2).
- **Apex-Reserved-Identifier-Falle:** `Integer end` → Deploy-Fehler „Identifier name is
  reserved: end". Umbenannt in `endIdx` (Memory kannte nur `bulk`/`after` — jetzt auch `end`).

## Stand 2026-12-09 (Implementierung)

- Deployed in Test-Org (alle 3 Phasen, NoTestRun + getrennter Testlauf):
  - Phase 1: 4 Felder — FieldDefinition-Readback: 4/4 vorhanden.
  - Phase 2: 4 PS (Rep/Manager/Write/TestObjectAccess) + Layout-Delta + Report
    Sales/SCRUM520_Renewals_Due_90D. Report-Description musste auf <=255 geputzt werden (Deploy-Fehler 1. Versuch).
  - Phase 3: SCRUM520RenewalRebuilder/Scheduler + SCRUM520RenewalTest/FlsTest (je .cls-meta.xml 67.0).
- Design-Abweichung (dokumentiert im Klassen-Kommentar): Sync-Scope in Schritt 2/5
  NICHT auf 90-Tage-Kandidaten beschränkt, sonst verletzte AC3 bei Datumsänderung
  raus aus dem Fenster (+30 -> +120). Fenster begrenzt nur die ANLAGE (AC1).
  SOQL-Budget bleibt 4/Lauf.
- CloseDate der Renewal = Contract_End_Date\_\_c (Pflichtfeld, im Design nicht genannt — Lücke gefüllt).
- TestObjectAccess: 59 Org-Felder (aktuelle FieldDefinition-Liste), Formula-Felder editable=false,
  die 4 neuen Felder bewusst NICHT genannt (Negativ-Test), objectPermissions Opportunity + Followup_Obligation\_\_c.
- ValRules geprüft: Offer*\*/Discount*_/Competitor\__ treffen meine Test-Deals nicht; No_Won_Without_Approval inaktiv.
- Testlauf: sf apex run test --tests SCRUM520RenewalTest --tests SCRUM520RenewalFlsTest (pro Klasse wiederholt — CLI 2.150.6).
- Als Nächstes: PS-Assignment (Rep/Manager an CLI-User devops-agent@cline.test + meerwais.osmani@resourceful-bear-6f1u4j.com; Write an denselben/CLI-User), Readback PSA + fls-check.sh, Push, PR, Handoff an Architect (Review).
- Org-Schritte für DevOps (im Handoff): System.schedule('SCRUM-520 Renewal','0 30 3 \* \* ?', new SCRUM520RenewalScheduler()) — Cron-Kollisionsprüfung (3:00 belegt durch 417/504); Report-Level-Sharing; Lightning-Layout-Platzierung (App Builder).

## Tester-Notizen (2026-12-09)

- Apex-Eigenlauf Test-Org: TestRun 707WU00001ZT83T, Outcome Passed, 9/9 (Tests Ran 9).
  FLS-Methoden namentlich: negative_userWithoutRenewalPs_cannotSeeFields (Pass, 1324 ms),
  positive_userWithRepAndWritePs_seesAndEditsDate (Pass, 1421 ms).
- E2E-Spec: tests/e2e/SCRUM-520-renewals-due-90d.spec.ts (Commit a62e6f2, gepusht), 1/1 passed (55.7 s).
  Smoke vorab: 2/2 passed. Observed: Total Records=2; beide Fixture-Zeilen gerendert;
  Gruppenordnung 24.12.2026 < 23.01.2027 (Asc); Probability der Renewals = [10, 10].
- BEFUND probability>0 (Architect-Hinweis aus dem PR-Review): Die Report-Params enthalten
  probability>0, der Rebuilder setzt Probability nicht — die Zeilen renderten TROTZDEM.
  Messung: Probability kam auf 10 (Org-Default je Stage), nicht 0/null. Der befuerchtete
  Report-Filter-Befund tritt nicht auf. Die Spec misst das empirisch (Zeilen + Org-Gate
  als Vorbedingung), damit ein kuenftiges Setzen von Probability auf 0 rot wird.
- Spec triggert SCRUM520RenewalRebuilder.run() per Anonymous Apex (Scheduler ist Org-Schritt
  fuer DevOps, noch nicht registriert). CLI-User traegt Rep+Manager+Write-PS -> Lauf ohne
  FLS-Probleme. run() ist public static — aufrufbar.
- Residuals nach E2E-Lauf (Leck-Pruefung): gate=true 0, Opportunity/Account/Task
  mit TEST-SCRUM520 = 0/0/0. Cleanup (Kinder vor Eltern) sauber.
- B4 re-gemessen: SELECT COUNT() FROM User WHERE UserRoleId != null = 0. Team-Aspekt von
  AC5 in Test-Org nicht verifizierbar (Scope team degeneriert zu user) — im Test-Report
  benannt, nicht als PASS ueber den User-Scope hinaus behauptet.
- Org-Readbacks: 4/4 Felder (FieldDefinition), 4 PS vorhanden (Rep/Manager/Write/TestObjectAccess),
  6 PSA (drei PS x 2 User: 005WU000017tEKLYA2 + 005WU000017tBhRYAU), Report existiert.
- CLI-Fellen: `sf data query -t` kennt Report nicht ("sObject type 'Report' is not supported") —
  Report-Existenz ueber NORMALE SOQL (SELECT Id FROM Report WHERE DeveloperName='...').
  `sf apex run` hat kein -e-Flag (CLI 2.150.6) — .apex-Datei schreiben, dann --file.
  PermissionSetAssignment: Relationship-Feld PermissionSet.DeveloperName gibt es nicht —
  erst PS-Ids separieren, dann WHERE PermissionSetId IN (...).
- Jira-MCP hat KEIN Attachment-Tool (45 Tools, kein upload/attachment) — HTML-Report nicht
  an Jira anhaengbar; Report-Pfad im Kommentar benannt (test-report/ im Shared Checkout,
  gitignored).
- CI am Spec-Head a62e6f2: Run 48402271067 (in_progress zum Handoff-Zeitpunkt);
  Vorhead 8454594: Run 48394313503 success.
