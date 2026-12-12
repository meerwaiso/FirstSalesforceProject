# SCRUM-527 — Notizen (Tester)

Verifizierung Stand 2026-12-12. Spec: docs/SCRUM-527-design.md (autoritativ, Architect).
Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/worktrees/SCRUM-527, Branch feature/SCRUM-527-forecast (HEAD b300abd, in sync mit origin).

## Org-Fakten (Test-Org, gemessen 2026-12-12)
- Aliases: Test-Org = devops-agent@cline.test (00DWU00000oibVJ2AY), Prod-Org = devops-agent@cline.de. Kein Default-User.
- Deployt: 9 Produktionsklassen (ForecastGuard/RecalcService/RecalcBatch/Rebuilder/FreezeBatch/FreezeScheduler/CorrectionService/QuarterlyController) + 5 Testklassen (SCRUM527Forecast{Recompute,Override,Freeze,SharingFls,Coverage}Test) + 4 Probeklassen (SCRUM527Probe{Ac8,OverrideFlow,Recompute,TestSetup}Test — Debug-Artefakte, NICHT im Branch, 5/11 Methoden fail by design, Loeschung durch Deny-Rule blockiert → User/DevOps-Entscheid).
- Opportunity.Is_Committed__c existiert. Forecast_Line__c / Forecast_Snapshot__c / Forecast_Correction__c existieren.
- ReportType SCRUM527_Forecast_Vs_Actual deployed (Developer verifiziert via Retrieve; Analytics-REST liefert Fehler-Array, NICHT als Existenznachweis tauglich; SOQL 'CustomReportType' not supported).
- PS-Zuweisung: 6 Zuweisungen, NUR an devops-agent (005WU000017tEKLYA2) + Meerwais Osmani (005WU000017tBhRYAU), je alle 3 PS. Die 3 Test-User scr527.* haben KEINE PS (nur fuer Live-E2E noetig; Apex-Tests nutzen eigene @TestSetup-User).
- Hierarchie-Testdaten (vom Tester in frueherer Session angelegt, read-back 2026-12-12):
  - Meerwais Osmani (005WU000017tBhRYAU, Alias MOsma, SysAdmin) = Director, ManagerId=null, 33 eigene Opps
  - devops-agent (005WU000017tEKLYA2, Alias devo, SysAdmin) = Manager A, ManagerId=Meerwais, 153 eigene Opps
  - T527MB / scr527.mgrb (005WU00001BoXMvYAN, Standard Platform User) = Manager B, ManagerId=Meerwais (Peer von devops), 0 Opps
  - T527RA / scr527.repa1 (005WU00001BoXOXYA3) = Rep unter devops, 4 TEST-527-Opps
  - T527RB / scr527.repb1 (005WU00001BoXQ9YAN) = Rep unter mgrb, 3 TEST-527-Opps
- 11 aktive User.

## TEST-527 Opportunity-Fixtures (7, read-back 2026-12-12, alle Is_Committed__c=false)
- RepA1: Q4WON Closed Won 10000 (2026-12-15); Q4OPEN Negotiation/Review 20000 (2026-12-20); Q1OPEN Proposal/Price Quote 15000 (2027-02-10); Q4LOST Closed Lost 99999 (2026-12-10)
- RepB1: Q4WON Closed Won 5000 (2026-12-18); Q4OPEN Id. Decision Makers 7000 (2026-12-22); Q2OPEN Qualification 3000 (2027-05-05)

## Apex-Testlauf (eigenständig, Run 707WU00001a1ZRz, 2026-12-12)
- `sf apex run test -o Test-Org --tests <5 Klassen>`: **27/27 PASS, Pass Rate 100%, Fail 0%, Skip 0%**.
- 27 @isTest-Methoden (Coverage 8, Freeze 3, Override 4, Recompute 8, SharingFls 4). Human-Tabelle zeigt 22 Testmethoden + 5 @TestSetup = 27.
- SharingFlsTest manuell geprüft: ECHTE Assertions (keine Dummy). techAC3: Objekte ohne PS isAccessible=false (negativ, mit Profil-Precondition), mit _Read true. ac7: exakte Visible-Subject-Counts (mgrX=2, Peer ausgeschlossen, dirY=5, Rep=1) ueber User-Mode-Controller + runAs.

