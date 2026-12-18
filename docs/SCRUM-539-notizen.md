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

## Verifikation (ausstehend bis Lauf)
- Deploy NoTestRun + Test-Run: SCRUM539DupGuardFieldFilterTest + Regression (SCRUM497DuplicatePairTest, SCRUM497DuplicateFlsTest, SCRUM497GuardBulkJobTest, SCRUM523DuplicateGuardPerfTest, SCRUM388AccountReactivationTest, SCRUM410CustomerTransferTest).
- AK4: Kombinationslauf 539-Fix + 538-Testklassen mit URsprünglichem ac20 (af57f03-Body, expliziter Recalc im Fenster) in Test-Org — Ergebnis hier eintragen.
- Vorab-Analyse SCRUM497GuardBulkJobTest: Phase 2 updated nur Industry (irrelevant) → nach Fix p2=0, aber Non-Vacuity ist p1+p2>=1 und p1 (Insert-Pfad, unverändert) trägt das → Test bleibt grün.