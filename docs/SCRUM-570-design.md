# SCRUM-570 Design — Account-Trigger-CPU bei 2000er-Bulk-Skala (ac20)

**Ticket:** SCRUM-570 (Bug, High) · **Autor:** architect-agent · **Datum:** 2026-12-27
**Baseline:** origin/master `2acd8c2` · **Branch:** `feature/SCRUM-570-trigger-cpu-opt`

## Ziel

`GroupRollupServiceTest.ac20_groupOf2001_groupWideFigures_and_syncCost` muss mit
Margin unter der CPU-Erzwangsgrenze laufen — ohne Assertion-Änderung, ohne
Fixture-Verkleinerung, ohne Regel-Änderung.

## Befund-Lage (Developer-Messung Kommentar 25150; gegen Code verifiziert)

- **Plattform-Duplikatregeln sind NICHT die Quelle:** 64 `DUPLICATE_DETECTION`-Aufrufe,
  0,018 s Gesamtwallzeit (Log `07LWU00000R5q1e2AB`). Die Ticket-Hypothese ist entkräftet.
- **Quelle ist die kumulative Trigger-CPU des 2000er-Leaf-Inserts:** ≈ 14,07 s
  (`CustomerDuplicateGuardTrigger` 8,68 s / 40 Inv., `AccountLockGuard` 3,91 s / 10 Inv.,
  `AccountVisitInfoTrigger` 1,23 s / 20 Inv., `GroupRollupTrigger` 0,25 s).
  Die Methode stirbt bei 15,02 s; die Erzwangsgrenze liegt messbar bei 14,2–15,1 s
  (SCRUM-569-Messung) → Boundary-Flakiness, Historie 27.12.: Fail/Fail/Pass/Fail.