## Live-Verifikation (eigener Recompute-Lauf,匿名 Apex ForecastRecalcService.recompute({repA1,repB1}), 2026-12-12)
Rep-Zeilen (SAUBER — repA1/repB1 besitzen nur TEST-527-Opps), alle stimmen mit Erwartung überein:
- RepA1 2026-Q4: Won 10000, Committed 0, BestCase 20000 (Lost 99999 raus) ✓ AC1/AC3/AC4
- RepA1 2027-Q1: BestCase 15000 ✓
- RepB1 2026-Q4: Won 5000, Committed 0, BestCase 7000 ✓
- RepB1 2027-Q2: BestCase 3000 ✓
Manager-Rollups:
- mgrb (BoXMvYAN) 2026-Q4: Won 5000, BestCase 7000 = repB1 exakt ✓ (sauber: mgrb owns 0 Opps, manages nur repB1) → AC7 Rollup LIVE bewiesen
- Peer-Isolation LIVE: mgrb 2027-Q2 = 3000 (nur repB1), NICHT 4500 → devops' Zweig (1500) unsichtbar ✓ AC7
- Mehrstufig: Meerwais 2027-Q2 = 4500 = devops (1500) + mgrb (3000) ✓ AC7 (Director sieht beide Zweige)
- devops/Meerwais-Zeilen mit echten Opps überlagert (devops 2026-Q4 Won 4.52M etc.) — nicht fixture-clean, Mechanik aber durch mgrb + Apex-Tests bewiesen.

## AC-Zuordnung (Testmethode → AC)
- AC1/AC2: RecomputeTest.ac1Ac2_threeFigures_perRepLine (+ live Rep-Zeilen)
- AC3/AC4: RecomputeTest.ac3Ac4_stageTransitions_updateFigures (+ live: Lost 99999 raus)
- AC5: RecomputeTest.ac5_quarterMove_reflectsInBothQuarters
- AC6: RecomputeTest.ac6_ownerChange_movesFigures_rollupStable_sharesUpward
- AC7: SharingFlsTest.ac7_hierarchyVisibility_positiveAndNegative + OverrideTest.ac7_peerManager_andSelfOverride_rejected (+ live mgrb/Peer/Meerwais)
- AC8: RecomputeTest.ac8_repSeesOwnLinesOnly_andNoAccessWithoutPS + CoverageTest.controller_getOwnForecast_noAccessWithoutPS
- AC9/AC10: OverrideTest.ac9Ac10_managerOverride_withReason_rollsUp + ac10_overrideWithoutReason_rejected + SharingFlsTest.ac9_managerPS_grantsOverrideEdit
- AC11: RecomputeTest.ac11_persistedChain_sharesFollowLineNotLiveManager
- AC12: FreezeTest.ac12_freeze_snapshotsPerSubject_idempotent_immutable + CoverageTest.scheduler_* (3)
- AC13: FreezeTest.ac13_salesOpsCorrection_withTrail_andGuards
- AC14: ReportType deployed; Report-Instanz + Level-Sharing = ORG-SCHRITT (DevOps); 4-Quartals-Vergleich erst ab 2027-Q3 fuellbar (erster Freeze 2026-Q4 an Quartalsende 2026-12-31) — PO-Kenntnisnahme "nicht blockierend". Mechanik (Freeze) durch AC12 bewiesen.
- techAC3 (negativ FLS): SharingFlsTest.techAC3 + CoverageTest.controller_noAccess
- techAC5 (Rebuild idempotent): RecomputeTest.techAC5_rebuildIsIdempotent
- Delete-nobody: CoverageTest.trigger_lineDeleteBlockedWithoutBypass

## Offene Org-Schritte (DevOps, nicht Code-Defekte)
1. Report-Instanz SCRUM527_Forecast_Vs_Actual + Level-Sharing (Public Groups) — fuer AC14.
2. LWC-Platzierung forecastQuarterly (App Builder / App-Page / Tab) — fuer UI. Playwright-E2E erst danach moeglich; Sichtbarkeit jetzt via Apex runAs+Share-Readback bewiesen (Architect-Weg).
3. Freeze-Cron System.schedule (nightly) — fuer automatischen Quartals-Freeze.
4. scr527.* PS-Zuweisung (falls Live-E2E gewuenscht) — Deploy ≠ Assign.
5. 4 Probeklassen in Test-Org loeschen (Deny-Rule blockiert) — User/DevOps-Entscheid.

## VERDICT: PASS → DevOps-Agent (Column Deployment). Keine Defekte. AC1-13 bewiesen, AC14 Mechanik bewiesen + dokumentiertes Timing/Org-Limit.