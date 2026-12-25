# SCRUM-562 Notizen — Tester-Agent

## Ticket
Story "Rahmenverträge: zugesagtes Jahresvolumen und Discount-Level automatisch
erfassen und verfolgen", High. Scope 1–10 in der Description = AC-Grundlage
(kein separater AC-Abschnitt im Ticket; Design-Doc hat ADRs 1–13).
Spalte Testen, Assignee tester-agent (beide korrekt, Read-back 09:37).
PR #304, Branch feature/SCRUM-562-rahmenvertraege, Head 7852dcf
(rebased auf master fcfdb2e = 563-Merge; Handler-Diff leer), MERGEABLE,
CI gruen (Run 51751602122). Architect-APPROVED 25049, Uebergabe 09:29.

## Worktree
/home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-562 @ 7852dcf.

## Architect-Pruefpunkte (25049)
1. Scheduler-Live-Integrationsnachweis (System.schedule = Laufzeit; kein
   Execution-Nachweis in Notizen/Handoff; code-seitig schedulerStartsBothBatches).
2. Report-AC: Zaehlung erst nach Backfill der 40 Altvertraege — '0 Records'
   = unerfuellt. Ordner-Freigabe 'Sales' = Org-Setup-Schritt (Haus 394/550/561).
3. E2E-Spec fuer Report in Tester-Shape (Haus SCRUM-378: tests/e2e/
   SCRUM-378_lead-nachfassliste.spec.ts existiert) — nicht im PR.
4. Negativ-Access-Test (Service-PS sieht Existenz, nicht Betraege) gegen
   restricted User vor Done.

## Spec v2 (Nutzerbestaetigungen 24.12., Architect 25035)
- Midpoint-Schwelle UNTER 40 % (strikt <; 40 % genau warnt NICHT, 45 % nicht),
  als WarnConfig-MDT SCRUM562_WarnConfig__mdt Record 'Standard'
  (Gefaehrdung_Schwelle_Prozent__c=40, Erneuerungserinnerung_Tage__c=90),
  Source-Deploy, keine Org-Step noetig. Fallback-Konstanten 0.4/90.
- Rabatt ueber Level = 509-Freigabepfad (Auto-Antrag, Close-Won-Gate,
  Entscheidung+Begründung), kein Hardblock.

## Org-Fakten (gemessen 25.12.2026, Test-Org)
- PS-Zuweisung 4/4: Sales+Service je an 005WU000017tEKLYA2 (devops-agent@cline.test)
  UND 005WU000017tBhRYAU (Meerwais Osmani). Read-back OK.
- WarnConfig-MDT: Record 'Standard' mit 40/90 verifiziert.
  **SOQL-Syntax: FROM SCRUM562_WarnConfig__mdt** (mdt-Suffix! __c => INVALID_TYPE).
  EntityDefinition.listet den Typ als 'SCRUM562_WarnConfig__mdt'.
- 18 Klassen in Org = 10 Framework + 8 Test (Repo-Stand), 509-Config: 1 Record
  (Org-Step 5 erfuellt). Report liegt in Ordner **Sales**
  (force-app/main/default/reports/Sales/SCRUM562_Rahmenvertraege_Uebersicht).
- Report-Spalten (Meta): Name(AutoNumber), Start, Ende, Sum Zugesagt, Sum Erreicht,
  Aktive_Stufe_Nr, Gueltiger_Rabatt, Fehlbetrag, Ist_Gefaehrdet; Filter
  Ende_Datum >= TODAY; Summary format; Gruppierung Kunde__c.Name.
- **CronTrigger LEER** — Org-Step 1 (System.schedule, Developer-Pflicht laut
  Design-Tabelle) wurde nie ausgefuehrt. BEFUND fuer den Report. Code-Pfad live
  stattdessen per Database.executeBatch belegt (unten).
- **Rahmenvertrag__c.Name = AutoNumber 'RV-{0000}'** (Label 'Vertrags-Nr.') —
  NICHT schreibbar (Compile-Fehler im Seed bestaetigt). Fixture-Identifikation
  ueber Account-Namen TEST-562-E2E-* + Semi-Join Kunde__c.
- Analytics-API fuer Report-Id tot (wie 561): describe 403/leer, Listen-Endpoint leer.

