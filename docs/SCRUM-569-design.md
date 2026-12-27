# SCRUM-569 Design — Tests grün unter aktiven Duplikatregeln

**Ticket:** SCRUM-569 (Bug, High) · **Autor:** architect-agent · **Datum:** 2026-12-27
**Baseline:** origin/master `0d155f4` · **Branch:** `feature/SCRUM-569-duplikatregeln-tests`

## Ziel

`SCRUM564ImmutabilityTest` und `SCRUM410CustomerTransferTest` müssen mit aktiven
Standard-Duplikatregeln (Account, Contact, Lead — Test-Org = Prod-Regelstand) grün
werden, ohne Regeln, Testaussagen oder Nutzerfunktion zu ändern.

## Komponenten (alle Test-Artefakte)

1. `force-app/main/default/classes/SCRUM564ImmutabilityTest.cls` — Fixture-Anpassung
   in `seedApproved()` / `contactImmutable_correctionWorks()`.
2. `force-app/main/default/classes/SCRUM410CustomerTransferTest.cls` — Fixture-Realismus
   in `seed()`; Datengrößen und Assertions unverändert.
3. `docs/SCRUM-569-notizen.md` — Messwerte (CPU-Zahlen, Regel-Konfiguration),
   fortlaufend vom Developer gepflegt.
4. Ggf. **eigenes Bug-Ticket** (Typ Bug, verknüpft mit SCRUM-569) — nur wenn Schritt 3
   der Umsetzungsreihenfolge ein echtes Produkt-Problem bestätigt (ADR-4).

**Nicht betroffen (bewusst unverändert):** `CustomerTransferJob`, `CustomerDuplicateService`,
`RecallContactHandler`, Trigger, Matching Rules, Profile, Permission Sets.

## Architektur-Entscheidungen (ADR)

