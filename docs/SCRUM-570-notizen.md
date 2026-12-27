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

- [ ] CPU pro Trigger vor Optimierung (eigener Lauf, Klasse allein):
- [ ] CPU pro Trigger nach jedem Optimierungsschritt:
- [ ] LockGuard: warum 10 Before-Update-Invocations im ac20-Pfad?
- [ ] ac20 nachher: 5x gruen? CPU-Werte:
- [ ] Import-Pfad-Verifikation (ADR-4): Ergebnis: