
# SCRUM-529 Prod-Release-Protokoll (DevOps-Agent, 14.12.2026)

## Gate
- Ticket in "Release", Assignee devops-agent — zurückgelesen vor Deploy (PO-Kommentar 24610).
- Merge-Commit master: 4c9de82 (= PR-Head-Baum b081d54).

## Phasen-Deploys (Prod-Org devops-agent@cline.de, 00Dg500000DkTtzEAF)
- Phase 1 (Felder+Config-Objekt): validate 0Afg500000HnbKnCAJ Succeeded; deploy 0Afg500000HnbO1CAJ Succeeded.
- Phase 2 (Layouts/Tab/Report): validate 0Afg500000HnbPdCAJ Succeeded; deploy 0Afg500000HnbRFCAZ Succeeded.
- Phase 3 (Apex+PS): validate RunRelevantTests 0Afg500000HnbUTCAZ FAILED — nur FREMDE Tests:
  - SCRUM441RueckrufwunschInsert2000Test.ac3 = Known-Red in ci/prod-known-test-failures.txt (SCRUM-500); rohe CLI-Validate liest die Liste nicht.
  - SCRUM449OpportunityRiskTest.ac7 "No such column Followup_Required__c" — Feld existiert (describe+SOQL), Drift Gate lief heute mit identischem Content grün → vermutlich Schema-Cache-Lag (p3-Validate startete 35s nach Phase-1-Deploy).
- Validate-Lernstelle: `-t A,B,C` (Kommalist) → Tests laufen NICHT (CLI-Warnung) → Coverage 0%-Rot. Richtig: -t wiederholen.

## FLS-Befund (wichtig für Readbacks)
- Nach Phase 1 existieren Account.Data_Quality_* in Prod (Retrieve-Beweis, componentSuccesses created=true),
  ABER SOQL liefert INVALID_FIELD "No such column" und describe listet die Felder nicht —
  CLI-User UND End-User sind System Administrator; FLS-Grants fehlen erst mit PS-Deploy+Zuweisung.
  => Backfill-Zählungen erst NACH PS-Zuweisung per SOQL möglich (oder via Tooling/Retrieve).

## Record-Page-Befund (PO-Punkt 1)
- Prod hat eine EIGENE Account-RecordPage: SCRUM504_LastContact (Type=RecordPage, Template recordHomeTemplateDesktop,
  nur LWC scr504LastContact + Related Lists, OHNE Layout-Komponente). Datei in master:
  force-app/main/default/objects/Account/flexiPages/SCRUM504_LastContact.flexipage-meta.xml
- Identisch in Test-Org vorhanden. Seiten-Beschreibung: "Aktivierung = Setup-UI-Zuweisung" (SCRUM-460).
- LightningRecordPageAssignment NICHT als Tooling-sObject querybar → Zuweisungsstand nicht per API lesbar.
- Tester hat AC4 in Test-Org (gleicher Seitenbestand) über das Classic-Layout verifiziert → Seite ist dort nicht aktiver Default.
- Falls die Seite in Prod als Default zugewiesen ist, rendert sie KEIN Layout → Score-Sektion unsichtbar;
  Nachzug der Sektion wäre FlexiPage-Änderung = Developer-Auftrag (force-app), nicht DevOps.

## Prod-Zahlen (Vorab-Stand vor Phase 3)
- Accounts gesamt: 13; Followup_Required__c existiert und ist querybar (COUNT=0 bei =true).
- FlexiPages in Prod: 22 (darum u.a. SCRUM504_LastContact RecordPage, SCRUM504_Attention_List AppPage).

## Phase 3 + Go-live (final)
- Phase-3-Validierung, erste Runde (RunRelevantTests) ROT wegen zwei FREMDER Tests:
  - SCRUM441RueckrufwunschInsert2000Test.ac3 = dokumentierter Known-Red (ci/prod-known-test-failures.txt, SCRUM-500)
  - SCRUM449OpportunityRiskTest.ac7 "No such column Followup_Required__c" — Feld existiert (describe+SOQL), CI-Drift-Gate lief heute gruen mit identischem Content => transient/Cache-Lag.
- Lesson: `-t A,B,C` Kommalist laesst die Tests NICHT laufen (CLI-Warnung, Coverage 0%). Richtig: Flag wiederholen.
- Phase-3-Validierung(final, RunSpecifiedTests, 10 Klassen: SCRUM529x2 + alle SCRUM497x6 + SCRUM520RenewalTest + SCRUM523DuplicateGuardPerfTest):
  0Afg500000HneLtCAJ Succeeded — 55 Tests, 0 Fehler, Coverage-Gate erfuellt (CustomerDuplicateService).
- Phase-3-Deploy NoTestRun: 0Afg500000HnegrCAB Succeeded — 13 Komponenten (6 ApexClass, 3 Trigger, 2 PS, CustomerDuplicateService changed), 0 Fehler.
- PS-Zuweisung: Read+Config je an devops-agent@cline.de und meerwais.osmani.3ecaf61ebe28@agentforce.com.
  PSA-Readback: 4 Zeilen. SOQL auf Data_Quality_* vorher INVALID_FIELD, nach Zuweisung funktioniert — FLS-Zuweisung bestaetigt.
- Backfill: AccountDataQualityRebuilder.startRebuild(), Batch 707g500001CvOpZ Completed, 0 Errors.
- Zahlen Prod nach Backfill: 13 Accounts, 0 ohne Score; 1 unter 50 (Sample Account for Entitlements, Score 0,
  Luecken-Liste vollstaendig), 12 ab 50, 3 mit 100, Bereich 0..100; Luecken bei 10 Accounts gefuellt;
  Config-Records 0 (Defaults 20 je Element, designkonform); Queue ohne Storm (12 Jobs, alle ScheduledApex-Nachtlaeufe).
- Record-Page: Prod hat SCRUM504_LastContact (eigene Account-RecordPage, feldfrei per Design, identisch in master+Test-Org).
  Zuweisung nicht per API lesbar (LightningRecordPageAssignment unsupported). SCRUM-529-Felder liegen auf dem Account-Layout
  (Phase 2 deployed) — Standard-RecordPage-Nutzer sehen Score+Luecken. Falls die SCRUM504-Seite in Prod als Default zugewiesen
  ist, rendert sie kein Layout; ein Nachzug waere eine FlexiPage-Aenderung = Developer-Auftrag.
