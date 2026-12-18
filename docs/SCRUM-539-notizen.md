# SCRUM-539 Notizen — Duplikat-Guard Feldfilter (Bug, aus SCRUM-538 ac20)

## Befund-Kette (Kurzform, Details: SCRUM-538 Kommentar 24749 + docs/SCRUM-538-notizen.md)
- CI Run 50315211353 (Head cad97f9): ac20 rot, `Apex CPU time limit exceeded`, Stack `CustomerDuplicateService.handleAfterUpdate` / `Trigger.CustomerDuplicateGuardTrigger`.
- Wurzel: `handleBeforeUpdate` normalisiert + bucketed JEEDEN Update-Chunk ohne Feldfilter. Der 538-Rollup schreibt 2001 Mitglieder in 41 Chunks à 50 — nur Rollup-Felder, nie Name/City/Web.
- Relevanz-Liste aus dem Code abgeleitet: `normOf` (CustomerDuplicateService) konsumiert exakt `a.Name`, `a.BillingCity`, `a.Website`.

## Fix-Design (dieser Branch: fix/SCRUM-539-dup-guard-field-filter, Basis origin/master d93b1e1)
- `handleBeforeUpdate(recs, oldMap)` + `handleAfterUpdate(recs, oldMap)`: Trigger reicht jetzt `Trigger.oldMap` durch (Haus-Muster, wie LeadDuplicateGuard/AccountLockGuard/GroupRollupCycleGuard).
- Filter: Datensatz ist „relevant", wenn `old == null` ODER ein duplikant-relevantes Feld (Name/BillingCity/Website) sich unterscheidet. Nur relevante Datensätze laufen durch candidatesFor/normsFor/buildBuckets/bucketWalk.
- Insert-Pfad UNVERÄNDERT (Neueinführung kann immer ein neues Paar bilden).
- After-Pfad: Signatur durchgereicht, Logik unverändert — er konsumiert `pendingPairs`, das bei vollständiger Irrelevanz leer bleibt → kein Report-Job (self-skip).
- Messbarkeit (AK1): `@TestVisible` Zähler `guardWorkRuns/guardWorkRecords/guardSkippedRuns/guardSkippedRecords` + `resetGuardCounters()`/`resetGuardState()` (letzeres setzt auch seenInsert/seenUpdate/reportEnqueued/capReached/pendingPairs — Determinismus über Methodengrenzen hinweg).

## Offene Plattform-Frage (Entscheidet über die Wirksamkeit des Filters bei 538)
`GroupRollupService.applyUpdates` baut `new Account(Id = a.Id)` + Rollup-Felder — ein TEIL-weises sObject (Name/City/Web nicht gesetzt). Ob `Trigger.new` für nicht gewählte Felder den DB-Wert oder null liefert, ist plattformseitig zu messen, nicht zu raten:
- DB-Wert → Filter greift exakt (Skip bei applyUpdates) → AK4-Beweis trägt.
- null → `null != oldName` → alles „relevant" → Filter wirkungslos für 538 (aber sicher: keine verpassten Duplikate).
Messung: `probe_partialSObjectUpdate_triggerNewSemantics` in SCRUM539DupGuardFieldFilterTest (Debug-Ausgabe + Assertion `work + skipped == 1`).

## Verifikation — ERLEDIGT (2026-12-18)

### Läufe (Test-Org)
| Run | Inhalt | Ergebnis |
|---|---|---|
| `707WU00001bMaD0` | 539-Test (Erstfassung) + Regression 497/523/388/410 | 44 ran, 39 pass — **alle Regression green**; 5 Fehler nur eigene Testklasse (LIKE-Muster Bindestrich vs. Leerzeichen, Skip-Annahmen) |
| `707WU00001bMmRu` | 539-Test nach LIKE-Fix | 5/6 — ak3: jobsDelta 0 statt 1 (reportEnqueued vom Seed-Insert verbraucht) |
| `707WU00001bMpuQ` | ak3 Reset vor Update-Phase | 5/6 — ak3 Skip-Boden 100 statt >=270 (Misch-Chunk zählte Irrelevante nicht) |
| `707WU00001bMZnF` | nach Misch-Chunk-Zählerfix | **6/6 PASSED** |
| `707WU00001bMvd8` | **AK4: originärer ac20 (af57f03-Body, expliziter Recalc im Fenster) + Guard-Fix** | **PASS, 73002 ms** |

