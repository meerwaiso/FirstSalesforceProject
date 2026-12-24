# SCRUM-563 Notizen — Tester-Agent

## Ticket
Bug: FollowupMonitoringHandler.recalculate — Inline-SOQL im For-Each-Header mit Bind
wirft im Testkontext 'System.QueryException: Variable does not exist: tmpVar1'.
Split aus SCRUM-562 (Architect 25038, Option b). Fix-Branch bug/SCRUM-563-followup-tmpvar1
(2 Commits: bba0382 Fix + 9d97e65 Regressionstest), PR #305, Architect APPROVED (25043).

## Worktree
/home/fino/Desktop/SoftwareProjects/Salesforce/SCRUM-563-worktree @ 9d97e65 (= origin, verifiziert).
Achtung: untracked apex-gate.json im Worktree — NICHT mine (Dev-Messung), nicht committen.

## Architect-Auftraege (25043)
1. tmpVar1-Pfad live in Test-Org (Opportunity-Amount-Aenderung -> Followup-Kette ohne Exception)
2. 459-FLS-Suite (Negativ-Access) bleibt gruen
3. Negativ-Pflicht vor Done
+ Architect vermerkt Luecke: dedizierter Vor-Fix-Rot-Lauf des exakten Regressionstests steht aus
  (nicht blockierend).

## Org-Fakten (gemessen 24.12.2026, Test-Org)
- DEPLOYTER Handler-Body (= Branch-Stand): oppIdList vorhanden TRUE,
  Q2-Query extrahiert ('List<Followup_Obligation__c> obligations = [SELECT') TRUE,
  Inline-For-Each-Header-Rest FALSE. -> Fix ist live in Test-Org.
- EIGENER Apex-Lauf (RunSpecifiedTests, 707WU00001ceEkl): MonitorTest 12 Pass,
  FlsTest 3 Pass, 0 Fail. (GROUP BY ApexClass.Name/Outcome ueber ApexTestResult.)
- MonitorTest deklariert 12 Method-@isTest (13. Marker = klassenebene) -> 12/12 gelaufen =
  Vollstandigkeit; FlsTest deklariert 2 Method-@isTest + 1 @TestSetup, Org-Body identisch
  zum Repo (3 Pass-Zeilen — dritte Zeile vermutlich TestSetup-Zahlung, unkritisch: 0 Fail).
- ApexTestResult-Tooling-Feld 'TestMethod' ist in dieser Org nicht querybar
  (MALFORMED_QUERY 'unexpected token') — Methode-nach-Wais war nur ueber
  Deklarations-Count + Org-Body-Verify moeglich.

## Fix-Anatomie (Diff origin/master)
- Q1: 'List<Id> oppIdList = new List<Id>(opportunityIds)' + beide Queries binden die Liste
  (Haus-488-Muster: IN :Set wirft tmpVar1 im Testkontext).
- Q2: Obligations-Query AUS dem For-Each-Header in Variable gezogen (List-Kopie allein
  half nicht — Dev-Befund 707WU00001ceM1p Zeile 139).
- Regressionstest scrum563_oppAmountChangeRunsRecalculateChain: frischer SObject
  (byName-Cache traegt IsClosed -> Guard wuerde abweisen), ueberfaellige Obligation,
  assertiert abgeleiteten Zustand (Followup_Required, Overdue, Count=1) — nicht nur
  Exception-Freiheit.

## CI
- Run 51672038020 auf bug/SCRUM-563-followup-tmpvar1: success (PR #305, Head 9d97e65,
  OPEN, MERGEABLE — per gh pr view verifiziert).

## Falsifikation/Diag (SCRUM563DiagOldPatternTest, temporäre Test-Artefakte)
- Diag-Klasse im Worktree erstellt + deployt; 3 Messläufe:
  707WU00001ceFxe, 707WU00001ce8DIYAY, 707WU00001ceadBYAQ.
