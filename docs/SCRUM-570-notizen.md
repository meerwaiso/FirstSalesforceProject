# SCRUM-570 Notizen (Architect-Anfang, 2026-12-27)

- Baseline: origin/master `2acd8c2` (SCRUM-569 gemergt), Branch `feature/SCRUM-570-trigger-cpu-opt`.
- Befunde stehen im Developer-Kommentar 25150 (Log 07LWU00000R5q1e2AB): Regeln 0,018 s
  (entkraeftet); Leaf-Insert 14,07 s CPU: Guard 8,68 s / 40 Inv., LockGuard 3,91 s / 10 Inv.,
  VisitInfo 1,23 s / 20 Inv., Rollup 0,25 s; Tod bei 15,02 s, Grenze messbar 14,2-15,1 s.
- ac20-Fixture ist bereits gehaertet (spreadName, eindeutige Cities, EIN Bulk-Insert,
  allowSaveOptions, Recalc aus Fenster entfernt); verworfene Alternativen cityless/
  reparent/chunking stehen als Code-Kommentare in ac20 (Zeilen ~1240-1275).
- Guard-Insert-Pfad (handleBeforeInsert + candidatesFor) ist der NICHT-optimierte Pfad;
  SCRUM-523 hat Pair-Walk/Update-Pfad optimiert, SCRUM-539 den irrelevant-skip fuer Updates.
- CPU ist PRO TRANSAKTION: Trigger-Chunking (Plattform 200er-Phasen) spart keine CPU;
  ~7 ms/Record kumuliert => Einzel-Transaktion-Bulk > ~1400 Accounts sprengt 10-s-Limit.
- AC9/AC8-Semantik (2001/2000/Cap) stammt aus SCRUM-538-Design ("Skala 2000+" explizit,
  Zeile ~343) — kein Shrink ohne Nutzer-Freigabe.

## Messwerte (Developer fuellt hier)

- [x] CPU pro Trigger vor Optimierung (Log `07LWU00000R5q1e2AB`, Fail-Lauf 13:18 UTC):
  Leaf-Phase (DML@1292 → DML@1311) = **14067 ms CPU**; Tod der Methode bei 15018 ms.
  Zuordnung (Limits-Block-Deltas): Guard 8683/40 Inv., LockGuard 3912/10,
  VisitInfo 1225/20, Rollup 247/30. **Aber:** die Limits-Block-Zuordnung verschmiert —
  Emissionen fallen waehrend verschachtelter Units, DML-Plattform-Overhead laeuft in
  die delta-Zeile der gerade offenen Unit. Wall-Self-Analyse (STARTED→FINISHED minus
  Nesting) zeigt die wahre Verteilung: **AccountDataQualityTrigger self-wall 17,3 s**
  (20 Inv.) ist dominant — der 2000-zeilige Nested-Scoring-Update (DML@204,
  `update write` aus AccountDataQualityService, 200 Zeilen × 10 Chunks) plus seine
  Trigger-Re-Fires. Guard self-wall nur 1,7 s, LockGuard 0,07 s, VisitInfo 0,2 s.
- [x] LockGuard: warum 10 Before-Update-Invocations im ac20-Pfad?
  **Antwort:** Der SCRUM-529-Scoring-Write (`AccountDataQualityService.computeForAccounts`,
  `update write` bei Service Zeile 204) updated nach JEDEM 200er-Insert-Chunk die
  frisch gescoreten Accounts (Score/Luecken) — dieses Nested-Update fired ALLE
  Account-Trigger erneut (10 × 200 Zeilen = 2000 Nested-Updates). Der Handler selbst
  (AccountLockClearHandler) kostet ~6 ms self-wall pro Invocation (Set-contains +
  Map-get + 2 Boolean-Reads) — die 3912 ms CPU-Attribution war SMOERING durch
  Limits-Block-Emissionen, nicht Handler-Kosten. **Keine LockGuard-Änderung nötig
  oder sinnvoll** (Leitplanke 2: AC4-Semantik unverändert).
- [x] CPU pro Trigger nach jedem Optimierungsschritt:
  - Schritt 1 (Commit `07342b9`: normalize-Fast-Path + cityless-Faltung in
    candidatesFor + VisitInfo typisiert): Sync-Lauf ac20 **Pass 58221 ms wall**
    (vorher 68129). Log `07LWU00000R5r7R2AR`: Leaf-Phase CPU **11020 ms**,
    VisitInfo-Attribution → 0 (self-wall 206 ms), Guard self-wall 1,70 s.
  - Schritt 2 (Commit `4f4500f`: normalize Pass-2, all-Keep nach toLowerCase):
    Sync-Lauf ac20 **Pass 45337 ms wall**. Log `07LWU00000R5sg92AB`: Leaf-CPU
    12112 ms — die Kurve liegt uniform ~10% über dem 13:40-Lauf (Plattform-DML-
    Lauf-zu-Lauf-Streuung der Nested-Updates; Wall 13 s schneller, DataQuality
    self-wall 17,3 → 11,3 s). Max-Limits-Block 13101 vs. Tod vor Fix bei 15018.
  - **Async-Lauf `707WU00001d9o3r` (CI-Fail-Modus): 18/18 Passed, 0 Fail.**
