# SCRUM-488 — AbsenceSyncHandler: `IN :Set` breaks in a test class

**Repro (measured, Test-Org, gate run 2 and 3 of SCRUM-487):**

```
CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY, AbsenceSyncTrigger: execution of AfterInsert
  System.QueryException: Variable does not exist: tmpVar1
  AbsenceSyncHandler.syncFor : line 71
```

raised by `ac07_absent_colleague`, `ac08_absence_ende_gestern`, `ac10_region_ohne_eligible`
in stage 1 (branch code, check-only) and stage 3 (deployed code).

**Cause, one statement:** `syncFor` bound five `Id` collections with `IN :someSet`. The
compiler rewrites a bound collection into a `tmpVarN` slot; inside a test class that
slot is not emitted for a `Set`, so the query reads a variable that does not exist.
Anonymous Apex takes the other code path, which is why `insert a;` and `update row;`
from `sf apex run` never throw. `System.runAs` does not change the code path, so
wrapping the insert did not help.

**Fix:** every bind in `syncFor` becomes a `List<Id>` copy of the same Ids
(`touchedList`, `managersList`, `deputyList`), built immediately before the query
they belong to — after the Set is last mutated, so no list is stale:

| query | before | after |
|---|---|---|
| Q1 `Deputy__c IN :touchedUsers` | Set param | `touchedList` |
| Q2 `Absent_User__c IN :managers` | Set | `managersList` |
| Q3 `Absent_User__c IN :deputyIds` | Set | `deputyList` |
| Q4 `User WHERE Id IN :deputyIds` | Set | `deputyList` |
| Q5 `OwnerId IN :managers` | Set | `managersList` |

Semantics unchanged: `IN` over an unordered Id set.

**Proof class:** `SCRUM488AbsenceFixtureTest` — inserts a fresh `Absence__c` in a test
method (the statement that used to throw), then reads the manager's `Account` for the
absence window. The window is written by Q5, so a pass means all five binds resolved.
The row is deleted at the end: `Absence__c` stays at 2 rows.

**Org caveat, not papered over:** `Absence__c` and its trigger exist in Test-Org only —
SCRUM-457 sits Erledigt and was never released, so `Prod-Org` has neither the object
nor these classes. Merging this branch to `master` puts code into the repo that
`Prod-Org` does not have, which is what the Prod Drift Gate reddens on. Release of
SCRUM-457's object is a decision for PO / DevOps, not something I change here.