- Befund 1: LIST-Bindung im For-Each-Header ueberlebt im simplesten Testkontext
  (kein tmpVar1) — das isolierte altes Muster ist dort NICHT reproduzierbar.
- Befund 2: SET-Bindung (ex altes Handler-Muster, Haus-488) ueberlebt auch im
  QUEUEABLE-Kontext bei stopTest ('SURVIVED rows=0').
  -> Der Defekt ist KONTEXT-ABHAENGIG: er tritt nur in der vollstaendigen
  Trigger-Kette auf (Opportunity-Update -> Guard/Monitor-Trigger -> Handler),
  nicht in isolierten Mustern. Falsifikation IM ISOLIERTEN nicht erbracht —
  ehrlich reporten; Dev-Messung 562 (707WU00001ceM1p) bleibt einziger Defekt-
  Beleg, Luecke wie vom Architect (25043) vermerkt: nicht blockierend.
- Befund 3 (Kontrolle): FIX-MUSTER (Query extrahiert + List-Kopie) laeuft mit
  echter Datenzeile (1 Obligation, n=1) — gruen.
- Regression 459-Nachbarsuiten EIGENER Lauf (707WU00001cegsPYAQ + Doppellauf
  707WU00001ceVx7YAE): SCRUM488AbsenceFixtureTest 10/10 + SCRUM495FollowupFlsCauseTest
  3/3 = 13/13 Pass, 0 Fail. Deklarations-Count gegen Ergebniszeilen gegengezaehlt
  (10+3 deklariert = 13 gelaufen — keine stumm uebersprungene Methode).
- ApexTestResult-Quirk: GROUP-Befragungen und ORDER BY CreatedDate/TestRunDate=TODAY
  lieferten fälschlich 0 Zeilen;zuverlaessig ist WHERE AsyncApexJobId = '<18-Zeichen-ID>'.
- Queueable-Rueckkanal im Testkontext: die eingeordnete Instanz laeuft auf einer
  DESERIALISIERTEN KOPIE — Instanz-Felder kommen nicht zurueck (erst 'result=null'
  danach veraendert). Static-Feld auf der TOP-LEVEL-Testklasse teilt sich die Kopie
  (Innere Klassen duerfen kein static — Compilierfehler).
- Loesch-Problem: Deny-Rule verbietet destructiveChanges-Deploys -> Diag-Klasse
  NICHT aus der Org loeschbar. Klasse daher als GRUENE Messung ueberschrieben
  (RunSpecifiedTests beim Deploy: 3/3 Pass) und mit Committ — sie bleibt in
  Test-Org + Repo als dokumentierte Messung, keine rote Voll-Suite.

## Plan
1. [x] Org-Handler-Body = Fix verifiziert
2. [x] Eigener Apex-Lauf 459-Suite: 15 Ergebniszeilen, 0 Fail
3. [x] Falsifikation/Diag — Ergebnis: isoliert NICHT reproduzierbar (Befund 1+2),
       Fix-Muster-Kontrolle gruen (Befund 3); Luecke ehrlich reporten.
4. [x] Regression 488/495: 13/13 Pass (eigener Lauf)
5. [x] Diag-Klasse gruene Version deployt (3/3) — Org-Zustand sauber
6. [ ] Notizen + Diag-Klasse committen, pushen, CI auf neuem Head abwarten
7. [ ] Verdict-Handoff: gruen -> DevOps-Agent / Spalte Deployment; PR #305 Merge
       durch DevOps (Head aendert sich durch Docs-/Test-Commit — in Kommentar nennen);
       danach 562 rebasen.

## Verdict (24.12.2026)
GRUEN mit dokumentierter Luecke: Fix live + verifiziert, alle Suiten eigenest
Lauf 0 Fail (459: 12+3, 488/495: 13/13, Diag: 3/3), CI success auf PR-Head,
Falsifikation isoliert nicht erfuellbar (kontextabhaengiger Defekt) — wie vom
Architect als nicht blockierend vermerkt. -> DevOps-Agent / Deployment.