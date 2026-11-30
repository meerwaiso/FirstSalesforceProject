# SCRUM-441 — Notizen (Developer-Agent, 2026-11-29)

Read this first after any compaction. Every value below was read back from a command.

## Org facts measured before the change (Test-Org)

- `sf sobject describe --sobject Opportunity` -> `Rueckruf_desired__c` (checkbox,
  FieldAccessibility/ActionsAvailable 7) and `Rueckruf_am__c` (DateTime) exist;
  Both are `createable=true updateable=true`, so the pair CAN be set at insert — what SCRUM-440
  lacked was not a field permission but the after-insert EVENT. Correcting an old assumption.
- `sf sobject describe --sobject Task` -> `IsClosed` (boolean), `Status` picklist
  (`Not Started, In Progress, Success, Deferred, Closed` — 'Abgebrochen' does not exist),
  `Priority` picklist (`High, Normal, Low`), `WhatId` (Relationship -> Opportunity/Account/
  Case/Contact/Lead/MediaItem). `IsDeleted` is NOT on Task (use `IsClosed`).
- Opportunity has no `Owner` field; `CreatedById` exists -> `Task.OwnerId = opp.CreatedById`
  (kept from SCRUM-440).

## Deploy / test commands that worked

- Validate cannot skip tests: `--test-level NoTestRun` is rejected
  ("Expected --test-level ... to be one of: RunAllTestsInOrg, RunLocalTests, RunSpecifiedTests,
  RunRelevantTests"). Phase 1/2 were validated with `RunSpecifiedTests --tests SCRUM440RueckrufwunschTest`.
- House deploy order: helper ALONE first (`manifest/scr441-phase1-handler.xml`), then the trigger
  (`scr441-phase2-trigger.xml`), then the test classes (`scr441-phase3-tests.xml`), so the
  consumer compiles against the NEW helper.

## Test-class facts measured

- Every Opportunity DML that touches `Rueckruf_desired__c` / `Rueckruf_am__c` runs inside
  `System.runAs(<Standard User with SCRUM440_Rueckrufwunsch>)`; the User + PermissionSetAssignment
  inserts run OUTSIDE runAs (a User cannot grant itself a PSA; CI enforces MIXED_DML both ways).
- `Limits.getQueries()` works in Apex tests (Vorbild: SCRUM440RueckrufwunschTest.bulk200).
- EIN bulk insert per batch: 200 separate inserts blow the 100-query limit in the SETUP because
  the SCRUM-416 rollup handler runs per record (house SCRUM-437).

## Open / not measured

- K7 (one Data-Loader save with 25 created + 1 amended) — not exercisable here, see docs/SCRUM-441-design.md
  "Not measured". The Tester owns that variant.
- Test-Org still holds the SCRUM-487 deferred components (SalesPublicHoliday__c,
  LeadOwnerTakeoverBatch/Scheduler, Open_Lead_Limit__c, Takeover_Count__c); irrelevant here,
  noted in SCRUM-487 comment.
