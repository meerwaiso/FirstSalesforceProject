# SCRUM-542/543 — Tester-Notizen (Eigenes Protokoll, nicht das Developer-Log)

## Ticket-Lage (read-back 2026-12-19)

- SCRUM-542 (Story) + SCRUM-543 (Bug): Status "Testen", Assignee tester-agent — per jira_get_issue verifiziert.
- Branches (origin): 542 @ b22381e, 543 @ b88c718. Remote-Heads unveraendert zum Uebergabestand.
- Worktrees scr542-wt/scr543-wt waren zwischenzeitlich geloescht (fremd); eigener Worktree: ../wt-SCRUM-542 (sibling).

## Org-Fakten Test-Org (alle per Command gemessen)

- Trigger deployed: MissedCallStreakTrigger, MissedCallStreakEventTrigger (ApexTrigger-Query).
- PS SCRUM542_MissedCallStreak = 0PSWU00000Z1Bmr4AF; Zuweisung an 005WU000017tEKLYA2 (devops-agent) + 005WU000017tBhRYAU (Meerwais Osmani) — PermissionSetAssignment-Query.
- Agent_Field_Access granted fuer alle 4 neuen Felder NUR readable=true (Retrieve + grep) — kein Edit-Recht ueber das PS hinweg.
- Felder (Branch-Dateien): Contact.Missed_Call_Streak**c, Contact.Last_Missed_Call_Date**c, Contact.Try_Another_Channel**c, Activity.Missed_Call_Counted**c.
- Praedikate (Design 99-137): MissedCall = Subject 'Call' + Status != Completed + ActivityDate <= today + WhoId 003-Prefix; Reset = completed Call/Email-Task oder beendetes Meeting; Loeschen zaehlt zurueck via Missed_Call_Counted\_\_c; Update zaehlt NICHT hoch (AC7 strukturell).
- ListView Try_Another_Channel im Org (Retrieve): Label "Wechsle den Kanal (542)", Filter Try_Another_Channel\_\_c equals 1, Scope Everything. Layout Contact-Contact Layout: 3 Feld-Referenzen (Retrieve + grep = 3).

## Ergebnis 542 — ALLE ACs GRUEN (2026-12-19)

- Apex RunSpecifiedTests Run 707WU00001bbQzjYAE: 62/62 Method-Result Pass (542 beid Klassen + 413/504-Tests).
  AC1 firstMissedCall_streakOne | AC2 thirdMissedCall_marksContact | AC3 reachedCall_resetsMarkedContact + updateToCompleted_resets |
  AC4 completedEmailTask_resets + endedMeeting_resets | AC6 deleteCountedCall_rollsBack + deleteThirdCall_unmarks + deleteUncountedTask_noRollback |
  AC7 updateDoesNotIncrement + legacyTaskUpdate_noCount + futureCall_notCounted | AC8 FlsTest fields_invisibleWithoutPS_readOnlyWithPS_triggerWriteSucceeds.
- E2E tests/e2e/SCRUM-542.spec.ts: 6/6 passed (zweimal, 56.9s/57.4s), 0 flaky, Leak-Sweep 0. AC1/2/3/4/5/8-UI.
- Geminierte Locators (Probe-Spec \_probe542.spec.ts): Details-Tab "- text: <Label> <Wert>"; Checkbox rendert Text "True"/"False"; Datum DD.MM.YYYY; ListView grid-name = Label; "Select N item(s)"-Zaehler.
- Seed-Live-Readback: ONE=1, MARKED=3/2026-12-19/True, RESETCALL+RESETMAIL=0/null/False, CLEAN=0.
- AC8-Edit-Lock: Plattform-Beweis via FlsTest (runAs Standard-User: ohne PS inaccessible, mit PS readable+nicht updatable). UI-Edit-Versuch in der E2E-Admin-Session wuerde Rep-FLS nicht abbilden (Profilrecht ueberlagert PS) — im Coverage-Table benannt.
- HTML-Report: wt test-report/index.html (6 expected / 0 unexpected).

## Ergebnis 543 — ALLE ACs GRUEN (2026-12-19)

- Resid-Cleanup: 5 Klassen per Tooling-Delete (sf data delete record --use-tooling-api --sobject ApexClass): ZZDiagWindowTest, SCRUM527Probe{Ac8Test,OverrideFlowTest,RecomputeTest,TestSetupTest} — danach Resid-Count 0. Nicht auf origin/master (git ls-tree grep = 0). Architect-Freigabe für Cleanup liegt vor.
- RunAllTestsInOrg Job 707WU00001bbnFSYAY (13:07-13:12 UTC): Completed, NumberOfErrors 0, ApexTestResult 1043/1043 Pass, 0 non-pass. Messroute: SELECT Outcome, MethodName FROM ApexTestResult WHERE AsyncApexJobId=... — GROUP BY mit COUNT() ist in dieser Org ein SOQL-Syntaxfehler ("unexpected token").
- AC1: Branch b88c718 grep — keine Task.Type-Referenzen in 413/504 (einziger Treffer: Prosa-Kommentar SCRUM504TestFixtures).
- AC3: 413/504-Tests alle Pass im 62/62-Lauf.
- AC4: PR #282 CI success (Run 50485454145 @ b88c718). Drift Gate: PR-Level skipped (Umstellung #281: nachts auf master, Cron "0 2 \* \* \*" seit 19.12); keine master-Laeufe seit 05.12 (gh run list) — erster Nightly-Lauf heute 02:00 UTC, vor Merge nicht pruefbar.

## Offene Punkte

- PS-Beschreibungs-One-Liner (Architect: "Task-Marker bleibt intern ohne FLS" widerspricht fieldPermissions-Eintrag) auf 542-Branch NICHT gepusht. Developer-Aufgabe (PS = Production-Metadaten). Als Merge-Voraussetzung in den 542-Handoff geschrieben.
- 542-Branch: 7 Tester-Commits lokal (Notizen x2, Seed x2, Spec, Probe) — Push nach Volllauf-Erfolg (CI-Konflikt-Vermeidung).

## Stand

- [x] PSA-Readback, Metadata-Retriebe, Resid-Cleanup
- [x] Apex-Run 62/62 (542 + 543 AC3)
- [x] E2E 6/6 zweimal, HTML-Report
- [x] Volllauf 1043/1043 (543 AC2)
- [x] Handoff 542: Kommentar 24798 + Attachment 10137 + devops-agent + Deployment (read-back)
- [ ] Handoff 543: Kommentar + Assignee + Spalte
- [ ] Push + CI-Check neuer Head
- [ ] Worktree wt-SCRUM-542 entfernen
