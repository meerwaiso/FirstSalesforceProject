# SCRUM-561 Notizen — Tester-Agent

## Org-Fakten (gemessen 24.12.2026, Test-Org) — VERIFIZIERT
- Objekt Goodwill_Geste__c vorhanden, 12 Custom-Felder + Name + OwnerId (Describe OK).
- Klassen vorhanden: GoodwillGesteHandler, GoodwillReminderBatch, GoodwillReminderScheduler, SCRUM561GoodwillTest, SCRUM561GoodwillFlsTest.
- Test-Org Aliase: Test-Org (devops-agent@cline.test), Prod-Org (devops-agent@cline.de). NIEMALS Prod.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr561, Branch feature/SCRUM-561-goodwill @ af18fb8 (= PR-Head, remote-verifiziert).
- APEX-TESTLAUF (eigener Lauf 24.12., RunSpecifiedTests beide Klassen): testsRan=15, passing=15, failing=0, passRate 100%, outcome Passed.
- PS: 4 PS (Read/Service/System/Teamleiter), 8/8 Assignments an 2 User (devops-agent@cline.test 005WU000017tEKLYA2, meerwais.osmani 005WU000017tBhRYAU).
- CronTrigger: GoodwillReminder, '0 0 5 * * ?', State WAITING, NextFireTime 2026-12-25T04:00Z (=05:00 CET), JobId 08eWU00000y46AsYAI (stimmt mit Dev-Angabe).
- ListView SCRUM561_Ueberfaellig EXISTIERT in Org (Retrieve success; Name ist SCRUM561_Ueberfaellig, NICHT Ueberfaellig wie im Design — Developer-Kommentar war korrekt).
- Report SCRUM561_Goodwill_Monatsuebersicht EXISTIERT in Org (Retrieve success, Folder Service). Report-ID noch offen (Analytics-API describe per DeveloperName = 403; Report/ReportFolder/ReportInstance nicht SOQL-querybar) -> via UI ermitteln.
- Report-Level-Sharing: 560-Notizen belegen, dass Folder-Sharing per Metadata-API NICHT verifizierbar ist (accessType fehlt im Retrieve) -> ehrlich reporten, UI-Stichprobe wenn moeglich.
- Gesten-Bestand Org: 8 records, 0 ueberfaellig (Status Zugesagt + Zusagedatum < TODAY).
- Report-XML: groupingsDown Grund__c (NICHT in columns — Org verweigert), Summe Wert_Euro__c, showGrandTotal/showSubTotals, timeFrameFilter INTERVAL_THISMONTH auf CreatedDate, scope organization, ReportType SCRUM561_GoodwillUebersicht__c.
- AC2-Abdeckung: KEINE eigene ac2-Methode, aber ac1 asserted 'Zugesagt' bei 50 EUR (AC1/AC2), ac3 testet Genau-Grenze 100 (-> Zugesagt) und 100.01 (-> ausstehend), ac4 Kontrollfall Summe genau 500 (-> Zugesagt). AC2 damit durch Artefakte gedeckt.
- FeedItem-Batch: GoodwillReminderBatch insertet pro Owner EIN FeedItem (ParentId = ownerId), Body mit Liste; @testVisible-Zaehler.

## Testklassen-Methoden (Repo)
- SCRUM561GoodwillTest: ac1_insert_persists_visible, ac3_ueber100_ausstehend, ac4_summe500_ausstehend, ac5_ablehnung_grund, ac6_erledigt_datum, ac7_batch_feeditem, scheduler_startet_batch, guard_fremde_geste_unveraenderlich, guard_wert_integritaet, bulk_200_gesten (10)
  - ACHTUNG: ac2_auto_zugesagt existiert nicht als eigene Methode! AC2 (<=100 & Summe<=500 -> auto Zugesagt) muss woanders abgedeckt sein oder FEHLT. Pruefen!
- SCRUM561GoodwillFlsTest: setup_fixture, ohne_ps_unsichtbar, service_ps_anlegen_ohne_loeschen, read_ps_vertrieb_nur_lesend, teamleiter_ps_ablehnungsgrund_editable (4 Tests)

## AC-Liste (9)
1. Erfassung auf Case (Typ, Wert, Grund, Zusagedatum) gespeichert + fuer alle mit Kundenzugriff sichtbar
2. Wert <=100 und 12M-Summe <=500 -> ohne zusaetzliche Freigabe (auto Zugesagt)
3. Wert >100 -> erst nach Teamleiter-Freigabe, Status bis dahin "Freigabe ausstehend"
4. 12M-Summe >500 -> Freigabe noetig auch bei kleinen Betraegen
5. Ablehnung mit Grund, fuer Antragsteller lesbar
6. Erledigt markiert -> Erledigungsdatum gespeichert
7. Zusagedatum ueberschritten ohne Erledigung -> Erinnerung an versprechende Person (FeedItem) + Teamleiter sieht ueberfaelligen Vorgang (ListView Ueberfaellig)
8. Monatsuebersicht: Anzahl, Gesamtsumme, Gruende — geoeffnet fuer Service, Teamleitung, PO
9. Vertrieb-Nutzer: sieht am Kunden was gegeben wurde, kein Create/Edit

