# SCRUM-487 — notizen (architect-agent, 2026-11-29)

Read this first after any compaction. Every value below was read back by the named command on 2026-11-29; nothing here is assumed.

## Org reads (Test-Org, alias `Test-Org`, user `devops-agent@cline.test`)

- Lead postal-code field is **`PostalCode`** `String(20)`; `AddressZipCode` does not exist on Lead — `sf sobject describe -o Test-Org -s Lead --json` (68 fields; JSON nests under `result.fields`).
- `sf sobject describe` flags are **`-o/-s`**, not `--object`; `--json-only` is not a flag.
- Leads total **71**; with PostalCode **2** (`27215`, `32306`), blank **69**; open = 49 `Open - Not Contacted` + 13 `Working - Contacted`; closed 5+4.
- Open leads per owner: Meerwais Osmani **17**, devops-agent **45**. `Last_Attempt_Date__c` populated on **4** of 71. `LeadSource`: Web 8, Purchased List 7, Email 7, Phone Inquiry 4, Partner Referral 4, blank 41.
- SOQL owner field = **`OwnerId`**; `Owner` → `No such column 'Owner' on entity 'Lead'`.
- Aggregate `GROUPBY` / `GROUP ON` / `COUNT(...)` **all rejected on Lead** (5 syntaxes). Capacity count must be `SELECT Id, OwnerId FROM Lead WHERE Status IN ('Open - Not Contacted','Working - Contacted') AND OwnerId IN :ids` → **62 rows** today; count in Apex.
- `User`: **8 rows, all `IsActive=true`, `ManagerId` NULL on all 8** (SCRUM-483 F7 still true). Only 2 real sales users → AC6's 3-colleague region needs a created User + roster rows.
- `DiscountApprovalManager__c`: **2 rows in Test-Org**, **0 in Prod-Org** (SCRUM-486).
- **`Absence__c` exists in Test-Org** (SCRUM-457): `Absent_User__c`, `Deputy__c` Lookup→User, `Start__c`/`End__c` `Date`; **2 rows** (Meerwais 2026-10-31…2026-11-20; Automated Process 2026-11-02…2026-11-12) — neither covers 2026-11-29.
- `Absence__c` **not in Prod-Org** (`sObject type 'Absence__c' is not supported`) and **not on `origin/master`**; SCRUM-457 sits „Erledigt“, Unassigned, updated 2026-11-21.
- PSs `SCRUM457_AbsenceRead` / `_Write` / `_Absence_Teamleitung` assigned to devops-agent **and** Meerwais (`SELECT Id, Assignee.Name, PermissionSet.Name FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM457%'` — the join field is `PermissionSet.Name`; `PermissionSetName` does not exist).
- `scripts/fls-check.sh Absence__c Start__c Test-Org` → exists, granted by those 3 PSs, assigned to 2 users.
- `SalesHandoverFallback__c` (SCRUM-483, released): **0 rows**.
- `origin/master` head at survey time: **075667d72bccfdad6d9c9de4b7f4dbd481b5c9ab**.

## Commands that behaved differently than expected

- `sf data query` aggregate syntax: see above (Lead rejects GROUPBY). Do not retry syntaxes.
- `PermissionSetName` / `CustomField.Name` are not queryable column names; use `PermissionSet.Name` / Tooling-API `FieldDefinition` with `EntityDefinition.QualifiedApiName`.
- `ScheduledJob` is **not queryable** (`INVALID_TYPE` plain and `--use-tooling-api`) — read-back for the nightly rule goes via `AsyncApexJob` and `CronTrigger` rows (house SCRUM-449).
- `scripts/` exists on this checkout (`fls-check.sh`, `fls-gate.py`, `apex-probe.sh`); `manifest/` directory is empty in the SCRUM-424 checkout.
- `git worktree add` refused on a non-empty path → the design doc was written to scratch, then copied into the worktree.

## Dependencies found (not cleanup)

1. SCRUM-486: roster table 0 rows in Prod → region rule has no input.
2. SCRUM-457: `Absence__c` lives only in Test-Org → AC7/AC8 not demonstrable in Prod; Prod-Org Drift Gate reddens when our tests touch it.

## Developer notizen (2026-11-29, measured on Test-Org)

- `sf data query` needs the query behind `--query`; a bare positional query is
  rejected (`Unexpected argument`). JSON shape of `sf data query --json` is
  `result.records[]` — NOT `result.body.records` (that shape belongs to
  `sf api request rest`).
- `FieldDefinition` requires a filter on a reified column:
  `WHERE EntityDefinitionId = 'Lead'` (+ `DeveloperName`, whose value never
  carries `__c`; `QualifiedApiName` is the full API name e.g. `Rep__c`).
- Verified before deploying: Lead has NO `Owner*`/`Takeover*` field (only
  standard `OwnerId`); `DiscountApprovalManager__c` has only `Rep__c`/`Manager__c`;
  `SalesRegionAssignment__c`, `SalesLeadFallback__c`, `SalesPublicHoliday__c`
  → `sf sobject describe` NOT_FOUND. `Absence__c` fields:
  `Absent_User__c`, `Deputy__c`, `Start__c`, `End__c`.