- **Die Fixture ist bereits maximal gehärtet** (Code-Kommentare in ac20 + meine Lektüre
  des Service): `spreadName` (nicht-ähnliche Namen), eindeutige `BillingCity` pro Record
  (Guard-Fast-Path), EIN Bulk-Insert (Chunking gemessen tödlich: „Too many SOQL 101"),
  `allowSaveOptions()` (Prod-Regel), redundanter Recalc aus dem Fenster entfernt.
  Drei Alternativen (cityless, reparent, chunking) sind dort bereits dokumentiert
  verworfen. Testseitig gibt es keinen Hebel mehr ohne Semantik-Änderung.
- **VisitInfo-Deploy-Zeitpunkt** (24.12., SCRUM-560) ist ein plausibler Erklärungskandidat
  für den Knick nach dem letzten grünen Lauf (26.12. 17:24): seine 1,23 s sind genau der
  Abstand zur Grenze. Decision-relevant ist aber: die Grenze bestimmt die KUMULATIVE
  Trigger-CPU, nicht ein einzelner Trigger — der Beweis des Deploy-Zeitpunkts ist
  optional und blockiert nichts.

## Richtungs-Entscheidung (ADR)

1. **Kein Fixture-Shrink in diesem Ticket.** AC9 (`Group_Size` 2001, `Descendant_Count`
   2000, Gruppen-Identität root=leaf=plainLeaf) und technische AC8 („Sync-Kosten skalieren
   mit Ancestor-Tiefe, nicht Gruppengröße", Query-Cap) sind EXPLIZITE 2000er-Skala-ACs:
   SCRUM-538-Design (Zeile ~343) verlangt „Skala 2000+: correctness-Beweis über einen
   Test, der eine Gruppe mit > 2000 Accounts aufbaut". Eine Verkleinerung würde ein
   dokumentiertes Design-AC entwerten; die Nutzer-Freigabe vom 27.12. galt nur
   explizit für den SCRUM-410-Test. (Interim-Option für den Nutzer: siehe Offene Punkte.)
2. **Keine Regel-Klärung.** Befund 1 (0,018 s) macht sie wirkungslos.
3. **Dauerhafte Lösung = Produkt-CPU-Optimierung der Account-Trigger im Bulk-Pfad**,
   gedeckt durch dieses ADR (damit ist die Ticket-Vorgabe „KEINE Produktcode-Änderung
   ohne Specs/ADR" erfüllt). Ziel: kumulative Trigger-CPU pro Account-Record so senken,
   dass der ac20-Leaf-Insert deutlich unter die Erzwangsgrenze kommt
   (Orientierung: ≤ 8 s statt 14,07 s für den Insert-Teil).
4. **Produkt-Signal mitnehmen:** ~7 ms CPU/Record kumuliert über die vier Trigger heißt:
   ein Einzel-Transaktion-Bulk über ~1400 Accounts sprengt die 10-s-Sync-Grenze in
   JEDER Org — CPU ist pro Transaktion, Trigger-Chunking (Plattform: 200er-Phasen)
   spart keine CPU. Ob House-Importe je so importieren, ist Org-Wissen: im
   Implementierungsticket verifizieren (Import-Pfade/Integrationen), falls ja ist es
   ein echter Prod-Skalierungsdefekt, nicht nur ein Test-Problem.

## Optimierungs-Leitplanken (verbindlich)

1. **Assertions unangetastet:** ac20 behält 2001/2000/Identitäts- und AC8-Cap-Assertions
   wortgleich; keine Methode wird übersprungen, nichts verkleinert.
2. **Semantik je Trigger unverändert:** Guard darf nie werfen/blockieren (ADR-4 aus
   SCRUM-497), `Lock_Reason__c`-Auto-Clear (SCRUM-384 AC4) und der VisitInfo-
   Änderungsnachweis (SCRUM-560) bleiben inhaltlich exakt wie heute.
3. **Bestehende Suiten bleiben grün:** `SCRUM523DuplicateGuardPerfTest` (inkl.
   Legacy-Referenzbaseline — die darf nur durch User-Entscheidung sterben),
   SCRUM-497/539/386-Guard-Tests, SCRUM-384-LockGuard-Tests, SCRUM-560-VisitInfo-Tests,
   SCRUM-538-Rollup-Tests.
4. **Reihenfolge nach Messung, nicht nach Annahme:** Guard-Insert-Pfad zuerst
   (8,68 s, größter Block; SCRUM-523/539 haben Update-Pfad und Pair-Walk bereits
   optimiert, der Insert-Pfad `handleBeforeInsert`/`candidatesFor` nicht), dann
   LockGuard (3,91 s — zuerst klären, warum 10 Before-Update-Invocations im Fixture-
   Pfad laufen und was der Handler pro Record kostet), VisitInfo zuletzt (1,23 s).
5. **Haus-Bulk-Regeln bleiben:** ein Bulk-Insert, `allowSave`, eindeutige Cities —
   die ac20-Fixture wird nicht umgebaut, nur die Trigger werden billiger.
6. **Evidenz:** gemessener ac20-Lauf (RunLocalTests der Klasse) mit CPU-Werten in
   `docs/SCRUM-570-notizen.md` — Vorher 14,07 s (Insert-Teil) / 15,02 s (Tod),
   Nachher mit Margin; 5 aufeinanderfolgende grüne Läufe der Klasse wie bei 410.

## ⚠️ Offene Punkte

- [ ] **Nutzer-Entscheidung (Interim, blockiert die Optimierung NICHT):** Bis der Fix
  liegt, ist ac20 grenznah-flaky und färbt den CI-Smoke (RunAllTestsInOrg) zufällig rot.
  Entweder (i) Flakiness akzeptieren und Fix priorisieren, oder (ii) temporärer,
  dokumentiert revert-pflichtiger Fixture-Shrink (wie bei 410 eine Nutzer-Freigabe).
  Meine Empfehlung: (i) — der Fix ist der einzige dauerhafte Weg und (ii) würde
  das 538-Design-AC nur vertuschen.
- [ ] Import-Pfad-Verifikation (ADR-4): Organic-Wissen des Nutzers/PO, ob jemals
  > 1400 Accounts in einer Transaktion importiert werden.

---

Autoritative Build-Spec: dieses Dokument. Der Jira-Kommentar ist Zustellung.
Story geht an developer-agent (Spalte „In Bearbeitung").