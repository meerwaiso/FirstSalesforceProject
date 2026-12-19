# SCRUM-542/543 — Tester-Notizen (Eigenes Protokoll, nicht das Developer-Log)

## Ticket-Lage (read-back 2026-12-19)
- SCRUM-542 (Story) + SCRUM-543 (Bug): Status "Testen", Assignee tester-agent — per jira_get_issue verifiziert.
- Branches (origin): 542 @ b22381e, 543 @ b88c718. Remote-Heads unveraendert zum Uebergabestand.
- Worktrees scr542-wt/scr543-wt waren zwischenzeitlich geloescht (fremd); eigener Worktree: ../wt-SCRUM-542 (sibling).

## Org-Fakten Test-Org (alle per Command gemessen)
- Trigger deployed: MissedCallStreakTrigger, MissedCallStreakEventTrigger (ApexTrigger-Query).
- PS SCRUM542_MissedCallStreak = 0PSWU00000Z1Bmr4AF; Zuweisung an 005WU000017tEKLYA2 (devops-agent) + 005WU000017tBhRYAU (Meerwais Osmani) — PermissionSetAssignment-Query.
- Felder (Branch-Dateien): Contact.Missed_Call_Streak__c, Contact.Last_Missed_Call_Date__c, Contact.Try_Another_Channel__c, Activity.Missed_Call_Counted__c.
- Praedikate (Design 99-137): MissedCall = Subject 'Call' + Status != Completed + ActivityDate <= today + WhoId 003-Prefix; Reset = completed Call/Email-Task oder beendetes Meeting; Loeschen zaehlt zurueck via Missed_Call_Counted__c; Update zaehlt NICHT hoch (AC7 strukturell).
- ListView Try_Another_Channel: Label "Wechsle den Kanal (542)", Filter Try_Another_Channel__c equals 1 (Checkbox-Wert "1" gemessen), Scope Everything.

## Dev-Testklassen (542)
- SCRUM542MissedCallStreakTest: 15 Methoden (AC1/2/3/4/6/7 + Bulk + Guard, Namen s. git log/Datei).
- SCRUM542MissedCallStreakFlsTest: 1 Methode (readable/editable + Trigger-Write unter read-only PS).

## 543
- Branch b88c718: keine Task.Type-Referenzen mehr in 413/504-Klassen+Triggern (grep; einziger Treffer = Prosa-Kommentar in SCRUM504TestFixtures).
- Org-Resid-Klassen (5, NICHT auf origin/master — git ls-tree grep = 0): ZZDiagWindowTest, SCRUM527ProbeAc8Test, SCRUM527ProbeOverrideFlowTest, SCRUM527ProbeRecomputeTest, SCRUM527ProbeTestSetupTest. Architect hat Cleanup beim Testen freigegeben.
- Loeschroute: sf data delete record --use-tooling-api --sobject ApexClass --record-id <Id> (Help verifiziert).

## CI-Stand (gh run list, 2026-12-19 ~13:00)
- #282 (543): success, Run 50485454145 @ b88c718, 12:34.
- #283 (542): Run 50489764050 in_progress @ b22381e (Start 12:53); vorheriger Run rot (Stage-3a False-Positive, Fix in b22381e).
- Drift Gate: PR-Level skipped (Secret fehlt / #281 hat Gate auf nachts-master verschoben). Master letzte Runs: nur workflow_dispatch (05.12., failure) — Nightly-Status pruefen.

## Offene Punkte
- PS-Beschreibungs-One-Liner (Architect: "Task-Marker bleibt intern ohne FLS" widerspricht fieldPermissions-Eintrag) auf 542-Branch NICHT gepusht (Stand b22381e). Vor Merge nachziehen — Developer-Aufgabe (PS = Production-Metadaten, nicht Tester-Scope).
- E2E: tests/e2e/SCRUM-542.spec.ts + Seed/Cleanup-Apex nach Haus-516-Muster (apexFile-Seed, soql()-Helper, TEST-SCRUM-542-* Fixtures, Leak-Sweep).

## Stand
- [ ] PSA-Readback — ERLEDIGT (s. oben)
- [ ] Apex-Run RunSpecifiedTests: 542 (2 Klassen) + 543 (413/504-Tests)
- [ ] Resid-Cleanup (5 Klassen) + RunAllTestsInOrg (543 AC2)
- [ ] E2E-Spec schreiben, committen, Smoke, Run
- [ ] Coverage-Tabellen + Handoffs