### Akzeptanzkriterien
- **AK1** ✓ — `guardWorkRuns==0` / `guardWorkRecords==0` bei reinem Rollup-/Irrelevant-Update (50er- und 1000er-Chunk-Form), Skip-Boden als Nicht-Vakuums-Nachweis. Messbar über `@TestVisible`-Zähler.
- **AK2** ✓ — Positivproof: Rename-Kollision gegen bestehenden Account → `guardWorkRuns==1`, `guardWorkRecords==1`, genau 1 Report-Job. Negativkontrolle: irrelevantes Update pairbarer Accounts → kein Guard-Work, kein Job.
- **AK3** ✓ — Regression grün (Run `707WU00001bMaD0`: SCRUM388AccountReactivationTest ac7, SCRUM410CustomerTransferTest, SCRUM497DuplicatePairTest/FlsTest/GuardBulkJobTest, SCRUM523DuplicateGuardPerfTest). Zusätzlich ak3 selbst: 300 Accounts in EINEM DML, 30 relevant / >=270 skipped, 1 Job, CPU im Limit.
- **AK4** ✓ — Run `707WU00001bMvd8`: ac20 mit URSPRÜNGLICHEM af57f03-Body (expliziter `recalc` im Messfenster) gegen den 539-Fix → PASS. Keine testseitige Änderung.

### Plattform-Fakten (gemessen, nicht geraten)
1. **`Trigger.new` trägt DB-Werte für Felder, die im Update-sObject fehlen** (Probe, Run `707WU00001bMmRu`/`707WU00001bMZnF`: Partial-Update nur Description → `guardWorkRuns==0`). Damit greift der Filter exakt für `GroupRollupService.applyUpdates` (Partial-sObject `new Account(Id=..)` + Rollup-Felder).
2. **Der SCRUM-529-Scoring-Dienst schreibt Accounts neu und bettet weitere Guard-Aufrufe ein** (dokumentiert auch SCRUM497GuardBulkJobTest) — Skip-Zähler sind dadurch nesting-influiert; Tests nutzen Boden-Assertions (`>=`), nie exakte Skip-Zahlen.
3. **`reportEnqueued` ist transaktionsweit geteilt** („whichever runs first enqueues, the nested one stays silent") — ein Seed-Insert mit paarfähigen Records verbraucht den Job-Slot; Tests isolieren die Update-Phase mit `resetGuardState()` davor (entspricht Prod-Semantik: separate Transaktionen).
4. `--tests "Class.method"` (Class.method-Syntax) wird von der CLI akzeptiert — Einzelmethod-Run möglich.

### Deploys (dieser Branch)
`0AfWU00000e30xJ0AQ` (erster grüner 539-Stand) → `0AfWU00000e31LV0AY` → `0AfWU00000e31wb0AA` → `0AfWU00000e324f0AA` → `0AfWU00000e32O10AI` (Misch-Chunk-Zähler, final) → `0AfWU00000e32pR0AQ` (AK4: af57f03-Testclass temporär in Org) → `0AfWU00000e338n0AA` (Org auf cad97f9-Testclass zurückgesetzt).

### Anmerkung Regression vs. finaler Service-Version
Die breite Regression (Run `707WU00001bMaD0`) lief gegen Deploy `0AfWU00000e30xJ0AQ`; danach änderte der Service nur den Mess-Zähler (Misch-Chunk `guardSkippedRecords += irrelevant`) — keine Detect-Logik. Der PR-CI-Lauf (RunLocalTests auf dem Branch-Head) ist der definitive Regressionssnachweis.

## CI-75%-Gate (Coverage) — behoben mit dbfe695
- PR #273 CI Run `50325026228` Stage 1 rot: `CustomerDuplicateService: Test coverage of selected Apex Class is 65,243%, at least 75% test coverage is required` — Tests selbst 6/6 grün, Stage 2 in-sync, Stage 3 grün. Die Regel prüft die GEÄNDERTER KLASSE, Scope = die Ticket-Testklasse allein.
- Fix (kein Produktivcode-Change): zwei Coverage-Methoden in `SCRUM539DupGuardFieldFilterTest`:
  - `cov539_legacyPredicates_andReferenceBaseline`: `similar()` (null/leer/identisch/kurz/ähnlich/unkindlich), `pairHit()`, `legacyPairsFor()` (SCRUM-523-Referenzbaseline, dedupe an/aus), `fixtureFamily()`.
  - `cov539_overviewCleanupList_andInsertRuleBranches`: `overview()`/`overviewDetailed(50)`/`overviewDetailed(1)` — NAME_CITY-/WEBSITE-/NAME_NO_CITY-Buckets, Fixture-Familie (gezählt, nie gelistet), Id-Swap, Truncation; der Seed-Insert (11 Accounts, allowSaveOptions) deckt zusätzlich den Website- und cityless-Zweig von `candidatesFor` ab.
- Ergebnis: Coverage **468/515 = 90,9%** (vorher 336/515 = 65,2%); lokaler Gate-Lauf `scripts/apex-gate.sh --base master --org Test-Org --tests SCRUM539DupGuardFieldFilterTest` (Run `707WU00001bMrGs`, Deploy `0AfWU00000e34Uf0AI`): **8/8 PASSED — APEX GATE: green (validate, in sync, run)**.
- Head `dbfe695` gepusht; CI-Run `50328034500` läuft auf dem neuen Stand.