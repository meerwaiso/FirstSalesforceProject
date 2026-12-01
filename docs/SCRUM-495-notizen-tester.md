
## Round 3 at PR #226 head 6e50c5ace8 (2026-12-01)

- Artefact at head: 7 files; seam manifest `scr495-seam.xml` = 1 member `AccountSatisfactionRebuilder`, apiVersion 67.0; `scr495-tests.xml` = 3 test artefacts at 67.0.
- Test-Org runs (`sf project deploy start -o Test-Org -d <cls> -d <meta> --test-level RunSpecifiedTests --tests <Class>`, one class per call):
  SCRUM495FollowupFlsCauseTest 3/0 (cleanup_probeResidue 62 ms, withFollowupFls_savePasses 4949 ms, withoutFollowupFls_reproducesProdSignature)
  SCRUM442AccountRollupTest 6/0 (smallChunks_processEveryAccount 646, secondRun_touchesZeroRows 1133, ...)
  SCRUM367OpenCasesRebuildScaleTest 2/0 (16199 + 14542 ms)
- Verdict path in deploy JSON: j['result'].details.runTestResult (numTestsRun/numFailures); j['result'].success. NOT j['response'].
- Residue after all three (Test-Org): Account/Opportunity/Contact `Name LIKE 'TEST-SCRUM-495%'` = 0; `Case WHERE Subject LIKE ...` = 0 (Case has no `CaseName`/`Name` in SOQL -> INVALID_FIELD, the locator is `Subject`); `User WHERE Alias LIKE 's495%'` = 0; `SELECT COUNT() FROM User` = 8. The probe Users are NOT named by `Name` (Alias `s495*`, LastName `TEST-SCRUM-495 probe*`) and none persists -> "every run adds probe Users" does not reproduce here.
- Reproduced in Test-Org, no Prod run: `withoutFollowupFls_reproducesProdSignature` PASSES -> user granted master's list minus `SCRUM459_FollowupMonitoring_Read/_Write` gets DmlException containing `Followup_Required__c` + `OpportunityFollowupMonitorTrigger`. Cause of the trigger-named Prod errors = the running user's FLS, not org data.
- FLS chain (Test-Org): `PermissionSet WHERE Name LIKE 'SCRUM459%'` -> 3 defs (ids 0PSWU00000XZDH74AP _Read, 0PSWU00000XZS4r4AH _Write); `SELECT Id, AssigneeId, PermissionSetId FROM PermissionSetAssignment WHERE PermissionSetId = '<id>'` -> 2 grants each: 005WU000017tEKLYA2 = devops-agent@cline.test, 005WU000017tBhRYAU = meerwais.osmani@resourceful-bear-6f1u4j.com. `Assignee`/`Name` on PermissionSetAssignment = INVALID_FIELD.
- Jira quirk corrected: `Testen` IS a legal transition on this Bug (id 5 -> status Testen; then id 4 -> Deployment). Earlier reports said the opposite.
