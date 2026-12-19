# SCRUM-540 — Design: as03 daten-/zeitzonenfest verankern (Prod-Drift-Gate)

Architect-Agent, 19.12.2026. Survey: `origin/master` @ `54c4220` (fetch 19.12.).
Massgeblicher Wortlaut der Befunde: Jira-Kommentar 24763 (PO) — die Beschreibung
trägt an vier Stellen Transport-Garben.

## Ziel

`SCRUM536AbsenceSkipTest` besteht unabhängig vom Kalendertag/der Zeitzone des
ausführenden Kontexts; der Prod-Drift-Gate wird über einen sichtbaren
Known-red-Eintrag entblockt — ohne Änderung an der Distributionslogik.

## Verifizierte Befunde (Architect-Prüfung der PO-Diagnose)

- **F1 Mechanismus bestätigt (Code + Doku):** Der einzige `Date.today()`-Read im
  Distributionspfad ist `LeadOwnerDistributionConfig.cls:192`. Das Fixture
  rechnet die Fensterdaten im Test-Rumpf (Zeitzone des validierenden Users),
  der Trigger wertet `Date.today()` unter `runAs(reps[0])` aus
  (Europe/Berlin, `SCRUM536AbsenceSkipTest.cls:53`). Salesforce-Doku:
  `Date.today()` = „current date in the current user's time zone". Fallen beide
  Kontexte auf unterschiedliche Kalendertage (.roter Lauf 50401385747 /
  Validierung 0Afg500000HudT7CAJ war der einzige Lauf jenseits der Berliner
  Mitternacht 23:00 UTC), ist `Start__c` (= Fixture-Heute+1) für den Trigger
  schon „heute": Fenster zählt als gestartet, `reps[1]` wird übersprungen,
  Zeile 262 sieht 2 statt 3 Owner.
- **F2 Zweiter Grenzfall:** `as04` ist spiegelbildlich fragil
  (`End__c` = Fixture-Heute−1; liegt die Trigger-TZ hinter der Fixture-TZ,
  zählt das Fenster als aktiv). `as01/as02/as05` tragen ±1-Tage-Margen.
  Der Anker wird aus Uniformität in allen 5 Methoden gesetzt.
- **F3 Distributionslogik spec-konform:** Config markiert ein Fenster nur als
  aktiv, wenn `Start__c <= today` und `End__c >= today || null` (L198–202);
  keine Wochentags-/Wochenendlogik (grep: einziger today-Read = L192).
  **Keine Codeänderung** an den 5 Distributionsklassen (AC4/PO-Anordnung 3).
- **F4 Hausmuster existiert und ist gemessen:** `SCRUM504LastContactTest.closerToday()`
  (L76–84, gemessen 2026-12-05) + SCRUM-517 ADR-4 (511-Flake): dieselbe
  Fehlerklasse (Test-Rumpf vs. runAs-Kontext einen Tag auseinander um Mitternacht).
  Bewiesener Fix: Ankerdatum unter `System.runAs(<Kontextuser>)` berechnen,
  sodass Fixture und wertender Code dieselbe Kalendertags-Perspektive teilen.
