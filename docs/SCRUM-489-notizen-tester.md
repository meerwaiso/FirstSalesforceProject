# SCRUM-489 — Tester-Notizen (29.11.2026)

Survives the compaction — open this first if you land on SCRUM-489 again.

## Measured (own commands, 29.11.2026)

- Prod-Org repro (DevOps, comment 23962): 15 tests / 14 pass / 1 fail, `SCRUM457AbsenceSyncTest.teamLeadRecordsAbsenceForAColleague` line 427, `MIXED_DML_OPERATION … Account, original object: PermissionSetAssignment`.
- Same class, same run command in **Test-Org** -> 15/15 Pass, orgId 00DWU00000oibVJ2AY, user devops-agent@cline.test. The MIXED_DML does NOT reproduce in Test-Org.
- Reason: the two orgs hold **different source** for the class. md5 via `sf project retrieve start -o <org> -m 'ApexClass:SCRUM457AbsenceSyncTest' -r <dir> -c`: Test-Org 70a2f55e…, Prod-Org 0c63af23…, branch blob `feature/scr457-absence` 1e1bcb14…. Only `refs/remotes/origin/feature/scr457-absence` has the file; **no ref anywhere holds the green @TestSetup variant**.
- Test-Org's green variant: sick colleague + their 2 Account rows seeded in `@TestSetup` (own transaction), Absence insert inside `System.runAs(teamLead)`, mirror asserted via `WHERE Name = 'SCRUM457 Akt TL 0' OR …` (TestSetup statics are not visible from test methods).
- `git log -3 … -- SCRUM457AbsenceSyncTest.cls` -> last branch edit 2026-10-31 15:04 (e1c6314); branch head 6f0a867 never touched the file again.
- `scripts/apex-gate.sh --base origin/master --tests SCRUM457AbsenceSyncTest` -> **APEX GATE: green — validate, in sync, run** (stage 1: 15 tests / 0 fail; stage 2: org == branch; stage 3: Test Run 707WU00001XLAYa, Tests Ran 16, Pass Rate 100%). Coverage of the unit: AbsenceSyncHandler 95 %, AbsenceSyncTrigger 100 %.
- `git ls-tree -r origin/fix/SCRUM-488-absence-sync-query` holds `AbsenceSyncHandler` + `AbsenceSyncTrigger`, **not** SCRUM457AbsenceSyncTest.cls -> no file collision with SCRUM-488.
- The SCRUM-457 Absence unit is still not on master (`git ls-tree -r origin/master | grep -i absenc` -> 0 files); it ships via `manifest/scr457-prod-release*.xml`.

## Commands that behaved differently than expected

- `sf project retrieve start` rejects `--directory` and `-y`; the flag is `-r/--output-dir`, and the output dir must be **inside the project root** (OutputDirOutsideProjectError).
- `sf data query` needs `-q <SOQL>` + `-t/--use-tooling-api`; a bare positional query is an "Unexpected argument". `ApexClass` has no `LastUpdated` column.
- `sf project deploy start` has no `--path` in 2.150.6 — it is `-d/--source-dir`.
- `scripts/apex-gate.sh` diffs `base...HEAD`, so an **uncommitted** spec makes it print "nothing to test" — commit before the gate.

## Owed by the next agent

- Prod-Org must get the fixed class and the Prod run re-executed (14/15 was Prod-only). Not mine — Prod-Org is DevOps'.
- Merge needs an explicit Architect-Agent approval on PR #213 plus green CI on the head.

