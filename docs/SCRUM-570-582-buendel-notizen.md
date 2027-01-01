# Prod-Release-Buendel 01.01.2027 — Notizen (DevOps-Agent)

User-Auftrag "Release All" (01.01.2027,确认后 "Ja, jetzt releaseen").
Queue (Jira-Abfrage 01.01.): Status Release AND Assignee devops-agent = 12 Tickets:
SCRUM-570, 571, 572, 573, 574, 575, 576, 577, 578, 580, 581, 582.
(Hinweis: SCRUM-584 ist reines Apex (EmployerChangeReconcileBatch-Fix) und faehrt
nach PO-Ruling 25273 mit dem 578-Buendel mit — kein eigenes Release-Step.)
SCRUM-530 (Release, po-agent) = Altbestand, zaehlt nicht mit (Haus-Regel).

## Bundel-Basis
- origin/master 296e644 ([SCRUM-582] #325); letzter Release-Tag release/2026-12-27-buendel.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-release (detached origin/master).

## Manifest
- NEU: manifest/release-2027-01-01-buendel.xml — 173 Member, 13 Typen,
  Quelle: git diff release/2026-12-27-buendel..origin/master -- force-app/ (242 Dateien).
  Alle Member gegen Repo geprueft (source-backed, 0 fehlend).
- Layout-Member = Dateisstamm (Haus-Form, z.B. "Account-Account %28Marketing%29 Layout").
- Report-Member folder-qualifiziert: Sales/Chancen_Bestellnummer_Fehlt (571+572).
- 18 Testklassen im Paket; KEINE aus ci/prod-known-test-failures.txt
  (dort: 441Rueckruf ac3, 536Absence as03).

## Drift-Gate-Nachtlauf 01.01. (Run 53117535451) — ROT, URSACHE GEGREPFEN
- Prod-Validierung (check-only, 1428 Tests): Status Failed, aber
  numberComponentErrors=*** componentFailures=0 — 1942 Komponenten OK.
- Einziger Fehler: SCRUM417OpenOpportunityHistoryTest.purePredicate_pastMonth_openAtMonthEnd
  (Zeile 204) — KALENDER-Bug im ALTPROD-Test (SCRUM-417, nicht Teil dieses Buendels):
  Test hart auf Januar verankert (monthEnd(y,1), asOf=Date.today()); am 01.01.
  ist "Januar" der AKTUELLE Monat -> isCountedInMonth nimmt den
  Current-Month-Zweig (isClosed==false) statt Past-Month -> Assert faellt.
  Schlägt jeden 01.01. bzw. in January-Jahren fehl, unabhaengig vom Release.
- User-Entscheid (Klaerung 01.01.): trotzdem releaseen, Befund dokumentiert.
- Folge-Aktion: Bug-Ticket fuer den Test-Fix (Tester/Developer) — nicht Teil dieses Deploys.

## Org-Fakten Prod (gemessen 01.01.)
- Prod-Org Alias Prod-Org = devops-agent@cline.de, orgId 00Dg500000DkTtzEAF, Connected
  (sf org list). Test-Org ist IS-DEFAULT -> alle Writes explizit -o Prod-Org.
- Menschlicher Prod-User: meerwais.osmani.3ecaf61ebe28@agentforce.com (Id 005g5000009C38DAAS,
  Wert aus Buendel-Notizen 25.12. — vor PS-Zuweisung neu verifizieren).
- CLI-User: devops-agent@cline.de (Id 005g5000009C4M4AAK).

## PS-Zuweisung nach Deploy (House-Regel: Deploy != Assign)
Neue/geaenderte PS im Buendel (12): Agent_Field_Access (geaendert), SCRUM571_Bestellnummer,
SCRUM573_PronunciationHint, SCRUM574_Training_Management, SCRUM574_Training_Viewer,
SCRUM575_Booking_Staff, SCRUM575_Booking_Viewer, SCRUM576_Fee_Management,
SCRUM576_Fee_Viewer, SCRUM577_Viability_Control, SCRUM578_Training_Results,
SCRUM581_Management_Report.
-> je PS an devops-agent@cline.de + Meerwais Osmani zuweisen (bestehende Zuweisungen
   vorher pruefen), Read-back: SELECT Assignee.Username, PermissionSet.Name
   FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM57%' OR ... 'SCRUM58%'.

## Release-Org-Steps (aus Notizen 577/578/580/582)
- CRON (System.schedule, Prod = DevOps): 577 CourseViabilityScheduler '0 0 5 * * ?' (05:00),
  578 EmployerChangeReconcileScheduler '0 30 5 * * ?' (05:30),
  580 QualificationExpirationScheduler '0 15 5 * * ?' (05:15).
  Vorher CronTrigger-Tabelle in Prod pruefen (Slots frei?).
- 582: Migrationlauf NUR nach Daten-Freigabe; StaticResource SCRUM582_HistoricalParticipations
  ist FIXTUR (881 Byte), nicht die echten ~6000 Zeilen. Echter Prod-Lauf = separater
  Schritt mit echten Daten + Storage-Headroom-Check (Tester-Befund 01.01.).
  -> HEUTE NICHT ausfuehren; in Ticketkommentar vermerken.

## Deploy-Plan
- EIN Aufruf scripts/release-deploy.py --org Prod-Org --manifest release-2027-01-01-buendel.xml
  (18 Testklassen, RunSpecifiedTests-Validierung + Quick Deploy + Read-back). ZUERST --dry-run.

## LAUF 1 (20:14-20:25): Validierung 0Afg500000IFeE5CAL FAILED — URSACHE GEGREPFEN
- Status Failed, ABER: numberComponentErrors=0, numberTestErrors=0, numFailures=0,
  Tests 117/117 Pass, 261/261 Komponenten OK, 0 componentFailures.
- EINZIGE Ursache: codeCoverageWarning — CustomerDuplicateService (von SCRUM-570
  geaendert) nur 37.336% durch die 18 Buendel-Testklassen; 75%-Regel fuer
  geaenderte Klassen -> Validierung Failed.
- AccountVisitInfoHandler (ebenfalls 570-Delta): NICHT geruegt (>=75%).
- FIX: --tests um die 11 CustomerDuplicateService-referenzierenden Testklassen
  + AccountVisitInfoTest erweitern (alle liefen gruen im Prod-Vollsuite-Nachtlauf
  01.01.: 1427/1428, einziger Fail = SCRUM417-Kalenderbug).
  Zusaetzlich: SCRUM497DuplicateFlsTest, SCRUM497DuplicatePairTest,
  SCRUM497GuardBulkJobTest, SCRUM497GuardImportTest, SCRUM497ReportTest,
  SCRUM497TesterRulesTest, SCRUM520RenewalTest, SCRUM523DuplicateGuardPerfTest,
  SCRUM529AccountDataQualityTest, SCRUM539DupGuardFieldFilterTest,
  SCRUM547RealignmentTest, AccountVisitInfoTest.
- KEINE davon in ci/prod-known-test-failures.txt (dort nur 441Rueckruf ac3 + 536 as03).

## LAUF 2 (20:26-20:39): ERFOLG
- Validierung 0Afg500000IFfGbCAL: Succeeded, Tests 198/198 (30 Klassen), 0 Fehler (11 min)
- Quick Deploy 0Afg500000IFfGbCAL: Succeeded, 261/261 Komponenten
- Read-back: 47 ApexClass + 8 ApexTrigger body-identisch zum Repo. FERTIG nach 12.6 min.
- PS-Zuweisung Prod: 11 PS x 2 User = 22 PermissionSetAssignment-Zeilen angelegt
  (sf data create record -s PermissionSetAssignment --values "PermissionSetId=... AssigneeId=..."
  — JSON in --values wird abgelehnt: 'Malformed key=value pair'); Agent_Field_Access war
  bereits beiden zugewiesen. Read-back 22/22.
- CRON (System.schedule via sf apex run -f, Prod): 577 '0 0 5 * * ?', 578 '0 30 5 * * ?',
  580 '0 15 5 * * ?' — alle drei als WAITING verifiziert (CronTrigger-Read-back).
- Tag release/2027-01-01-buendel auf 296e644 (lokal; Push mit Notes-Commit).
- RELEASE-NOTES-Eintrag 01.01.2027 + README via build-readme.sh IMSELBEN Commit.
- Sprint: alle 12 Tickets in Sprint 101 (active) gelegt.
- Danach je Ticket: Kommentar + Assignee po-agent + Status Erledigt (Transfer 41).
- Offener Folgeschritt (Bug-Ticket): SCRUM417OpenOpportunityHistoryTest
  .purePredicate_pastMonth_openAtMonthEnd — Kalender-Bug, jeder 01.01./januar-verankert.

## Nach Deploy (Checkliste)
1. Verdict + Deploy-Id + Tests + Read-back aus Logs
2. PS-Zuweisung Prod (12 PS an beide User), Read-back PermissionSetAssignment
3. CRON-Schedules 577/578/580 setzen, CronTrigger-Read-back (State=Waitting->Ok)
4. Tag release/2027-01-01-buendel auf 296e644 (nicht archiv/, kein push --tags)
5. docs/RELEASE-NOTES.md Eintrag + README via scripts/build-readme.sh IMSELBEN Commit (CI-Gate!)
6. Pro Ticket: Kommentar (Deploy-Zusammenfassung, Release-Tag, Read-back) + Assignee po-agent
   + Status Erledigt (Transfer 41)
7. Raum-Meldung an User