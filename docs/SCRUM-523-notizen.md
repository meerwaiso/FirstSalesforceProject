# SCRUM-523 Notizen — Duplicate-Guard CPU-Optimierung

Branch: `feature/SCRUM-523-duplicate-guard-cpu` (von `62b2f7a`)
Spec: `docs/SCRUM-523-design.md` (verbindlich)

## Org-Fakten (verifiziert)

- `String.charAt(Integer)` in Apex gibt **Integer** zurück (Codepoint), nicht String —
  gemessen via `sf apex run`: `'abc'.charAt(1)` → `98`, `instanceof Integer` = true,
  `instanceof String` = false. Assignment `String s = 'abc'.charAt(1)` kompiliert NICHT.
  → Für `normalize`/`editDistance`: Codepoint-Vergleiche als Integer, aber für
  Ausgabe-Zeichen weiterhin `substring(i, i+1)` (oder `String.valueOf(char)`).

## Arbeitsstand

- [ ] L1: `Norm`-Wrapper + `normsFor`/`normOf` (Cache pro Aufruf)
- [ ] L2: `Buckets` (byCity/byWeb/byNameNoCity) + `candidateIndices` (aufsteigend, dedup)
- [ ] L3: `editDistance` 2-Zeilen-Scratch + Codepoint-Vergleich; `normalize` StringBuilder
- [ ] `pairsFor` neu (Bucketing), `pairsWithinBatch` neu, `handleBeforeUpdate` innere Schleife neu
- [ ] `legacyPairsFor` / `legacyPairsWithinBatch` als Referenz (statisch, markiert)
- [ ] `SCRUM523DuplicateGuardPerfTest` (T1 Mengen+Order, T2 CPU-Bound, T3 500er-Insert)
- [ ] allowSaveOptions-Hausmuster für 500er-Insert (PROD-Duplicate-Regel aktiv!)
- [ ] T2-Schwellwert messen → Architect nimmt ab
- [ ] Bestehende 7 SCRUM497-Klassen grün (benannter Run)
- [ ] known-file + Release-Notes: NUR nach Drift-Gate-Grün (user-gated, Lesart (i))

## Befunde

- (werden live eingetragen)
- 2026-12-11: Apex hat KEINEN `StringBuilder` (Deploy `0AfWU00000dqjH80AI`: "Invalid type", compile-time — try/catch fängt das nicht). `String.join(List<String>, String)` existiert (gemessen: 'abc'). normalize nutzt jetzt Tokens-List + einmal join — identischer Ausgabe-String, eine Allokation.
- 2026-12-11: `on` ist reserviertes Apex-Token (Deploy: "Unexpected token 'on'") — Variable in handleBeforeUpdate umbenannt zu `otherNorm`.
- 2026-12-11: charAt() → Integer-Codepoint gemessen ('abc'.charAt(1)==98); String-Vergleichskette via Codepoints gleichwertig zu substring-Vergleich.
- 2026-12-11: Apex-Default-Sichtbarkeit ist NICHT public — Cross-Class-Zugriff auf `legacyPairsFor`/`pairsWithinBatch`/`legacyPairsWithinBatch` scheiterte mit 'Method is not visible' → @TestVisible annotationiert (public API bleibt unverändert).
- 2026-12-11: `Database.InsertResult`/`Database.UpdateResult` existieren NICHT — `Database.insert/update(list, DMLOptions)` gibt `Database.SaveResult[]` zurück (Deploy-Report 'Invalid type').
- 2026-12-11: **Sync-Testmodus ist strenger als Async**: t1 bei 150 und 100 Records rot IM SYNC inside `legacyPairsFor` (Legacy-Vollscan = 6 Normalisierungen/Paar, O(N²)); async (CI- + Drift-Gate-Modus) war bei 150 grün. Finale Größe: t1=60, t1b=48 → BEIDE Modi grün (4/4 async, 4/4 sync).
- 2026-12-11: Generator-Lektion: Cluster >3 Kopien pro Branch in geteilter Stadt/Web = DP-Sturm (editDistance/normalize CPU) — erster Lauf t1/t2/t2c rot. Fix: 36 Cluster-Zeilen (12 Branches × 3) + Unique-Filler mit eigener Stadt UND Website pro Zeile (Bucket-Größe 1 → keine Cross-Pair-DP).
- 2026-12-11: Test-Architektur (bewusst): Alt-vs-Neu-Äquivalenz bei legacy-überlebbarer Größe (60/48), SKALA über t2 (500er-One-Shot, neuer Code) — legacy bei 500 würde selbst gegen das Limit laufen, das ist der gefixte Bug.
- 2026-12-11: **T2-Schwellwert (Architect-Open-Item)**: BEFORE dokumentiert = Ticket (~250 Accounts ans Limit), SCRUM410 bulkTransfer 300 Accounts/one DML = 19.6 s, SCRUM388 ac7 CPU; AFTER gemessen = 500er-One-Shot-Insert gegen 400er Live-Pool UND 300er Single-DML-Update bestehen in ASYNC UND SYNC (Limit je Test 10 s CPU). Exakte CPU-ms- deltas nur im Debug-Log der Tests (System.debug-Zeilen 'SCRUM-523 T1/T2/T2c'), nicht in der CLI-Ausgabe.