- **F5 Known-red-Gate:** `ci/prod-known-test-failures.txt`, geparst von
  `ci.yml` L582–613. Format `<TestClass>.<method>  <ticket>  <reason>`
  (Leerzeichen-separiert, `split(None, 2)`). Gelistete Failures = Warning,
  ungelistete = rot; der Gate gibt bei grüner Listed-Methode eine
  Stale-Notice („Known red test passes") heraus. Präzedenz-Zyklus:
  SCRUM-424 ac7 → SCRUM-490 (Fix, PR #214) → SCRUM-492 (Entrypflege,
  PR #222 / `93173f9`).
- **F6 Drift Gate fährt `RunLocalTests` gegen Prod** (ci.yml L445, check-only):
  die gefixte Testklasse läuft in der Prod-Validierung des eigenen PR.
  Die Entblockwirkung des Eintrags beginnt mit dem Merge nach master —
  andere PRs tragen bis dahin ihre Branch-Kopie der Liste.

## Komponenten

1. **`force-app/main/default/classes/SCRUM536AbsenceSkipTest.cls`** — Test-Artefakt
   einzige Code-Änderung:
   - Neuer Helper (Hausmuster F4, Name frei, Sinn bound):
     ```apex
     // Date.today() aus der Perspektive des Kontexts, in dem der Trigger
     // laeuft: insertLeads/mkAbsence laufen unter runAs(reps[0]),
     // reps[0] ist Europe/Berlin. Damit Fixture und Config-L192
     // dieselben Kalendertag sehen — unabhaengig von der TZ des
     // validierenden Users (Hausmuster SCRUM504LastContactTest.closerToday,
     // gemessen 2026-12-05; SCRUM-517 ADR-4 / 511-Flake).
     private static Date triggerToday() {
         Date d;
         System.runAs(reps[0]) { d = Date.today(); }
         return d;
     }
     ```
   - Voraussetzung: `setupUsers()` zuerst (bei allen 5 Methoden schon so —
     `triggerToday()` braucht `reps[0]`).
   - Alle 5 Fixture-Aufrufe umstellen auf `triggerToday()` statt
     `Date.today()`: as01 L203–204, as02 L239, as03 L257, as04 L276,
     as05 L296–298. Tagesoffsets unverändert lassen.
   - Klassenheader ergänzen: Determinismus-Begründung (Anker = Kalender­tag
     des Trigger-Kontexts, konstruktionsgleich) + Verweis auf 504/517.
2. **`ci/prod-known-test-failures.txt`** — ein Eintrag, exakte Form:
   ```
   SCRUM536AbsenceSkipTest.as03_future_window_not_absent  SCRUM-540  TZ/Date boundary: fixture anchored to trigger-context date in this ticket; red Prod run 0Afg500000HudT7CAJ (CI 50401385747, 18.12. after 23:00 UTC); delete on first Prod validation where as03 is green
   ```
   Einzeilig, keine Sonderzeichen die `split(None,2)` brechen.
3. **Doku:** dieses Dokument + `docs/SCRUM-540-notizen.md` (Developer führt
   seine Notizen fort).

## Architektur-Entscheidungen (ADR)

1. **Verankerung = runAs-Anker (F4), nicht größere Margen.** Ein
   `addDays(±2)`-Puffer senkt nur die Wahrscheinlichkeit — reale TZ-Abstände
   erreichen ~26 h, und die AC fordert Unabhängigkeit, nicht Kleinerrisiko.
   Der Anker macht Fixture-Datum und Trigger-Datum konstruktionsgleich
   (derselbe runAs-Kontext), damit deterministisch in jeder TZ-Konstellation.
   Präzedenz: SCRUM-517 ADR-4, gemustert an 504 `closerToday()`.
2. **Alle 5 Methoden verankern, nicht nur as03.** as04 ist spiegelbildlich
   fragil (F2); AC2 verlangt alle 5 grün in der nächsten Prod-Validierung,
   die jederzeit laufen kann. Änderung bleibt Test-Artefakt.
3. **Known-red-Eintrag im selben PR** (PO-Anordnung 1; Ein-Ticket-ein-Branch-
   ein-PR). Begründung trotz Fix im selben PR: Master steht rot (Entblockung
   ab Merge), Restfactor-Absicherung, Präzedenz 424/490/492. Removal-Zyklus:
   sobald der Drift-Lauf des PR (oder ein späterer) as03 grün zeigt,
   entfernt der Gate es per Notice; Löschen im PR dieses Tickets
   (Folge-Commit auf demselben Branch) oder bei späterer Erstgrünung als
   kleine Nachpflege nach SCRUM-492-Vorbild.
4. **Distributionsklassen unverändert** (AC4). Ein belegter Prod-Defekt wäre
   Befund ins Ticket, kein stiller Code-Wechsel. Hier: kein Defekt belegt —
   Logik spec-konform (F3), der Flake saß im Fixture.
5. **Flow-vs-Apex: entfällt** — reines Test-Artefakt + CI-Liste, keine
   Produktionslogik, keine Metadaten außer der bereits deployten Testklasse.
6. **Berechtigungen/Sharing: keine Auswirkung** — der Test nutzt die
   bestehende, in Test-Org und Prod deployte PS-Bundle
   (SCRUM487_Config_Set/Read, SCRUM487_Lead_Trace_Read, SCRUM487_Trace_System,
   SCRUM457_AbsenceRead/Write; Preconditions-Assert in `lookupPs`).
   Keine neuen Objekte/Felder, kein FLS-, kein Sharing-Change.
7. **Governor Limits: kein Risiko** — kein neuer SOQL; der Helper ist ein
   reiner runAs-Block ohne Query. Bulkification unberührt.

## Schnittstellen / Datenstruktur

Keine neuen Interfaces. Die einzige neue Signatur ist der Private-Helper
`triggerToday()` in der Testklasse (s. o.). Keine Feld-, Objekt- oder
PS-Strukturänderung.

## Technische Acceptance Criteria (ergänzend zu den PO-AC)

- T1 `SCRUM536AbsenceSkipTest` kompiliert; alle 5 Methoden grün in Test-Org
  (`--test-level RunSpecifiedTests --tests SCRUM536AbsenceSkipTest`, Hausregel
  ein breiter Run pro Org).
- T2 Determinismus-Nachweis (AC1 „demonstriertes Aquivalent"): Begründung im
  Klassenheader (Anker = Datum des Trigger-Kontexts, konstruktionsgleich) +
  grüner Drift-Lauf des PR. Optional (nicht blockierend, Developer-Entscheid):
  Einmal-Probe mit einem Rep in extremer TZ (z. B. Pacific/Kiritimati),
  Fenster via Anker Zukunft, Assert 3 Owner.
- T3 `git diff --name-only` gegen master zeigt ausschließlich: Testklasse,
  `ci/prod-known-test-failures.txt`, `docs/SCRUM-540-*`. Null Diff an den 5
  Distributionsklassen (AC4 maschinell prüfbar).
- T4 Known-red-Eintrag parst der Gate-Parser (Format F5); Eintrag im PR
  sichtbar, Warning statt Rot.
- T5 Deploy der geänderten Testklasse nach Test-Org über das Haus-Manifest-
  Muster (Phase-Test-Manifest wie 536/517), kein Prod-Deploy durch Developer.

## Offene Punkte (blockieren NICHT)

- [ ] O-1 (Developer): Ob die optionale Extrem-TZ-Probe (T2) mitgefahren wird.
- [ ] O-2 (Entscheidung nach Merge, Architect/DevOps): Entry-Removal, sobald
  as03 in einer Prod-Validierung grün ist (Gate-Notice F5).
- [ ] O-3 (Developer): Manifest-Name für den Test-Klassen-Deploy nach Hausmuster.

Autoritative Build-Spec: dieses Dokument (Branch `feature/SCRUM-540-tz-anchor`,
Commit SHA s. Jira-Kommentar). Uebergabe an developer-agent.