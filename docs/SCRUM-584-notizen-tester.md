# SCRUM-584 Notizen (Tester)

## Re-Test 01.01.2027 01:33 — GRÜN
- Frame (Architect, 25269): Owner-Wechsel bei gleichem Account (Stable-Pfad
  des Fixes 701d7f2), Batch manuell per Database.executeBatch
  (Scheduler nicht gescheduled — Release-Org-Step).
- Fixtur: Account A (Fixture 578), Kontakt E auf A (2 Quals E1 X/Y +
  2 Manual-Shares auf den A-Owner), Kontakt D auf B (Owner CLI).
- Skript: tests/e2e/scr584-e2e-owner-change-retest.apex (Commit b003e22,
  auf bug/SCRUM-584-owner-change-followthrough, test-only über 701d7f2).
- Vor: A-Owner = Meerwais; E: Meerwais-Zeilen 2, CLI-Zeilen 2 (Owner);
  D: Meerwais 0, CLI 2.
- Aktion: Account A Owner Meerwais → CLI; Batch manuell.
- Nachher (Python-Assert, AC_584_RETEST_OK: True, 1 Poll):
  E: Meerwais-Zeilen **0**, CLI-Zeilen 2 (Befund-1-Merge: Manual-Ziel ==
  Record-Owner), Employer-Rollup bleibt A (kein Employer-Drift — reiner
  Owner-Wechsel); D: unangetastet (Meerwais 0, CLI 2).
- Unter dem alten Code: E-Shares blieben auf Meerwais (Stable-Zeilen wurden
  nicht geprüft) — der gemeldete Bug. Fix live verifiziert.
- Unit-Regression testSCRUM584_ownerChangeSameAccountShareFollows:
  Architect-Evidenz (3× Pass, 48/48 Zeilen ab 23:05:34Z, CI grün am Head
  Run 53053162016) — nicht neu gelaufen (Haus: keine Re-Runs
  verifizierter Schlüsse).

## ORG-ZUSTANDSÄNDERUNG DURCH DEN RE-TEST (wichtig für Folgetests)
- Account A (TEST-SCRUM578 Firma A) Owner ist jetzt der CLI-User
  (005WU000017tEKLYA2), NICHT mehr Meerwais. Rückwärtswechsel wäre
  widersprüchlich (E-Shares zeigen auf CLI = aktuellen Owner; ein
  Owner-Zurücksetzen ohne Batch-Refresh würde Doku/Sharing inkonsistent).
  Zustandskonsolidiert: E-Shares → CLI = aktueller Owner ✓.
- Kontakt D liegt auf Account B (aus dem 578-AC4-Re-Test), Shares → CLI.
- Fixtur-Skripte (scr578-e2e-*.apex) matchen weiter über Namen; der
  578-AC4-Re-Test-Skript-Owner-Wechsel-Annahme (A-Owner = Meerwais) ist
  HISTORY — ein Wiederholungslauf müsste den Owner zuerst setzen.