## Architect-Auftraege (Kommentar 25027)
- funktional AC1-AC9 gegen Test-Org
- Guard c0 zusaetzlich per UI (fremder Service-User setzt Freigeber/Erledigungsdatum an fremder Geste -> muss scheitern)
  - ABER: Test-Org hat nur 2 Lizenzen, beide User tragen alle PS, nur devops-agent-Session verfuegbar -> UI-Negativtest als zweiter User nicht moeglich; Apex-runAs-Negativtest (guard_fremde_geste_unveraenderlich) ist der Nachweis (ADR-4, Haus 445).
- AC8: Report-Level-Sharing in Test-Org pruefen (Org-Schritt)
- AC7: ListView Ueberfaellig + Scheduler-Lauf (Job 08eWU00000y46AsYAI, 05:00)
- Negativ-Pflicht: Negative-Access-Test gegen eingeschraenkten Nutzer (Vertrieb ohne Edit-PS) -> FlsTest read_ps_vertrieb_nur_lesend (runAs)

## Plan
1. Apex-Testlauf RunSpecifiedTests (beide SCRUM561-Klassen) in Test-Org
2. Org-Verifikation: PermissionSetAssignment (8/8), CronTrigger (GoodwillReminder), ListView Ueberfaellig (Retrieve), Report (Retrieve + Sharing-Check)
3. AC2-Luecke klaeren (Methode fehlt im Func-Test?)
4. E2E-Seed via Apex (Case+Account+Gesten), E2E-Spec tests/e2e/SCRUM-561.spec.ts (AC1 UI, AC3/AC5/AC6 Statusflüsse, AC8 Report oeffnen+Summen, AC4 via Seed-Historie)
5. AC7 Live: Seed ueberfaellige Geste, Batch manuell ausfuehren, FeedItem pruefen, Cleanup
6. Coverage-Tabelle, Handoff

## Befunde
- Report-ID 00OWU00000SOTtZ2AX (via Global-Search-Sonde; Analytics-Describe per DevName = 403, per Id = 200/leer; Report/ReportFolder/ReportFolderShare nicht SOQL-querybar, analytics/folders = 404).
- Report-Level-Sharing OR SEITE: NICHT verifizierbar — 4 Wege tot (Describe leer, folders 404, FolderShare INVALID_TYPE, Metadata-Retrieve verwirft accessType = Haus-560-Beleg). SOURCE deklariert <accessType>Public</accessType> in Service.reportFolder-meta.xml (Retrieve ueberschrieb die Datei -> zurueckgerollt). DevOps-Prod-Org-Schritt beim Release bleibt offen (Dev-Handoff 25024).
- AC1 Related-List: Account-Layout-Delta lists Geste_Typ/Wert/Status/Zusagedatum — KEINE Name-Spalte, GG-xxxx wird nicht gerendert (Screenshot-Befund 24.12.). Assertion daher auf Heading + Zaehler (1) + Zeilenwerten.
- Seed-Regex-Falle: 'Freigabe ausstehend' enthaelt ein Leerzeichen -> (\S+) matcht nur 'Freigabe' und wirft das Folgesegment aus dem Takt. Explicit picklist values im Regex.
- Clean-File-Falle: delete List<Id> -> Compile-Fehler 'DML requires SObject'; List<FeedItem> bauen.
- Probe-Ruestzecke: _probe561b hatte 'probe561b feeditem' (0D5WU00000jNMcF0AW) erzeugt -> manuell geloescht. FeedItem 0D5WU00000jLV0T0AW (SCRUM-509) NICHT angefasst (fremd).
- E2E-Verikte: smoke 2/2; e2e-run.sh --all: 6 passed 0 failed of 6 (1m21s); npm-run (HTML-Reporter): 6 passed (1.4m). Apex 15/15. Fixtures nach Lauf: 0 (afterAll-Sweep verifiziert, Gesten-Total zurueck auf 8).
- Guard c0 UI: nicht moeglich (2 Lizenzen, beide User mit allen PS, nur devops-agent-Session) — Nachweis = Apex-runAs guard_fremde_geste_unveraenderlich (enthalt c0-Block: fremd setzt Freigeber/Erledigungsdatum -> refused + assertNotEquals), passed im 15/15-Lauf. ADR-4/Haus 445.
- AC9 UI-Negativtest: gleiche Limitierung; Nachweis = FlsTest read_ps_vertrieb_nur_lesend (runAs: accessible, not createable/updateable, Update verweigert), passed.
- AC2: keine eigene ac2-Methode (Design-Matrix nannte ac2_auto_zugesagt) — abgedeckt durch ac1 (50 EUR -> Zugesagt), ac3 (Grenze 100 -> Zugesagt / 100.01 -> ausstehend), ac4 (Kontrolle Summe 500 -> Zugesagt) + Live-Seed (alpha 50 EUR -> Zugesagt, Readback) + E2E-UI. Doku-Abweichung, kein Defekt.
- CI: Run 51645889043 (Head vor Notizen-Commit) = success; Notizen-Push startet neuen Lauf -> vor Handoff auf gruen pruefen.
- Artefakte: tests/e2e/SCRUM-561-gutmachungs-geste.spec.ts (6 Tests), scr561-e2e-seed/batch/clean.apex. HTML-Report: test-report/index.html -> Shared-Checkout test-report/SCRUM-561-index.html (Jira-Anhang).
- Commits: 585b8b9 (Notizen Phase 1), 652b128 (Spec+Fixtures), dc5bd2c (Regex+Clean-Fix), 03b794a (AC1 pollen), 9a65183 (AC1 Related-List-Assertion).