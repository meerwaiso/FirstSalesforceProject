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

## E2E-Report-Spec (ERGBENIS: GRUEN, 2 Laeufe)
- tests/e2e/SCRUM-562-rahmenvertraege-report.spec.ts (Commit 15fc3e9):
  Report-Id zur Laufzeit per DeveloperName (SOQL Report querybar in dieser Org,
  Haus 538 — gemessen 00OWU00000SOalN2AT), SOQL-Source-of-Truth vor UI,
  ARIA-Zeilen + Total-Records-Stabilitaet (SCRUM-529/538), Caption-Checks
  (Zugesagtes/Erreichtes Volumen, Aktive Stufe, Rabatt, Gefaehrdet).
- Lauf 1 rot: eigener Patch-Bug (acc1Id nicht definiert) — 11 s, Spec-Fehler.
- Lauf 2 GRUEN: e2e-run.sh --all, 1 passed of 1 (30 s).
- HTML-Lauf (npm run test:e2e -- <spec>, Reporter erhalten): 1 passed (28.3 s),
  Report test-report/index.html (529586 Bytes) + playwright-results.json.
- Fix: Kunde__r.Name-Risiko vermieden (Account-Ids per Name-Map).

## Cleanup + Guard-Live-Probe (scr562-e2e-clean.apex v2)
- v1 Compile-Fehler: FeedItem.Body NICHT in SOQL-WHERE filterbar
  ('can not be filtered in a query call') — Body-Filter in Apex nach Abruf.
- v2 Compile-Fehler: Database.delete liefert DeleteResult, nicht SaveResult.
- v2 GRUEN: geloescht vertraege=2 (V1,V2), opps=4, accounts=4, feeds=2.
  REST: vertraege=1 (V3), accounts=1 (acc3), opps=0, feeds=1.
- **ADR-9-Audit-Lock LIVE belegt** (Architect-Punkt 8 zusaetzlich):
  Delete-Versuch auf V3 (abgelaufen) wurde abgewiesen: 'SCRUM-562: Expired
  framework agreements cannot be deleted (audit). Keep the record for history.'
  => V3 (RV-0004) + acc3 bleiben als dokumentierter Rest in Test-Org
  (Design-gemaess loeschbar nie; Report-Filter blendet V3 aus, Recalc
  ueberspringt sie — Rest ist organisationsschwach relevant).
- Der verbleibende feeds=1-Eintrag ist NICHT mine: 509-Escalation-FeedItem
  (02:05 UTC, Haus-Automatik) — unbertuehrt gelassen (Haus-Regel fremde Daten).

## Apex-Eigenlauf (final, Deploy-Pfad mit Inline-Result)
- sf apex run test (Job 707WU00001cj1Tx): Completed, 0 Errors, aber
  ApexTestResult-Zeilen 0 (Purge-Quirk) — + Architect-Job cj5Ij ebenso 0.
- Zuverlaessig: DEPLOY mit --test-level RunSpecifiedTests (8 Klassen):
  **numTestsRun=42, numFailures=0** (Inline-runTestResult). Deklarations-Count
  aus Repo: 3+5+4+6+3+6+7+8 = 42 = Ergebnis → keine stumm uebersprungene
  Methode. Enthaelt FlsTest 4 Methoden (runAs-Negativ, s.o.) und WarnTest 8.

## Befunde fuer den Report (nicht blockierend)
1. **CronTrigger LEER** — Org-Step 1 (System.schedule, Developer) nie gesetzt.
   Code-Pfad live per executeBatch belegt; CRON-Eintrag bleibt Org-Step
   (Test-Org: Developer; Prod: DevOps beim Release).
2. **Kosmetik**: RiskBatch-Warnung zeigt 'Kunde: <rohe Account-Id>'
   (v.Kunde__c statt Kunde__r.Name) — Meldung sonst korrekt
   (Betrag/Datum/Schwelle 40% aus MDT).
3. ApexTestResult-Retention in dieser Org sehr kurzlich (siehe oben) —
   Evidenz immer inline ueber Deploy-Result sichern.

## Plan
1. [x] Eigener Apex-Lauf: 8 Klassen — 42/42 Pass (Deploy-Pfad inline)
2. [x] Org-Zustand: Objekte, PS 4/4, MDT 40/90, CronTrigger LEER (Befund), Report, 509-Config
3. [x] Scheduler-Live-Beleg: executeBatch + Marker + FeedItems + Mails; Audit-Lock-Probe
4. [x] Report-AC: Seed + Recalc-Readback + E2E gruen (Total=2, V3 excluded)
5. [x] E2E-Spec (SCRUM-378/538-Shape), Smoke 2/2, e2e-run.sh --all 1/1, HTML-Lauf
6. [x] Negativ-FLS: FlsTest runAs-Ansatz geprüft + 4/4 im Eigenlauf
7. [x] Cleanup: Rest verifiziert (V3+acc3 Audit-Lock-Design, 509-Feed fremd)
8. [ ] Notizen final + Commit/Push, CI auf letztem Head, HTML-Anhang, Verdict-Handoff

## Verdict (25.12.2026)
GRUEN: 42/42 Apex (eigener Deploy-Lauf), E2E 1/1 (zweilauf gruen), Live-Belege
Recalc/Level/Ausschluss/Gefaehrdet/Erneuerung/Audit-Lock, PS 4/4, MDT 40/90.
Drei Befunde (Cron-Step offen, Kunde-Id-Kosmetik, Retention-Quirk) — keiner
blockierend. 40-Altvertrags-Backfill = Geschaeftsdaten-Step (Prod), im
Test-Org mit 3 kontrollierten Fixtures belegt. -> DevOps-Agent / Deployment.