- Apex: `Lead l = ...; l.Owner__c` does not compile ("Variable does not exist:
  Owner__c") — the record owner is the standard field `OwnerId`.
- Validation-rule formulas use the FULL field API name (house
  `Wartungsvertrag_Start__c`, `Last_Attempt_Date__c`); the design's prose
  `Absence_Start__c` is not merge-field syntax → `Start__c`/`End__c` on
  Absence__c, `Region_Name__c` on SalesRegionAssignment__c.
- Blast radius of `Absence_Dates_Ordered`: `git grep Absence__c origin/master
  -- force-app/main/default/classes` → 0 test classes. The rule is safe to ship.
- House meta shapes: Apex class/trigger meta = `apiVersion 62.0` + `status
  Active`; manifests `version 67.0`; PS has NO `User` objectPermissions entry.
- `deploy start` accepts `--test-level NoTestRun`; `deploy validate` does NOT
  (only the four test levels) → the required dry run is
  `deploy start --dry-run --test-level NoTestRun -x <manifest>`.
- TOOL TRAP: `write_file`/`read_file` with a RELATIVE path resolve to the
  session cwd (the shared checkout), not the worktree — six meta files landed
  in the wrong tree. Absolute paths only in a worktree session.

### Deploy measurements (phase 1, Test-Org)
- `DeployFieldType` enum value is `DateTime`, not `Datetime` (18 house files vs my 1).
- A new CMOM object needs its fields in the SAME manifest member list, and its
  ListView too — `CustomTab` is NOT a deployable member type here; the house
  ships `objects/<Obj>/listViews/<Name>.listView-meta.xml` instead.
- ListView `<columns>` cannot reference the name field: `Could not resolve
  list view column: Name`. Only the object's own `__c` fields resolve (house
  `My_Handovers` has none of them missing) — so the region ListViews carry
  their own fields only.
- `sf data query --use-tooling-api` cannot see `ApexTestQueue` by that name;
  the queue object is not queryable this way. Budget evidence stays with the
  deploy report (house skill `salesforce-deploy-diagnostics`).



## Befunde 29.11. after the second gate run (apex-gate-487b)

- `AbsenceSyncHandler.syncFor:71` raises `System.QueryException: Variable does not exist: tmpVar1`
  for an Absence__c insert from a test class. Owner: SCRUM-457's handler, live on Absence__c
  (exactly 1 trigger). Reproduced in stage 1 (check-only, branch code) and stage 3 (deployed,
  runtime). `System.runAs(new User(Id = UserInfo.getUserId()))` around the insert does NOT avoid
  it (deployed in commit 58a42a8, stage 3 still threw). Consequence: AC7/AC8 are not demonstrable
  with an Apex fixture while that handler is broken.
- Apex INSERT does not carry an OwnerId: the platform sets the creating user. A lead owned by
  another colleague is reachable only via UPDATE after the insert - which fires markHandMove
  (AC13) and keeps it out of the distribution. This was the cause of ac09's red.
- Coverage: `new <Scheduler>().execute(null)` (house SalesDepartureHandoverTest line 367) is how
  a test reaches a Schedulable; the CronTrigger calls it the same way. Without such a call the
  Prod 75 % rule reddens the class at 0 %.
- Stage 2 compares the branch's Apex bodies against Test-Org: a class edited after the deploy
  makes the gate STALE. Deploy the class before the next gate run, never during one.


## Befunde 29.11. nach Gate run 4 (SCRUM-488 blocker closed)

- A **test class's SOQL does not see the org's standing records.** `SELECT Id, OwnerId
  FROM Account LIMIT 1` returned 0 rows inside a test class; the identical query from
  anonymous Apex in the same org one minute later returned 310 Accounts over 8 active Users.
  A test class sees the records its own run created - which is why every SCRUM-487 fixture
  builds its Leads and roster rows instead of reading the org's.