## Seed + Live-Nachweise (25.12., Laeufe in Jira-Kommentar referenziert)
- Seed: tests/e2e/scr562-e2e-seed.apex — v1=a0pWU000001eN6zYAE (RV-0002, Group+Level),
  v2=a0pWU000001eN70YAE (RV-0003, Gefaehrdet+Erneuerung), v3=a0pWU000001eN71YAE
  (RV-0004, abgelaufen); Accounts acc1/1a/1b/2/3 = 001WU00002QQxVtYAL/uYAL/vYAL/
  wYAL/xYAL. 4 Queueable-Recalc-Jobs (707WU00001ciVXq/o/p/r) Completed, 0 Errors.
- Recalc-Readback (echter Org-Kontext): V1 Erreicht=130000 (90k+40k zaehlen,
  30k ausgeschlossene Tochter zaehlt NICHT), Stufe 2, Rabatt 8, Fehlbetrag 70000,
  Gefaehrdet=False. V2 Erreicht=30000, Stufe 1, Rabatt 5, Gefaehrdet=TRUE
  (computeRisk: Midpoint vorbei, 30%<40%). V3 Erreicht=0 (abgelaufen, uebersprungen).
- Scheduler-Live-Beleg: tests/e2e/scr562-e2e-batches.apex (Database.executeBatch
  beide Batches, Chunk 50) — Marker RV-0003: Risk+Erneuerung beide
  2026-12-25T08:41:26Z; RV-0002/RV-0004 KEINE Marker (korrekt).
  FeedItems auf USER-Feed (ParentId=User, NICHT Vertrag — Notifier-Design):
  Risikowarnung '< 40.00%' (MDT-Wert im Text!) + Erneuerungserinnerung
  'laeuft am 23.02.2027 ab'. EmailMessage heute: 4 (Mail-Kanal laeuft).
- **Kosmetischer Befund**: RiskBatch Zeile 57 konkateniert v.Kunde__c (rohe Id)
  statt Kunde__r.Name — Warnung zeigt 'Kunde: 001WU...'. Nicht blockierend
  (AC erfuellt: Benachrichtigung mit Betrag/Daten/Schwelle), im Report nennen.
- ApexTestResult-Rows werden in dieser Org scheinbar schnell purged:Job cj1Tx
  (eigener 8-Klassen-Lauf, Completed/0 Errors) UND der Architect-Job cj5Ij
  (25 Tests) lieferten 0 Zeilen —zuverlaessig ist nur der DEPLOY-Pfad mit
  --test-level RunSpecifiedTests (Inline-runTestResult, bewaehrt in 563).

## FlsTest-Ansatz (geprüft, Haus 553)
@TestSetup legt 3 User mit Profil 'Standard User' an (sales/service/outsider),
weist Sales-PS an 'sales', Service-PS an 'service', 'outsider' ohne PS;
runAs + getDescribe().isAccessible() auf 10 kritischen Feldern. Echte
Negativ-Pruefung gegen restricted User — kein Metadata-Check. 4 @isTest-Methoden.

## E2E-Report-Spec (in Arbeit)
- Haus-Shape: 378 (goto /lightning/r/Report/<Id>/view) + SCRUM-538/529-Muster
  (custom ReportType => ARIA-Zeilen; frame.locator('body').ariaSnapshot();
  nur 'row "-Zeilen zaehlen; Total-Records-Zeile zweimalig 4s Abstand;
  test.setTimeout(240000)).
- Report-Id noch offen: Analytics-API tot -> Probe-Spec (globale Suche/Reports-
  Home) oder Runtime-Navigation; danach hardcoden (378-Stil) mit Kommentar.
- Run ueber scripts/e2e-run.sh (nie nacktes npx); Smoke zuerst; --all = Handover.
- Cleanup: tests/e2e/scr562-e2e-clean.apex (nach Evidenz, Sweep-Verifikation).

## Plan
1. [ ] Eigener Apex-Lauf: 8 SCRUM562-Klassen (RunSpecifiedTests)
2. [ ] Org-Zustand: Objekte, PS-Zuweisung, MDT, CronTrigger, Report, Layouts, Tab
3. [ ] Scheduler-Live-Beleg (Batch manuell + CronTrigger-Pruefung)
4. [ ] Report-AC: Seed (Vertrag+Stufen+Won-Deals+Ausnahme), Recalc, Zeilen zaehlen
5. [ ] E2E-Spec Report (SCRUM-378-Shape), Smoke zuerst, dann e2e-run.sh
6. [ ] Negativ-FLS: FlsTest-Ansatz prüfen + eigener Lauf
7. [ ] Coverage-Tabelle, Verdict, Handoff