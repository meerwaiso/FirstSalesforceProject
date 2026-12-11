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