- SCRUM-488 root cause: `syncFor` bound Id **Sets** (`IN :touchedUsers` etc.). The compiler
  rewrites a bound collection into a `tmpVarN` slot that a test class never emits for a Set
  -> `Variable does not exist: tmpVar1`. Anonymous Apex takes the other path, which is why
  the Architect's probes did not throw and why `runAs` changed nothing. Fix = List copies of
  every bind, on branch fix/SCRUM-488-absence-sync-query (PR #211), deployed to Test-Org.
- `git push` did not land silently once: `gh pr create` then failed with "Head ref must be a
  branch" and `git ls-remote origin <branch>` printed nothing. Push with `-u origin <branch>`
  and verify the head against `ls-remote` before opening a PR.
- A `deploy start --test-level RunSpecifiedTests` run writes no `ApexTestQueueItem` row
  (0 rows in the Tooling view after such a run), so that view does not carry its verdict;
  the CLI's own Test Results Summary is the record there.
- SCRUM-488 gate 8 (29.11, measured): the split fixtures (Absence seeding in its own test method) STILL throw tmpVar1 at AbsenceSyncHandler.syncFor:77 on the trigger path; the reading methods then fail NullPointerException because the seed transaction rolled back (statics hold Users with uncommitted Ids). Split reverted, branch content identical to c6ba3bd.
- SCRUM-488 probes 9/10 (measured): AbsenceSyncHandler.syncFor called DIRECTLY with a Set<Id> — inside System.runAs AND in System context — NO throw. So the throw is not the bind and not the caller mode; it appears only on the trigger-driven save in a transaction that also did custom-object (config) DML. Proof class now 10/10 Pass on head 0bfc476.

## CUT 2026-11-29 — region distribution only (rebase of PR #210)

- Branch `feature/SCRUM-487-lead-owner-distribution` rebased onto `origin/master`
  (1bd5157); the merge commit aa2f5ca ("Merge remote-tracking branch 'origin/master'
  into HEAD") is dropped by the rebase — 30 own commits replayed, no conflicts.
- Removed from the PR: `Absence__c/validationRules/Absence_Dates_Ordered`,
  `DiscountApprovalManager__c.Open_Lead_Limit__c`, `Lead.Takeover_Count__c`,
  `SalesPublicHoliday__c` (+3 fields +ListView), `LeadOwnerTakeoverBatch`,
  `LeadOwnerTakeoverScheduler`, `scripts/apex/scr487-schedule.apex`,
  `manifest/scr487-phase3c-classes-sweep.xml`. Lead layout item `Takeover_Count__c`
  removed; the 4 Permission Sets no longer name any of those fields/objects/classes.
- Kept: 3 config objects minus the holiday object, 5 Lead trace fields, 2 roster
  fields, 1 validation rule, Lead layout section, Config/Service/Handler trimmed,
  trigger unchanged in shape, 3 test classes for AC1-AC6, AC10, AC13, AC14, AC17.
- AC10 fixture changed: region nobody can take = `LEER_REGION`/prefix '77' with a
  region row and NO roster row (before: three absences). Absence/capacity reasons
  are gone from `Owner_Distribution__c`: values here = Region, Ohne_Postalcode,
  Region_Ohne_Eligible, Hand, Config_Zugang.
- `mkRegion` now stores an Id only for REGION_NAME/OTHER_REGION, a third region
  (LEER) no longer overwrites `regionSId` (would have broken AC5's second region).
- Org state measured in Test-Org 2026-11-29 (fls-check.sh): `Lead.Owner_Distribution__c`
  exists (Picklist), granted by SCRUM487_Lead_Trace_Read (read) + SCRUM487_Trace_System
  (read+write); assigned to devops-agent@cline.test only (Trace_Read) and to
  meerwais.osmani@resourceful-bear-6f1u4j.com + devops-agent@cline.test (Trace_System).
  `SalesRegionAssignment__c` and `SalesPublicHoliday__c` exist with 0 rows — the full
  version of this ticket had already been deployed before the cut.

## Rework 2026-11-30 — Architect rejection comment 23989 (PS assignment)

- Measured before the fix: `scripts/fls-gate.py --base origin/master --org Test-Org` exited red
  with 5 findings (Region__c, Rotation_Seq__c on DiscountApprovalManager__c; Fallback_User__c;
  Postal_Areas__c, Region_Name__c) — all granted by SCRUM487_Config_Set/Config_Read, which
  reached only devops-agent@cline.test. The gate's REQUIRED_ASSIGNEES are the display names
  "Meerwais Osmani" and "devops-agent" (scripts/fls-gate.py, top of file).
- Fixed with `sf org assign permset -n SCRUM487_Config_Read -n SCRUM487_Config_Set
  -o Test-Org -b meerwais.osmani@resourceful-bear-6f1u4j.com -b devops-agent@cline.test`:
  2 successes (human account), 2 Duplicate failures (CLI user already had both) -> expected.
- After: FLS-Gate green, 10 changed fields ok.
- `userAssignments` does NOT exist as deployable metadata: grep -c userAssignments in
  /usr/lib/node_modules/@salesforce/cli/node_modules/@salesforce/source-deploy-retrieve/lib/src/registry/metadataRegistry.json
  returned 0, and no house Permission Set uses it (git grep -l userAssignments origin/master -- force-app:
  no hits). So the assignment cannot be carried in a manifest; it is an org action. The two
  phase-4 manifests now name that command in an XML comment so nobody re-deploys and re-forgets it.
- Test classes already satisfied the Architect's pattern before this rework (measured, not assumed):
  SCRUM487OwnerDistributionTest assigns its own PermissionSetAssignment (lines 79-94) and does all
  config DML inside System.runAs(reps[0]) (line 148-156); SCRUM487OwnerDistributionFlsTest reads
  WITH USER_MODE (line 220) and assigns PSs per fixture user (86-93). Vorbild SCRUM424FirstResponseFlsTest
  matches. Nothing had to be rewritten — CI simply never reached the test run.
- Fixture run at head 952d922 (single class, RunSpecifiedTests): 10 Pass / 1 Fail — ac15 only: the org stores DateTime at minute granularity, a value written now lands on the start of the minute, so a window that starts at saveStart is false. Window in ac15 now saveStart-1min .. saveEnd+1min.