- [x] ac20 nachher: **6×grün** (Guardrail: 5), beide Modi abgedeckt:
  13:40 Sync 58221 ms · 13:44 Sync 45337 ms · 13:48 Async `707WU00001d9o3r`
  63904 ms (CI-Fail-Modus) · 13:50 Suite `707WU00001d9l7p` 73946 ms (159/159) ·
  13:53 Sync 71327 ms · 13:55 Async `707WU00001d9xZn` 62966 ms. 0 Fail.
  Regression-Suite (19 Klassen, RunSpecifiedTests): **159/159 Passed** —
  523-Perf (inkl. Legacy-Referenzbaseline), 497×6, 539, 384, 560-VisitInfo,
  538×2, 529, 550, 520, 547, ContactErasure, GroupRollupTriggerTest,
  GroupRollupServiceTest.
- [x] Import-Pfad-Verifikation (ADR-4): **code-seitig verifiziert — kein
  Import-/Integrationspfad im Repo insertet Accounts in bulk.** Produktcode-
  Account-Inserts: nur `AccountDuplicateController` (EIN Record, UI) und
  `ReferenzanfrageService` (Referenzanfrage-Objekt, kein Account-Insert).
  Alle Rebuilder/Batches chunken pro Transaktion (Haus-Muster) und schreiben
  Updates (Scoring/Rollup), keine Inserts. Test-Fixtures sind die einzigen
  Multi-Account-Inserts. OFFENER REST (Org-Wissen Nutzer/PO): externe
  Data-Loader-Importe > 1400 Accounts in einer Transaktion — code-seitig
  nicht prüfbar, in den Jira-Kommentar aufgenommen.

## CI-Nachtrag (27.12.2026, Versuche 1–3 auf PR #313)

Der Fix ist verifiziert (6× grün + Suite 159/159), aber der CI-Smoke rotiert seit
14:00 UTC dreimal mit demselben Bild — **kein Test-Fehler, sondern ein
Budget-Problem**:

| Versuch | Validation | created | cancelled | Report beim Canceln |
|---|---|---|---|---|
| 1 | `0AfWU00000eH4sz0AC` | 14:00:29 | 14:30:51 | — |
| 2 | `0AfWU00000eH6l70AC` | ~14:37 | ~15:12 | — |
| 3 | `0AfWU00000eH9330AC` | 15:14:38 | 15:44:44 | **2/2 Components deployed, 653/1326 Tests completed, 0 Test-Errors** |

- Attempt 3 beweist: die Validierung REND tests — mit ~22 Tests/min (Standalone-
  Voll-Suite morgens: ~92 Tests/min, ~15 min). Bei diesem Tempo braucht die
  Voll-Suite ~60 min → CI-Budget (30 min Wait, 35 min Step) ist um Faktor ~2 zu klein.
- Org-Pipeline zwischen/durchgehend HEALTHY: Dry-Run 4,4 s (15:14), Deploys 3–5 s,
  keine Blockaden ausserhalb der laufenden Validierung.
- Scope-Wahl ist Workflow-seitig (Produktklassen-Delta → RunAllTestsInOrg,
  `scripts/apex-gate.sh`, STUFE-Umgebung) — `.github/workflows/` ist Agents
  nicht editierbar (AGENTS.md) → Eskalation an Nutzer/DevOps.
- Eigene Messung AC4-nah: 159/159 der 19 Design-Klassen + 6× ac20-Klassen-Läufe
  sind die belastbarste Verdict-Quelle bis das CI-Budget geklärt ist.

## Design-Ziel „≤ 8 s Insert-Teil" — Erreichbarkeit (Befund an Architect)

Die verbleibende Leaf-Phase CPU (~11–12 s) wird dominiert vom **SCRUM-529-
Scoring-Nested-Update** (2000 Zeilen Plattform-DML inkl. Validation-/Duplicate-
Framework, self-wall 11,3 s) — das ist Produkt-SEMANTIK („Score ab Go-Live",
Write-on-Change, Savepoint-Muster, Rebuilder-Reparatur) und darf nicht
verändert werden. Die im Design genannten drei Trigger sind nachweislich
entweder bereits billig (LockGuard 6 ms/Inv.) oder nach der Optimierung
(Guard 1,4–1,7 s self-wall gesamt, VisitInfo ~0,2 s). Ein Ziel ≤ 8 s für den
Insert-Teil ist ohne Semantic-Change am Scoring-Write NICHT erreichbar.
Gemesserte Margin zur Erzwingungsgrenze (14,2–15,1 s): Method-Peak jetzt
~12–13,1 s CPU → Margin ~1–3 s; Async-Verifikation grün.