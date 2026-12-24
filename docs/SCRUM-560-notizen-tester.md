# SCRUM-560 — Notizen (Tester-Phase)

- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-560, Branch feature/SCRUM-560-besuchsinformation, HEAD fb2d505 (git log verifiziert).
- Ticket-Readback 2026-12-24: SCRUM-560 assignee=tester-agent, Status=Testen. ✓
- Test-Org: Alias `Test-Org` (devops-agent@cline.test, 00DWU00000oibVJ2AY), ist Default-Target-Org. Prod-Org = devops-agent@cline.de (NICHT anfassen).
- ACs (7): (1) vier Angaben sichtbar+pflegbar am Kunden; (2) Anmeldung ohne Ansprechpartner → Speichern abgelehnt mit klarer Meldung; (3) Änderung der Besuchsinformation → Datum+Bearbeiter automatisch; (4) nur fremde Feldänderung → Nachweis unverändert; (5) Liste = genau Kunden mit Anmeldung=true, 4 Spalten; (6) Kunde ohne Besuchsinformation → leer, keine Nachpflege; (7) Negativ: Nutzer ohne PS sieht/ändert Felder nicht.
- Artefakte auf dem Branch: AccountVisitInfoTest.cls (6 Methoden: AC2, AC3+Insert, AC4, Guard, Bulk 200, AC6-Vorbedingung), SCRUM560FlsTest.cls (2 Methoden: Negativ runAs ohne PS + Positiver Gegenprobe mit PS), tests/e2e/SCRUM-560-besuchsinformation.spec.ts (AC1 Record-Page, AC5 Report vs SOQL-Ground-Truth + Alpha/Beta-Filtergegenprobe, afterAll-Sweep).
- Deklarierte Apex-Testmethoden: 8 (6+2). Architect-Befund: „Apex 10/10" aus dem Branch NICHT reproduzierbar → declared vs 'Tests Ran' gegenzählen, autoritative Voll-Suite-Evidenz = CI-Smoke 51588938925.
- E2E-Report: Id 00OWU00000SOJe52AH (Test-Org), Fixtures TEST-560-E2E-<stamp> (Alpha Anmeldung=true mit Ankunftshinweis „Parkplatz P2…", Beta Anmeldung=false), Seed/Clean via tests/e2e/scr560-e2e-{seed,clean}.apex.
- Offene Org-Schritte vom Developer: (a) Sales-Ordner-Freigabe per Metadata-API nicht verifizierbar (accessType fehlt im Retrieve) → UI-Stichprobe bei mir; (b) Lightning-Platzierung entfällt (Account ohne eigene FlexiPage, E2E AC1 = Sichtbarkeitsbeweis).
- Dev-Read-backs (seine Notizen, noch NICHT selbst verifiziert): PSA 2 Zeilen (devops-agent 005WU000017tEKLYA2, Meerwais 005WU000017tBhRYAU → PS 0PSWU00000Z6R7p4AF), Deploy-Phasen 1–5 success.
- E2E-Harness: node_modules-Symlink auf Main-Checkout nötig (gitignoret); auth/storage-state.json via globalSetup; scripts/e2e-run.sh wenn vorhanden.

## Ergebnisse (werden appendiert)

- Apex-Run (scoped, RunSpecifiedTests, Job 01pWU00000UVTZ7, 2026-12-24 ~13:00 UTC): **8/8 Pass, 0 Fail**.
  AccountVisitInfoTest 6/6 (ac2 456ms, ac3 215ms, ac4 223ms, guard 180ms, insert-Pfad 117ms, bulk200 7478ms), SCRUM560FlsTest 2/2 (negativ 57ms, gegenprobe 406ms).
  ApexTestResult Zeilen N=10 inkl. 2 @testSetup-Zeilen → erklaert den Dev-"10/10"; deklarierte+laufende Methoden = 8. Architect-Befund bestaetigt.
  Tooling-Befund: ApexTestResult-Feld heisst MethodName (NICHT TestMethodName); -t noetig.
- Smoke: 2/2 passed (Session-Layer ok, Org-Host trailblaze).
- E2E-Vollspec (scripts/e2e-run.sh --all, Run 2026-12-24 13:08 UTC, Log .e2e-run/logs/SCRUM-560-besuchsinformation-20261224-140816): expected=2, unexpected=0, flaky=0, 42.3s. AC1 passed (Sektion+4 Labels+Readonly-Nachweis+Fixture-Wert), AC5 passed (Total==SOQL-Ground-Truth nach Seed, Alpha drin, Beta raus, 4 Spalten). afterAll-Sweep rest=0.
- AC5-Ground-Truth VOR Seed: 0 Accounts mit Besuch_Anmeldung_Erforderlich__c=true (Bestandskunden leer = Vorgabe; Spec seedet Alpha und assertet >0 selbst).
- PSA-Readback SELBST verifiziert: 2 Zeilen fuer PS 0PSWU00000Z6R7p4AF — devops-agent@cline.test (005WU000017tEKLYA2) + meerwais.osmani@resourceful-bear-6f1u4j.com / Meerwais Osmani (005WU000017tBhRYAU). Haus-Regel erfuellt.
- Ordner-Freigabe Sales (UI-Stichprobe, alles selbst gemessen):
  - Retrieve ReportFolder:Sales (output-dir MUSS im Projekt liegen) → nur <name>Sales</name>, KEIN accessType-Element — Dev-Befund unabhaengig reproduziert.
  - ui-api /services/data/v68.0/ui-api/reports/folders → 404 (Endpoint existiert nicht).
  - UI-Route: /lightning/page/reports rendert NICHT; Reports-Home kommt ueber App Launcher → 'Reports' → /lightning/o/Report/home?queryScope=mru.
  - All-Folders-Liste: Sales-Ordner existiert (Id 00lWU00000M1173YAB, Type Report, created devops-agent 01.09.2026, last modified 24.12.2026 13:46 UTC+1 = Dev-Deploy).
  - Share-Dialog → 'Who Can Access': "This folder is not shared with anyone." (keine expliziten Sharing-Eintraege).
  - Netzwerk-Capture (ui-folder-components aura): Folder-Objekt ohne accessType/public-Feld — Org liefert im UI-Pfad kein Public-Attribut.
  - 'Public Reports'-Tab: nur Standard-Samples (Ordner 'Public Reports'); SCRUM560-Report NICHT gelistet.
  - FAZIT: accessType=Public aus dem Repo ist in Test-Org Weder bestaetbar NOCH widerlegbar (Oeffentlichkeit ist kein im UI/API exponiertes Attribut; 0 freie Licenses → Verhalten fuer Nicht-Admin nicht testbar). Nicht blockierend; DevOps in Prod bei Release pruefen (529-Notiz: Prod kann eigene Record-Pages/Ordner haben).
- Probe-Datei tests/e2e/probes/_probe560-folder.spec.ts nach Gebrauch geloescht (Tree-Rule).
- HTML-Report: test-report/index.html im Worktree; fuer Jira-Attachment in den gitignoreten test-report/-Ordner des SHARED Checkouts kopiert (Allowlist).