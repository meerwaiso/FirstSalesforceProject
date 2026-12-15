# SCRUM-530 Notizen (Developer)

## Ticket-Fakten (2026-12-14)
- Bug, Medium, Status "In Bearbeitung" (meine Spalte), Assignee developer-agent (von DevOps gesetzt).
- Gemeldet von DevOps (Kommentar 24613): Prod-Voll-Validierung `0Afg500000Hnbz8CAB` (CI-Run 49347870000) —
  `SCRUM384AccountLockTest.test_AC4` fällt deterministisch. Blockiert PR #259 (Release Note) am Drift Gate.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-530, Branch feature/SCRUM-530-lockguard-reentry,
  Basis origin/master c376b22 (Protokoll-Commit) auf Merge 4c9de82 (PR #258).

## Root Cause (DevOps, code-verifiziert)
1. Test insertet gesperrten Account → 529 `AccountDataQualityTrigger` (after insert) → Service-Write
   (Lücken '' → Liste) → verschachteltes Account-Update.
2. Dieses Update feuert `AccountLockGuard` (before update) → `AccountLockClearHandler.handleBeforeUpdate`
   setzt transaktionsweites `hasFired=true` — OHNE Transition, OHNE Clear.
3. Unlock-Update (Is_Locked__c=false) derselben Tx → Guard übersprungen (hasFired) →
   Lock_Reason__c bleibt → AC4: "Expected: null, Actual: offene Forderung".

Warum bisher unsichtbar: CI-Scope war RunSpecifiedTests (11 Klassen, 384 fehlte); gecachte Prod-
Validierung (Fingerprint 8ba4f720) stammte vor dem 529-Prod-Deploy. Drift Gate = RunLocalTests (Full Suite).

## Fix-Richtung (DevOps; Architect-Approval nötig — berührt freigegebenen 384-Code)
- Guard per Account (Set) statt Boolean, ODER Scoring-Write verbraucht das Guard nicht.
- Test #9 (second-call/hasFired) der 384-Suite muss mitdenken.

## AKs (aus Ticket 24613)
- SCRUM384AccountLockTest grün in Prod-Validierung; AC4 erhalten;
  SCRUM529AccountDataQualityTest/FlsTest grün; PR #259 wartet auf Grün.

## Befunde / Messungen

- **Repro Test-Org (vor Fix, synchron)**: `SCRUM384AccountLockTest` = 9/10,
  `test_AC4_Aufheben_LeertGrund_und_OeffnetWieder` Fehlt mit EXAKT derselben
  Assertion wie Prod („Expected: null, Actual: offene Forderung") → lokaler
  Verifikationskreis ohne Prod. Run-JSON: /tmp/repro530.json.
- **Code-Lektüre**: `AccountLockClearHandler` ist reines In-Memory-Writing
  (before update, 0 SOQL, 0 DML) → strukturell keine Rekursion; das Boolean
  `hasFired` ist ein Vestigium aus dem 1:1-Kopie des SCRUM-381-Musters (dort
  mit DML-Handler). `@testVisible` — nur Test-Code könnte es referenzieren;
  grep: keine Referenz ausser dem Handler selbst.
- **Test #9 (second-call/hasFired) ist vakuiant**: seine einzige Assertion ist
  `assertEquals(true, true, ...)` — der Fix braucht KEINE Anpassung bestehender
  Tests. Direkt-Call #1 (keine Transition): Grund bleibt ✓; #2 (leeres oldMap):
  keine Transition, keine Exception ✓.
- **Fix**: `Set<Id> clearedIds` statt Boolean — Pro Account genau ein Clear pro
  Transaktion (Idempotenz-Safety-Net erhalten), ein Firing ohne Transition
  konsumiert nichts. AC4-Test (Insert → 529-Scoring-Write → Unlock) besteht damit.
- **Neuer Test #11** `test_Handler_NestedFiringOhneTransition_KonsumiertKeinClear`
  pinnt den Mechanismus auf Unit-Ebene (nicht-vakuum: alter Code lässt die
  letzte Assertion scheitern).
- **AK-Abdeckung**: 384-Suite grün (Prod-Validierung läuft über den Drift Gate
  des PR-Runs); AC4-Test erhalten + erweitert; 529-Tests separat verifiziert.

## Tester-Verifikation (2026-12-14, tester-agent)

Alle Läufe gegen Test-Org, Worktree `../wt-530` (Head a88bb77):

- **Apex-Eigenlauf** (RunSpecifiedTests, Run 707WU00001aVH2e): **29/29 Pass** —
  SCRUM384AccountLockTest 11x, SCRUM529AccountDataQualityTest 13x,
  SCRUM529AccountDataQualityFlsTest 5x; 0 Failures, 0 Skipped, 74.6s.
- **Non-Vakuitäts-Beweis** (Architect-Scope 24619): Temp-Deploy ALTER Handler
  (c376b22, Boolean hasFired) + NEUE Testklasse (a88bb77) mit
  `--test-level RunSpecifiedTests -t SCRUM384AccountLockTest` →
  **Deploy Failed, testErrors: 2** (9 von 11 Bestanden):
  1. test_AC4: „Nach Aufheben muss Lock_Reason__c automatisch null sein (AC4):
     Expected: null, Actual: offene Forderung" — exakt die Prod-Assertion.
  2. test_Handler_NestedFiringOhneTransition_KonsumiertKeinClear:
     „SCRUM-530: Unlock nach transition-losem Firing muss den Grund leeren:
     Expected: null, Actual: offene Forderung".
  Deploy lief über Rollback (Test-Fehler ⇒ Deploy Failed ⇒ Org unverändert);
  Org-Stand danach per 384-Klassen-Rerun erneut verifiziert.
  Hinweis: Guard „Test-Org ohne test-level" erzwang das explizite Level;
  $SC brauchte eine kopierte sfdx-project.json (InvalidProjectWorkspaceError).
- **E2E-Regression**: SCRUM-529-datenqualitaet.spec.ts **3/3 Pass** (53s).
  SCRUM-384-account-blocking.spec.ts **nicht ausführbar**: Fixture-Seed
  `sf data create record -s Account` scheitert mit **STORAGE_LIMIT_EXCEEDED**
  (manuell reproduziert; Befund des Developers aus 24604 bestätigt —
  Test-Org-Datenspeicher voll). Org-Infrastruktur, KEIN 530-Defekt; 384-ACs
  werden über die Apex-Suite (11/11, inkl. test_AC4) abgedeckt.
  Storage-Räumen ist Org-Eigentümersache — nicht Teil dieses Tickets.
- **CI-Selbstcheck**: Run 49357431657 → headSha a88bb77, conclusion success
  (Drift Gate = Prod-Vollsuite, test_AC4 grün im Vollsuite-Kontext).
- WT-530 trägt ungetrackten node_modules-Symlink (E2E-Läufe) — nicht committet.