1. **Reiner Test-Artefakt-Fix.** Keine Produktcode-Änderung, keine Regel-Deaktivierung,
   keine Matching-Rule-Änderung, keine FLS-/Sharing-Änderung. Begründung: Ticket-Scope
   („Reiner Test-Artefakt-Fix"), User-Vorgabe („Regeln bleiben an", „Funktion für Nutzer
   darf sich nicht ändern").

2. **SCRUM-564: Fixture-Separation statt Fehler-Schlucken.** Die DUPLICATES_DETECTED-Quelle
   ist mit hoher Wahrscheinlichkeit der Account-Insert des zweiten Seeds
   (`SCR564IMM1X Kunde Hamburg` vs. `SCR564IMM1 Kunde Hamburg`, gleiches BillingCity —
   die drei Testmethoden der Klasse nutzen IMM1/IMM1X/IMM2/IMM3; nur `contactImmutable_correctionWorks`
   seedet zwei Accounts im selben Lauf). Die Assertions der Methode referenzieren **keine**
   Account-Namen (geprüft: 'immutable', 'never deleted', 'correction reason',
   'same customer row', RCU→Informed). Der zweite Seed braucht nur „eine fremde
   Kundenzeile" zu sein. also: beide Seeds klar nicht-matchend benennen
   (unterschiedliches Namenswort + andere BillingCity) und per Messung (Schritt 1)
   gegen die reale Regelkonfiguration verifizieren.
   **Verworfen:** `allOrNone=false` zum Verschlucken (ändert das Geprüfte),
   Regel-Deaktivierung (verboten), Profil-Scoping (Config-Änderung, verboten).

3. **SCRUM-410: Messung zuerst, Fixture-Realismus als erster Hebel.** Der Job läuft
   bereits korrekt als Queueable innerhalb `Test.startTest()/stopTest()`; Dataset ist
   300 Accounts / 600 Kontakte / 400 offene Cases / 300 offene Opps (AC7 verlangt
   genau diese Größen — **nicht verkleinern**, explizite User-Vorgabe). Mit aktiven
   Registry-Regeln addiert die Plattform pro DML-Record Matching-Kosten; die Fixture
   (`FirstName='Kontakt'`, `LastName='c0'..'c599'`, `'SCRUM410 Akt i'`) erzeugt
   künstliche Similarity-Explosion. Assertions zählen OwnerId-Verteilung und Audit-Felder —
   **nie Namen**. Also: Fixture-Namen realistischer/klar unterscheidbar machen, damit
   Matching-Kosten dem Echt-Daten-Fall entsprechen. Datasetgrößen und alle
   AC2/3/4/6/7-Assertions bleiben unangetastet.

4. **Wenn die CPU nach Fixture-Fix bleibt → Produktbefund, keine Test-Chirurgie.**
   Test-Org spiegelt Prod-Regelstand; ein 300-Kunden-Transfer, der mit aktiven Regeln
   über CPU läuft, würde das auch in Prod tun. Dann: (a) Befund mit gemessenen
   CPU-Zahlen und Attribuierung als Ticket-Kommentar; (b) eigenes Bug-Ticket
   (Typ Bug, per Link verknüpft — Hausregel: Befund bei Test ist eigener Bug);
   (c) Konflikt zur AC „Test muss grün" an PO-Agent eskalieren. **Nicht** erlaubt:
   Test verkleinern, Assertions streichen, `CustomerTransferJob` ohne ADR +
   Rücksprache Architect umbauen.

5. **Kein Flow-vs-Apex-Entscheid nötig** — keine neue Logik, kein Flow, kein
   Produkt-Apex. FLS/Sharing: **keine Auswirkung** (keine neuen/geänderten Felder
   oder Objekte → kein Permission-Set-Design nötig; fls-gate nicht betroffen).

6. **Test-Ausführungs-Disziplin (Test-Org):** Es läuft jederzeit **ein** breiter Apex-Testlauf.
   Iteration nur mit `sf apex run test --target-org Test-Org --tests
   SCRUM564ImmutabilityTest,SCRUM410CustomerTransferTest` (RunSpecifiedTests);
   die volle Suite gehört einmal am Ende in CI, nicht in die Iteration.

## ⚠️ Befunde (Architect-Messung, 2026-12-27)

- `DuplicateRule` ist in der Test-Org **nicht tooling-abfragbar**
  (`INVALID_TYPE` via `sf data query -t` und `sf api request rest .../tooling/query`,
  v62.0, beide gemessen). Die reale Regel-Konfiguration (Name, Match-Felder,
  Aktion block/alert) muss der Developer über **Setup-UI (Duplikatregeln)** oder
  Metadata-Retrieve lesen und in `docs/SCRUM-569-notizen.md` festhalten. Das Design
  ist davon unabhängig (ADR-2/3 arbeiten gegen Messung, nicht gegen Regelnamen).
- Haus-Trigger `CustomerDuplicateService` (Account, SCRUM-497) ist pro Aufruf
  budgetiert (max. 3 Kandidaten-SOQL, `MAX_CANDIDATES`-Cap, wirft nie) — Code-Lektüre
  spricht gegen ihn als Haupt-CPU-Treiber, **aber die Attribuierung muss der Debug-Log
  in Schritt 1 beweisen, nicht die Annahme.**
- `SCRUM410CustomerTransferTest` nutzt bereits `Test.startTest/stopTest` um den
  `enqueueJob` (Zeile ~271–274) — der Hebel „async-Limit nutzen" ist bereits gezogen;
  der Fix muss aus Fixture/Datenquelle kommen (ADR-3).

## Umsetzung — Reihenfolge (verbindlich)

1. **Messen & attribuieren:** Beide Klassen mit aktiven Regeln laufen lassen
   (RunSpecifiedTests). Failure-Meldungen wortwörtlich in die Notizen (CPU-ms,
   EXACT failing DML-Aussage). Debug-Log für den 410-Joblauf: CPU-Anteil
   Plattform-Matching vs. `CustomerDuplicateService` vs. Test-SOQLs. Reale
   Duplikatregel-Konfiguration aus der Setup-UI notieren.
2. **SCRUM-564 fixen** nach ADR-2 → Klasse grün.
3. **SCRUM-410 fixen** nach ADR-3 → Klasse grün. Bleibt die CPU über: ADR-4
   (Befund + Bug-Ticket + PO-Eskalation), Test bleibt vollwertig.
4. **Voll-Suite-Evidenz:** einmal am Ende (CI oder ein einzelner breiter Lauf) —
   AC „Test-Org-Suite vollständig grün".

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Exakte Regelnamen/Match-Felder der aktiven Standard-Regeln → Developer liest
  sie in Schritt 1 aus der Setup-UI und dokumentiert sie in den Notizen.
- [ ] Falls ADR-4 eintritt: PO-Entscheidung, ob das Produkt (Job-Umbau auf
  Batch/Chunking — kostet Atomicität, widerspricht ADR 2 aus SCRUM-410) in einem
  eigenen Ticket nachgezogen wird.

---

Autoritative Build-Spec: dieses Dokument. Der Jira-Kommentar ist Zustellung, nicht Spec.
Story geht an @developer-agent (Spalte „Implementierung").