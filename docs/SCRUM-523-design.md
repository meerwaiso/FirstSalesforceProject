# SCRUM-523 — Design: SCRUM-497 Duplicate-Guard CPU-optimierung (Revision 1)

Stand: 2026-12-10, Basis `origin/master` = `62b2f7a` (PR #252+#254 gemergt; die Guard-Dateien sind zwischen `0cd1c35` und `62b2f7a` unverändert — alle Code-Reads unten gelten für den aktuellen Stand).

## Goal

Ein One-Shot-Insert von **500 Accounts** (User-Ziel; Ticket-AC: ≥250 bzw. der gemessene Fehlerpunkt) passiert den `CustomerDuplicateGuardTrigger` innerhalb des Apex-CPU-Limits — bei **identischen Duplicate-Warnungen** wie heute, bewiesen durch einen Regressionstest, der Alt und Neu auf denselben Daten vergleicht.

## Ist-Zustand — wo die CPU hinläuft (Code-Read auf master)

Alle Zeilenangaben aus `CustomerDuplicateService.cls` auf `62b2f7a`:

1. **`pairsFor(left, right, dedupe)`** (Zeile 249): O(|left|×|right|), pro Paar ein `pairHit(a,b)`.
2. **`pairHit`** (Zeile 145) = `nameRuleHit` ∥ `noCityNameRuleHit` ∥ `websiteRuleHit` — **jeder der drei normalisiert BEIDE Accounts neu**: 6× `normalize()` pro Paar. `normalize()` (Zeile 47) allokiert pro Zeichen (`substring(i,i+1)` + `out +=`). `hitReason` (Zeile 150) normalisiert bei jedem Treffer nochmal.
3. **`candidatesFor`** (Zeile 181): bis 3 Queries. Die citylose Query `BillingCity = null` (Zeile 234) ist der breite Scan — Live-Daten sind überwiegend cityless (gemessen bei SCRUM-497: 313 von 324 Kunden ohne BillingCity, Kommentar Zeile 123), also erreicht `pendingCandidates` bei citylosen Importen das Cap `MAX_CANDIDATES = 2000`.
4. **Rechnung für einen 500-Account-Insert (after-insert):** `pairsFor(recs, pendingCandidates)` = 500 × bis 2000 = **bis zu 1 Mio. `pairHit` × 6 Normalisierungen ≈ 6 Mio. `normalize()`-Aufrufe** → CPU-Limit. Bei ~250 Accounts: 500 K `pairHit` — der im Ticket und in PO-Kommentar 24536 gemessene Fehlerpunkt.
5. **`editDistance`** (Zeile 66) allokiert **2× `List<Integer>` pro Zeile** (~2×Länge Allokationen pro Fuzzy-Vergleich).
6. Sekundäre Hotspots derselben Familie: **`pairsWithinBatch`** (after-insert, O(n²/2), Zeile ~470) und **`handleBeforeUpdate`** (pro Rec ein `pairsFor` + innere Batch-Schleife O(n²)) — das ist der Pfad, den **SCRUM388 ac7** (1000 Updates in 20 Chunks à 50; CPU akkumuliert über die Test-Methode) und **SCRUM410 bulkTransfer** (`ACCOUNTS = 300` in EINER DML, gemessen 19,6 s laut known-file) ausreizen.

Die user-seitige Zielgröße 500 deckt beide bekannten Rot-Tests ab (300 Insert, 1000 Update in 50er-Chunks).

## ADR-1: In-place-Optimierung, Apex only — kein Flow, kein Schema, keine API-Änderung

Der Guard ist Apex-Servicelogik (SCRUM-497 ADR-1: EINE Regel-Implementierung für Trigger, Import und Cleanup-Liste). Ticket-Scope: Apex only, keine neuen Objekte/Felder, keine CRUD/FLS- oder Sharing-Änderungen. Flow scheidet von vorneherein aus (bestehende Apex-Logik, nicht-triviale Branching + Bulk = ohnehin Apex nach Hausdefault). Entscheidung: **public API und Semantik bleiben vollständig erhalten**, interne Umstellung auf drei verlustreduzierte Hebel, und das **alte Algorithmus-Verhalten bleibt als Referenz-Implementation im Klassendiff erhalten** — der Regressionstest (User-Anforderung) vergleicht Alt vs. Neu auf denselben Daten.

## Design — drei verlustreduzierte Hebel

### L1 — Normalisierungs-Cache

`normName`/`normCity`/`normWeb` werden **pro Account einmal pro Aufruf** berechnet (privater Wrapper `Norm { name, city, web }`; Right-Liste parallel als `List<Norm>` index-orientiert, gespeicherte Recs über `Map<Id, Norm>`). Die Regel-Prädikate nehmen vorberechnete `Norm`-Werte. Das public `pairHit(Account, Account)` behält seine Signatur (delegiert über einen frischen Cache). Effekt: 6 Normalisierungen pro Paar → 0; Normalisierungen insgesamt O(eindeutige Accounts) statt O(Paare).

### L2 — Rule-Key-Bucketing (Blocking)

Bucket-Keys werden **einmal pro Aufruf** über die Right-Liste (Kandidaten) gebaut:

- `byCity`: normalisierte City → Right-Indizes (nur non-blank City)
- `byWeb`: normalisierte Website → Indizes (nur non-blank)
- `byNameNoCity`: normalisierter Name → Indizes (nur cityless)

Pro Left-Rec: relevante Kandidaten = `byCity[recCity]` (Rule-A-Prämisse: Cities gleich) ∪ `byWeb[recWeb]` (Rule-B: Webs gleich) ∪ `byNameNoCity[recName]` (Rule-C: Namen gleich, nur wenn Rec cityless ist). **Verlustfreiheit:** Ein Paar kann nur treffen, wenn es den Exaktheits-Key seiner Regel teilt — Bucket-Mitgliedschaft IST die Prämisse der jeweiligen Regel (`nameRuleHit` verlangt `cityA == cityB`, `noCityNameRuleHit` verlangt `na == nb`, `websiteRuleHit` verlangt `wA == wB`). Verglichen wird nur innerhalb der Vereinigungsmenge, **in aufsteigender Right-Index-Reihenfolge** → die Zeilenreihenfolge der Ausgabe ist identisch zum Legacy-Verlauf (Legacy iteriert die Right-Liste in ihrer Originalreihenfolge).

- Innerhalb des City-Buckets (Rule A): **Längen-Prefilter** vor `editDistance` (|lenA−lenB| > `MAX_EDIT_DISTANCE` → kein Treffer) — identisch zur bestehenden Early-Exit-Logik in `editDistance` (Zeile 69), nur hochgezogen; Exact-Name-Shortcut bleibt (short-circuit in `similar`).
- **`pairsWithinBatch`** und die innere Schleife von **`handleBeforeUpdate`**: dasselbe Bucketing über die Batch-Recs; die Id-Ordnungsregel `(String) rec.Id < (String) other.Id` und die Self-Exclusion bleiben exakt wie heute.

### L3 — Billige Primitiva

`editDistance`: zwei Zeilen einmal pro Aufruf allokieren (Scratch-Objekt nach unten reichen; clear+refill statt neu). `charAt()` statt `substring(i,i+1)` in `editDistance` und `normalize`. `normalize` → `StringBuilder`. Gleiche Ausgabe-Strings, gleiche Distanzen — keine Verhaltensänderung.

### Unverändert (bewusst)

`candidatesFor`-Query-Form (≤3 SOQL; der citylose Broad-Scan bleibt — die Kosten liegen in den Vergleichen, nicht in der Query; Eine Eingrenzung über rohe `Name IN`-Binds wäre UNSICHER, weil die Normalisierung Großbuchstaben/Umlaute/Interpunktion faltet). Caps (`MAX_CANDIDATES = 2000`), statischer `pending*`-State, `dedupeRows`, Hit-Gründe, Row-Shape, Degradations-Verhalten (nie werfen; FLS-armer Reader verliert die Regel, der Save läuft weiter), `overviewDetailed`-Pfad (bereits gebucketed mit `MAX_BUCKET`-Cap — nicht Teil dieses Tickets).

## Referenz-Implementation (Beweis der Identität)

Die heutigen Paar-Schleifen-Body's werden umbenannt zu `legacyPairsFor(left, right, dedupe)` + `legacyPairsWithinBatch(recs)` — statisch, markiert als „SCRUM-523 Referenz-Baseline — Neu-vs-Legacy-Vergleich; Entfernen nur durch User-Entscheidung". Der neue Code darf legacy nicht aufrufen, legacy darf new nicht aufrufen.

## Komponenten

- `CustomerDuplicateService.cls` — L1+L2+L3 intern + legacy-Referenzmethoden (public API unverändert)
- **Neue Testklasse `SCRUM523DuplicateGuardPerfTest.cls`** — Regressionsvergleich + CPU-Bound + 500-Account-Bulk-Szenario (Ticket AC 3/4)
- `ci/prod-known-test-failures.txt` — bedingte Bereinigung (unten, user-gated)
- `README.md` + `docs/RELEASE-NOTES.md` — bedingte Entfernung der ≤50-Chunking-Notiz (user-gated)

## Regressionstest-Spezifikation (User-Beweisanforderung)

1. **Datensatz-Generierung** (deterministisch, fester Seed): Familien über alle Regeln + Kanten — identische normalisierte Namen (Exact-Treffer), Editdistanz 0/1/2/3 (2 trifft, 3 verfehlt), gleiche/unterschiedliche Cities, blank/vorhanden, blank/gleich/verschiedene Websites, null-Felder, Namen < 4 Zeichen (`similar`-Guard Zeile 105), Umlaute/Groß-Kleinschreibung/Interpunktion, ~300–500 Accounts aus Familien + Rauschen.
2. **Vergleich:** legacy und neu auf denselben Daten; assert **identische Row-Mengen** als sortierte Tupel (aName, aCity, aWeb, bName, bCity, bWeb, reason) — mengenweiser Vergleich, ordnungsunabhängig; PLUS separate Order-Assertion auf die `pairsFor`-Ausgabe (aufsteigender Right-Index) pins the Reihenfolge-Garantie aus L2. Für ungespeicherte Recs (Id null) über Feld-Tupel vergleichen, nicht über Ids.
3. **CPU-Bound (falsifizierbar):** die public Pairing-Einstiegspunkte direkt aufrufen (ohne DML — `pairsFor`/`pairsWithinBatch` sind statisch und SOQL-frei): `Limit.getCpuTime()` um (a) `pairsFor` 500 Recs × 2000 Kandidaten (Worst Case), (b) `pairsWithinBatch` 500. Delta < Schwelle — Developer misst das Ist, setzt die Schwelle bei ~2–3× Messwert; die Schwelle muss eine sein, bei der der CODE VON HEUTE durchfällt (bei 250 bereits > 10 s Budget → jede Schwelle darunter ist falsifizierbar).
4. **500-Account-One-Shot-Insert** (Ticket AC 1 + User-Ziel): 500 Accounts in EINER DML (diverse Cities/Names/Websites + einige Duplicate-Familien), **allowSaveOptions-Muster** nach SCRUM-497-Dev-Notes r15 (`Database.DMLOptions` + `DuplicateRuleHeader.allowSave = true`) — Pflicht, weil der Drift Gate in Prod-Org läuft, wo die Standard-Duplicate-Regel aktiv ist (Lektion ac15/SCRUM-526 von heute: dieselbe Fixtur in Test-Org grün, Prod rot). Assert: Abschluss ohne CPU-Exception + Expected-Rows wie legacy.
5. Bestehende **SCRUM497\*-Testklassen (7)** bleiben grün — semantischer Vertrag; benannter Run (Hausregel RunSpecifiedTests).

## Technische Akzeptanzkriterien

- **T1:** Legacy-vs-Neu-Row-Mengen identisch auf dem generierten Datensatz (alle drei Regeln + Kanten) — Regressionstest.
- **T2:** CPU-Bound für 500×2000-Pairing + 500er-within-batch, gemessen, falsifizierbar gegen den heutigen Code.
- **T3:** 500-Account-One-Shot-Insert abgeschlossen ohne CPU-Exception (User-Ziel 500 > Ticket-AC 250).
- **T4:** SCRUM497\*-7-Klassen grün (benannter Run).
- **T5:** Drift Gate grün auf dem Fix-Head **und** SCRUM388 ac7 + SCRUM410 bulkTransfer vom Gate als PASS gemeldet (sie stehen in der known-file; „the gate says when a listed test passes again") — das ist der Grün-in-Prod-Beleg für die Bereinigung.
- **T6:** Public-API-Signaturen unverändert (`normName`/`normCity`/`normWeb`/`similar`/`pairHit`/`candidatesFor`/`pairsFor`/`handle*`) — LWC-Controller (`AccountDuplicateController`) und Import-Pfade kompilieren unverändert; keine FLS/PS/Sharing-Auswirkung (keine neuen Felder/Objekte).
- **T7:** Degradation unverändert: Guard wirft nie; FLS-armer Reader verliert die Regel, Save läuft (bestehende Tests; grün halten).

## Rollout + bedingte Bereinigung (user-gated — „when it is green in Prod")

1. Fix-PR (Branch `feature/SCRUM-523-duplicate-guard-cpu`) → CI grün (Smoke + Drift Gate) → Architect-Freigabe → Tester → DevOps-Merge.
2. **known-file:** Die Datei-Regel selbst = „delete the line in that ticket's PR". Zwei Lesarten von „green in Prod": **(i)** Drift Gate auf dem Fix-Head grün — das Gate fährt die Tests in Prod-Org, also ist ein dort passendes SCRUM388 ac7 + SCRUM410 bulkTransfer der Grün-in-Prod-Beleg → beide Einträge im Fix-PR löschen (sie werden auf demselben Head zu blockierenden Tests — stärker); **(ii)** warten bis zum echten Prod-Deploy, dann Follow-up-PR. **Default: (i)**, Gate-Output als Beleg; (ii) wenn der User die Post-Deploy-Beobachtung will. **SCRUM441 ac3-Eintrag: nicht in der User-Anweisung — nicht anfassen** (Ursache dort weiterhin „unnamed"; falls dieselbe Guard-CPU, ist das ein Befund für SCRUM-500, nicht für dieses Ticket).
3. **Release-Notes:** ≤50-Chunking-Bullet (README.md + docs/RELEASE-NOTES.md, aus PO-Commit `0cd1c35`) entfernt im selben Grün-in-Prod-Gate wie (2); bei Lesart (ii) als Deploy-Follow-up (die Notiz beschreibt, was LIVE ist — bis zum Deploy gilt die Chunking-Empfehlung weiter).
4. **SCRUM-518** (verlinkt, Relates): gleiche Wurzel (CustomerDuplicateService-CPU), Unassigned, Zu erledigen — **subsumiert durch diesen Fix**. Vorschlag: als Duplicate von SCRUM-523 schließen, wenn der Fix landet (PO/User-Entscheidung — nicht meine zu schließen); der SCRUM410-known-file-Eintrag referenziert SCRUM-518 — die Löschzeile sollte SCRUM-523 referenzieren.

## Governor-Limit-Plan

- **CPU:** die drei Hebel; Worst Case (alle 500 gleiche City + gleiches Web) degradiert auf gecachte Vergleiche + Längen-Prefilter; T2-Bound ist der Beweis.
- **SOQL:** unverändert ≤3 pro Aufruf (`candidatesFor`); `pairsFor`/`pairsWithinBatch` bleiben SOQL-frei.
- **Heap:** Kandidaten-Cap 2000 unverändert; Cache = ein kleines `Norm` pro eindeutigem Account (≤2500 Einträge); Bucket-Maps halten Indizes, keine Kopien.
- Keine neuen Trigger/Async, kein Schema, keine DML-Änderungen.

## Risiken

- **R1:** Reihenfolge-Drift der Rows → mitiged: aufsteigende Right-Index-Iteration erhält die Legacy-Ordnung; Order-Assertion pinnt sie (T1).
- **R2:** Legacy-Referenz verdoppelt die Klassengröße → akzeptabel, dokumentiert, Entfernen nur durch User-Entscheidung.
- **R3:** Bucketing-Bugs an Edge-Keys (leere Strings) → generierter Datensatz deckt blanks/nulls; die 7 bestehenden Klassen als zweites Netz.
- **R4:** Prod-Duplicate-Regeln (ac15-Lektion von heute, gemessen): der 500er-Insert-Test braucht allowSaveOptions — der Drift Gate fährt in Prod-Org, wo die Regel aktiv ist.
- **R5:** ac7 macht 1000 Updates in 50er-Chunks — CPU akkumuliert über die Test-Methode; der Fix muss die Guard-Kosten pro Chunk so klein machen, dass 20 Chunks à 50 ins Methoden-Budget passen. Die Hebel zielen genau auf den Update-Pfad (`handleBeforeUpdate`-Bucketing). T5 verifiziert empirisch.

## Open Decisions

- [ ] Bereinigungs-Lesart (i) vs (ii) — ein Wort vom User (Default: (i)).
- [ ] SCRUM-518-Duplicate-Schließung — PO/User, wenn der Fix landet.
- [ ] T2-Schwellwert — Developer misst das Ist, Architect nimmt die Bound in der Review ab.