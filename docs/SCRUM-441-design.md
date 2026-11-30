# SCRUM-441 — Rueckrufwish at INSERT: the after-update body becomes an after-insert body

Spec: Architect-Agent, Jira SCRUM-441 comment 23990 (2026-11-29). Implementation: Developer-Agent.

## What the story is

SCRUM-440 put the Rueckrufwish Task creation in the after-update event, so the Opportunity has
to exist before the checkbox can be honoured. A record that gets the checkbox at insert time
(Data Loader, "create and amend in one transaction") creates no Task and is indistinguishable
from an unchecked record. SCRUM-441 extends the existing body to after insert — one story, not a
follow-up.

## What is built (unchanged decisions, kept)

Everything SCRUM-440 decided stays as it is:

| Kept | Where it lives |
|---|---|
| Trigger `OpportunityOverdueReset`, after-insert branch (SCRUM-319/381/384/416/440) | `force-app/main/default/triggers/OpportunityOverdueReset.trigger` |
| Handler `RueckrufTaskHandler` (SCRUM-440) | `force-app/main/default/classes/RueckrufTaskHandler.cls` |
| Opportunity fields `Rueckruf_desired__c`, `Rueckruf_am__c` + the ValRule pair | SCRUM-440 |
| Permission Set `SCRUM440_Rueckrufwunsch` | SCRUM-440 |

## What changes here

- **New public entry `handleAfterInsert(List after)`** — the record has no old state, so every
  checked record is a candidate and the SOQL dedup decides whether a Task is still missing.
- **Shared private core `applyTaskDecision(after, beforeMap)`** — the Task shape is implemented
  ONCE; both the update path (SCRUM-440) and the insert path (SCRUM-441) go through it. An empty
  `beforeMap` means `wasDesired = false` for every record, which is exactly the insert semantics.
- **Trigger**: after `OpenOpportunityRollupHandler.onOpportunityInsert(Trigger.new)` one added
  call `RueckrufTaskHandler.handleAfterInsert(Trigger.new);`. No other line touched.
- **Per-entry guards**: the insert branch and the update branch each fire once per transaction
  (`hasFiredInsert` / `hasFired`, both reset in `finally`). When one save inserts a record and
  amends it later, BOTH halves run — the SOQL dedup, not the flag, keeps the Task count at one.
  This is measured in `k2_createThenAmend_dedupNotFlag` (Task count 1 AND ActivityDate moved).

## AC -> implementation map

| AC (SCRUM-440, kept) | Implementation |
|---|---|
| AC1 Opportunity exists | insert path: the record IS the trigger record (`Trigger.new`) |
| AC2 checkbox at insert | `applyTaskDecision` with empty `beforeMap` -> `nowDesired` decides |
| AC3 one open callback Task | `createTask` only when the dedup SOQL found no open Task |
| AC4 date change updates the existing Task | `existing.ActivityDate != due` branch (both paths) |
| AC5 unchecked -> Deferred | `wasDesired` branch; on insert it cannot fire (measured in k2b) |
| AC6 no abort of the save | handler catches nothing that would bubble; batched writes |

## K1-K7 (SCRUM-441) -> test

| K | Test | Measurement |
|---|---|---|
| K1 | `SCRUM441RueckrufwunschInsertTest.k1_bulkInsert25_createsOneTaskEach` | 25 Tasks for 25 checked inserts; per-record count asserted == 1; Subject/Priority/Status/ActivityDate/OwnerId asserted byte-identical to the SCRUM-440 shape |
| K2 | `k2_createThenAmend_dedupNotFlag`, `k2b_insertThenUncheck_defersTask` | 1 open Task after insert AND after the amend; date moved; unchecked -> Deferred |
| K3 | SCRUM440RueckrufwunschTest + SCRUM440RueckrufwunschFlsTest run unchanged in the same batch | untouched files; CI `Apex tests independent of the org` + the org test run cover them |
| K4 | `SCRUM441RueckrufwunschInsertFlsTest` | without `SCRUM440_Rueckrufwunsch` both fields invisible, insert with checkbox rejected (exception asserted), measured Task count == 0 |
| K5 | `k5_bulk200_oneQueryPerInvocation` | `Limits.getQueries()` delta measured == 1 for the handler over 200 candidate records; 200 Tasks from one insert batch |
| K6 | shared core (no second implementation) | enforced by the code shape: one `applyTaskDecision`, two thin entries |
| K7 | — | see "Not measured" below |

## Not measured by this implementation (reported, not hidden)

- **K7 as a literal `SaveResult`/dataLoader call**: the 26-Task expectation is measured in
  `k7_oneSaveCreates25AndAmendsOne_26Tasks` with two DML statements inside ONE transaction (25
  created checked + 1 pre-existing record amended in the same save) — the Apex equivalent of a
  mixed Data-Loader save. A literal `SaveResult`/dataLoader call in an Apex test is not in the
  house: `git grep -n -i "dataloader|savepoint|SaveResult" origin/master -- force-app` returned
  18 hits, all of them `Savepoint`/`Database.setSavepoint()` comments and statements
  (`CompanySizeCarryHandler.cls:90 Savepoint carried = Database.setSavepoint();`) — no dataLoader
  Vorbild. The Tester owns that call shape.
- **K3 is restated by running, not re-writing**: SCRUM440RueckrufwunschTest and
  SCRUM440RueckrufwunschFlsTest stay byte-identical (no diff on those paths) and run in the same
  batch, so the batch result is the regression evidence.

## Org facts measured on Test-Org 2026-11-29 (`sf sobject describe -s <Obj> -o Test-Org --json`)

- Opportunity: `Rueckruf_desired__c` boolean `createable=true updateable=true`;
  `Rueckruf_am__c` datetime `createable=true updateable=true`; Opportunity has NO `Owner` field
  (`CreatedById` exists) -> `Task.OwnerId = opp.CreatedById` (kept from SCRUM-440).
  So the field pair CAN be set at insert; what SCRUM-440 lacked was the after-insert event.
- Task: `IsDeleted` and `IsClosed` both exist (booleans, not createable);
  `Status` picklist = Not Started / In Progress / Completed / Waiting on someone else / Deferred
  (no 'Abgebrochen' -> 'Deferred' stays the SCRUM-440 OP-1 default); `Priority` = High / Normal / Low;
  `WhatId` reference (createable), `ActivityDate` date, `OwnerId` reference, `Subject` combobox.
