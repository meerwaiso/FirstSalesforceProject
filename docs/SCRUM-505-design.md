# SCRUM-505 — Stalled Deals: Build Design (Architect, authoritative spec)

Surveyed against `origin/master` @ `f8639df`. Org facts measured in Test-Org on 2026-12-05 via `sf sobject describe` / `sf data query` (commands named inline).

## Goal

Every open Opportunity shows when it entered its current stage and how long it has been there; a deal exceeding the Sales-Ops-maintained limit for its stage is marked stalled (80–100 % = early warning), Won/Lost never is, and one team-scoped report lists the stalled deals longest-waiting first.

## What already exists — reuse, do not rebuild (SCRUM-477, released)

| Artefact | State on master | Use for SCRUM-505 |
|---|---|---|
| `LastStageChangeDate` | standard DateTime field on Opportunity, platform-maintained, re-anchored on ANY StageName change (forward or backward) | the stage clock anchor — AC2 is satisfied by the platform, no trigger logic needed for re-anchoring |
| `Opportunity.Stage_Days_In_Current_Stage__c` | Number(10,0) formula: `IF(OR(ISPICKVAL(StageName,"Closed Won"),ISPICKVAL(StageName,"Closed Lost")), NULL, TODAY() - DATEVALUE(IF(ISBLANK(LastStageChangeDate), CreatedDate, LastStageChangeDate)))`; already a Readonly layout item | the "days in stage" number (AC1) — do NOT create a second day counter; SCRUM-505 marks and lists what 477 measures |
| `reports/Sales/Chancen_Over_30_Tage.report-meta.xml` | deploy-verified report shape (nested `<columns><field>`, `groupingsDown` with `dateGranularity`+`sortOrder`, `INTERVAL_CUSTOM` 2000–2099 timeframe) | XML template for the new report. Do NOT reuse/modify the 477 report itself — its >30 filter is a fixed 477 artefact, 505's list is limit-driven |
| `OpportunityRiskTrigger/Handler/Service/Scheduler` (SCRUM-449) | house pattern family: before-trigger computes with the record (no extra DML, no recursion), `without sharing` service, scheduler holds no logic, explicit `userEditedRecord()` anchor list | the Apex shape for the stall mechanism (below) |
| `SCRUM477_CurrentStageDays_Read` PS + `SCRUM477CurrentStageDaysFlsTest` | house PS/FLS-test shapes | copy the shapes for the two new PS / FLS test |

## Measured org facts (do not re-derive)

- StageName picklist (Test-Org, `sf sobject describe -s Opportunity`): `Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review, Closed Won, Closed Lost` — 8 open + 2 closed.
- **104 open Opportunities, of which 85 have `LastStageChangeDate = null`** (`SELECT COUNT() FROM Opportunity WHERE IsClosed=false AND LastStageChangeDate=null`). → Any visible timestamp field MUST carry the CreatedDate fallback, otherwise AC8 ("every pre-existing open deal has a stage-entry timestamp") fails for 82 % of records.
- Documented scheduler slots in Test-Org (from SCRUM-449's measurement): 02:00 (388), 03:00 (417), 04:00 (449), 06:00 (319/414). Proposal for 505: **05:00** — slots move. **Correction (2026-12-05):** `CronTrigger`/`ScheduledJob` are NOT queryable in this org (four routes tried via Tooling REST and CLI — all "sObject type not supported"), so the slot list stays documentation-based: 02/03/04/06 documented taken → 05:00 free.
- `OpenOpportunityHistory__c` is an account-level monthly snapshot rollup (SCRUM-417), NOT stage history — irrelevant here, named so nobody re-investigates it.

## ADR — build vs customize

1. **Per-stage limits: custom object `Stage_Stall_Limit__c`, NOT Custom Metadata.**
   A CMT edit requires a version increment + activation → does NOT apply immediately → violates AC4 ("applies immediately to all open deals"). CMT editing is also a Setup-style action, while the PO's AC names record verbs (create/edit/delete stage limits). House CMT precedent exists (`SCRUM428_CaseLimitConfig__mdt`) but is rejected for immediacy. Custom object = records Sales Ops maintain through a normal list view / tab, CRUD gated by Permission Set.
2. **Stalled/warning: stored Checkbox fields written by Apex, NOT formula fields via a maintained lookup.**
   A formula could only read a per-stage limit through a lookup Opportunity→limit-record, and that lookup would itself need trigger automation (set on stage change, set on limit-record create for already-open deals, cleared on delete), a backfill, and a platform edge case (cross-object formula behaviour on a deleted lookup record is not proven in this house). The stored-flag design keeps every write inside one service, matches the proven OpportunityRisk/Overdue family, and gives the report a trivial boolean filter. Cost: flags are event-driven + nightly fresh instead of read-time fresh — every event that can change a flag has a trigger (stage change, limit change); only the calendar relies on the nightly job, which is sufficient for a weekly-meeting list.
3. **Apex over Flow** (house rule; logic spans two objects, a clock and immediate propagation → non-trivial). No Flow is created → no apiVersion/naming debt.
4. **Stage-entry timestamp: formula field with CreatedDate fallback, NOT a stored field.**
   85/104 open records have no `LastStageChangeDate` (measured). A stored field would need trigger + backfill to be correct on day one; the formula is correct by construction and mirrors the EXACT anchor of the released 477 day counter — displayed timestamp and day count can never disagree.
5. **The list: Report with `<scope>team</scope>`, not a ListView.**
   ListView has no deployable sort element (house finding, SCRUM-432/449/477). Report scope `team` = "my team's opportunities": manager sees team via role hierarchy, rep without subordinates sees own → satisfies the PO's single-list decision with no discriminator needed. Developer MUST verify `team` is offered for reportType Opportunity via the analytics oracle (below); if it is not offered, stop and escalate to PO — do not silently substitute `organization` (that would leak other teams' deals into the manager view and break the AC).

## Data model (decided before implementation)

### 1. New custom object `Stage_Stall_Limit__c`

`force-app/main/default/objects/Stage_Stall_Limit__c/Stage_Stall_Limit__c.object-meta.xml` — `sharingModel` **ReadWrite** (house config-object pattern: `Followup_Obligation__c`, `SalesRegionAssignment__c`). Label `Stall-Limit je Stage`, plural `Stall-Limits je Stage`. No new tab requirement; Sales Ops reaches it via App Launcher (Lightning placement = org step, see Org-Setup).

Fields (`fields/` dir, house shape — no `.field` marker files ever existed in this repo):

- `StageName__c` — Picklist, **required**, values exactly the 8 OPEN stage values from the measured picklist (no Closed values: closed deals are never evaluated). Rationale for picklist over free text: a typo'd text limit matches nothing and fails silently; a picklist cannot drift into silence. If Sales later adds an Opportunity stage, the limit picklist needs a metadata update — until then that stage is simply "no limit → not evaluated" (graceful, per PO decision).
- `Limit_Days__c` — Number(3,0), **required**.
- Validation rule `Limit_Days_Positive` (on the custom object): `Limit_Days__c > 0`. Custom object only — it cannot redden other tickets' Opportunity test classes (the SCRUM-442 standard-object lesson does not apply here).
- One record per stage: no unique constraint exists for picklists → enforced in Apex (`StageStallLimitTrigger`, before insert/update: another record with the same `StageName__c` → `addError`).

### 2. New Opportunity fields (3)

`force-app/main/default/objects/Opportunity/fields/`:

- `Stage_Entry_Since__c` — **DateTime formula**, label e.g. `Standzeit seit (Zeitpunkt)`:
  ```
  IF(OR(ISPICKVAL(StageName, "Closed Won"), ISPICKVAL(StageName, "Closed Lost")),
     NULL,
     IF(ISBLANK(LastStageChangeDate), CreatedDate, LastStageChangeDate))
  ```
  Closed → NULL (consistent with the released 477 day counter). DateTime formulas take no `<precision>`/`<scale>`/`<length>` (Number-/Text-only elements).
- `Is_Stalled__c` — Checkbox, label e.g. `Stillstand`. True = open AND days > stage limit.
- `Is_Early_Warning__c` — Checkbox, label e.g. `Warnstufe Standzeit`. True = open AND not stalled AND days ≥ 80 % of limit.

### 3. Flag semantics — single source of truth: `OpportunityStallService`

- open = `IsClosed = false` — house Single Source of Truth (SCRUM-416 ADR-3 / SCRUM-449): there is NO `Status` field on Opportunity (measured INVALID_FIELD).
- anchor = `ISBLANK(LastStageChangeDate) ? CreatedDate : LastStageChangeDate` — identical to the released 477 formula.
- days = `TODAY() - DATEVALUE(anchor)` as integer — identical to `Stage_Days_In_Current_Stage__c`; the stored flags and the visible number can never disagree.
- limit = `Limit_Days__c` of the `Stage_Stall_Limit__c` record whose `StageName__c` equals the current StageName. **No record → both flags false** (PO decision: a stage without a limit is not evaluated, no implicit default).
- `stalled = days > limit` (strictly over — "exceeding"; a deal AT the limit is not yet stalled).
- `warning = !stalled && days * 5 >= limit * 4` — integer form of days ≥ 0.8·limit (no float rounding questions). Boundary: days == limit → warning (100 %), not stalled. days < 80 % → neither.
- closed → both false, always (AC3).

## Apex components (house OpportunityRisk family shape)

All under `force-app/main/default/classes/`:

1. **`OpportunityStallService`** — `public without sharing` (scheduler/limit-trigger path must see every record org-wide; house rationale from SCRUM-449).
   - `computeFlags` — pure evaluation over records in hand, 0 SOQL in loops.
   - `recomputeAll()` — 2 SOQL total (all open Opportunities + all limit records, ≤ 10 rows) + chunked DML (house `DML_CHUNK_SIZE = 2000`). Measured volume: 104 open records — trivial.
   - `recomputeForStage(String stageName)` — 1 selective SOQL (open deals of that stage) + recompute; called by the limit trigger (AC4 immediacy) and by delete.
2. **`OpportunityStallTrigger`** on Opportunity — `before update` ONLY:
   - `StageName` changed (forward OR backward) → set `Is_Stalled__c = false`, `Is_Early_Warning__c = false` on the new record. The platform re-anchors `LastStageChangeDate` itself; days restart at 0 → flags false. This is the whole trigger: no extra DML, no recursion (SCRUM-449 before-trigger rationale).
   - No `before insert` logic: a fresh record has `CreatedDate = now` → days = 0 → flags false by definition. Document this in the class header so the reviewer does not read the missing branch as an oversight.
   - Won/Lost transition IS a StageName change → flags reset → AC3 covered by the same branch.
3. **`StageStallLimitTrigger`** on `Stage_Stall_Limit__c`:
   - `before insert, before update` — one-record-per-stage guard (see data model).
   - `after insert, after update, after delete` — collect touched stages (update where the stage value changed must recompute BOTH old and new stage) → `OpportunityStallService.recomputeForStage(...)` per stage. This is what makes a limit edit/delete apply immediately to all open deals in that stage (AC4). The recompute DML touches Opportunities, not limit records → no recursion into this trigger.
4. **`OpportunityStallBatch`** — `Database.Batchable<SObject>`: start = open Opportunities query, execute = chunked recompute via the service. Two uses: (a) the ONE-TIME backfill after deploy (AC8 "evaluated immediately / marked without manual action"), (b) manual re-run tool. The scheduler does NOT use the batch (house rule: scheduler starts the service, holds no logic).
5. **`OpportunityStallScheduler`** — `global ... implements Schedulable`, nightly `recomputeAll()`. CRON proposal `0 0 5 * * ?` (slots 02/03/04/06 documented as taken — verify at implementation time). **Scheduled Jobs are runtime objects: the deploy does not create the job** — `System.schedule(...)` is an org step (Org-Setup S4). Without it the code ships but never runs.

Cross-ticket interaction (measured, not assumed): SCRUM-449's `userEditedRecord()` compares an EXPLICIT typed field list; the two new Opportunity checkboxes are not members → stall-mechanism writes cannot move the `Last_User_Change__c` anchor. A regression test is still REQUIRED (see test plan) because that contract was broken once before by a nightly job (SCRUM-319/449 finding).

## Permission Sets (CRUD/FLS — never Profile edits)

`force-app/main/default/permissionsets/`:

1. **`SCRUM505_StalledDeals_Read`** (shape = `SCRUM477_CurrentStageDays_Read`):
   ```xml
   <fieldPermissions>
       <editable>false</editable>
       <field>Opportunity.Stage_Entry_Since__c</field>
       <readable>true</readable>
   </fieldPermissions>
   <!-- same for Opportunity.Is_Stalled__c and Opportunity.Is_Early_Warning__c -->
   ```
   Read for every user who can read Opportunity, editable by system/automation only (PO CRUD note). **Correction (review, 2026-12-05):** the original claim "Apex writes bypass FLS by default — house-proven (SCRUM-436 probe)" is DISPROVED: trigger/service DML runs in USER mode (house 459, measured; re-measured during this implementation — "No such column Is_Stalled__c" for a user holding only the Limit-PS). Hence the third Permission Set `SCRUM505_StalledDeals_Write` (item 3 below) carries the edit grant for the nightly-scheduler user and Sales-Ops users; never for UI edits. No `objectPermissions` entry needed (Opportunity CRUD already exists; 477 shipped the same way).
2. **`SCRUM505_StageStallLimit`** (Sales Ops):
   - `objectPermissions` on `Stage_Stall_Limit__c`: create/read/edit/delete = true. No viewAll/editAll (ReadWrite OWD covers cross-record access).
   - `fieldPermissions` on `StageName__c` and `Limit_Days__c`: **NOT deployable** — the platform rejects FLS entries on required fields (measured 2026-12-05: "You cannot deploy to a required field"). Both fields are required → readable/editable through the object CRUD; `scripts/fls-gate.py` exempts required fields from its check (`is_fls_settable`, house 417/451). The shipped solution (objectPermissions only) is correct.
   - Regular reps: no access to the object (no grant anywhere) → AC9 negative test passes by absence.
3. **`SCRUM505_StalledDeals_Write`** (added during implementation, review correction): edit + read on `Is_Stalled__c` / `Is_Early_Warning__c`. House 459 measured: trigger/service DML runs in user mode → every user whose transaction writes the flags needs the edit grant: the nightly-scheduler user and Sales-Ops users (the limit trigger recomputes in THEIR context). Never granted to regular reps — the flags stay system-computed and hand-editing stays read-only. The formula field is deliberately absent (house 449).

Assignment is half the work (house rule, six tickets shipped unassigned PS): Test-Org — Developer assigns Read-PS to the CLI target user + the human test account, and the Sales-Ops-PS to a test Sales-Ops user, then reads one field back through a real session. Prod — org step at release (DevOps): Read-PS to all users who can read Opportunity, Sales-Ops-PS to the Sales Ops users. Named in Org-Setup-Schritte S1/S5 with SOQL read-back.

## Layout (AC1: timestamp + days visible on the record)

Delta to the EXISTING `force-app/main/default/layouts/Opportunity-Opportunity Layout.layout-meta.xml` — master version + three `<layoutItem>`s, never an org-retrieved copy (Test-Org-only fields redden the Prod Drift Gate; house finding 468/469):

```xml
<layoutItems>
    <behavior>Readonly</behavior>
    <field>Stage_Entry_Since__c</field>
</layoutItems>
<!-- + Is_Stalled__c, Is_Early_Warning__c, same Readonly shape -->
```

`Stage_Days_In_Current_Stage__c` is already on the layout (477, line ~83 of the master file) — AC1's "days spent there" needs no new item. House section: the 477/414 Readonly block next to `Is_Overdue__c`.
Lightning record-page placement is an Org step (App Builder) — FLS makes the fields available, placement is org-side (house finding from 477). Non-blocking; PO decides whether Lightning placement is wanted (Org-Setup S5).

## The list (AC7) — new Report, shape frozen to the 477 template

`force-app/main/default/reports/Sales/Chancen_Stilllegend.report-meta.xml` (name/label the Developer may refine; the SHAPE is fixed):

- `reportType` Opportunity, `format` Summary, `showDetails` true.
- **`<scope>team</scope>`** — manager sees team via role hierarchy, rep sees own (PO single-list decision). Verify against the oracle FIRST: `sf api request rest /services/data/v62.0/analytics/reportTypes/Opportunity` → `scopeInfo`. If `team` is not offered: escalate to PO, do not substitute `organization`.
- filter criteriaItems:
  - `Opportunity.Is_Stalled__c` — operator `equals`, value `True` (boolean criteria shape: verify against the org oracle/deploy validate; the 477 report proves the numeric `greaterThan` shape, not the boolean one).
  - `STAGE_NAME` `notEqual` `Closed Won,Closed Lost` — belt-and-braces for AC3 (the flag is already false when closed; the filter makes the report correct even if a flag were ever stale).
- `groupingsDown`: `Opportunity.Stage_Days_In_Current_Stage__c`, `sortOrder` Desc, with `dateGranularity` Day — the 477-proven mechanism; the day count is the GROUP LABEL, not a detail column (the org rejects the same field in both lists — 477 comment in the report file). "Longest waiting first" = AC8 sort.
- `timeFrameFilter`: `CREATED_DATE`, `INTERVAL_CUSTOM`, 2000-01-01 … 2099-12-31 (477-proven; `CLOSE_DATE` silently drops open deals — measured in 449's oracle run).
- columns: `OPPORTUNITY_NAME`, `FULL_NAME` (owner), `STAGE_NAME`, `AMOUNT` — all four verified tokens from 477's deployed report. Optional 5th column `Opportunity.Stage_Entry_Since__c` — custom-field column token shape must come from the oracle `detailColumnInfo` AFTER the field is deployed to Test-Org; if the oracle does not list it, ship the four verified columns (AC7 does not fix a column set; sorting and filtering do).
- Deploy order inside one commit/PR: object+fields → PS → triggers/classes → layout → report (a report referencing a not-yet-deployed field fails validation). CI Prod-Drift-Gate uploads the WHOLE branch source, so fields+report validate together against Prod — this ticket's own new objects do not redden the gate (house finding 483).

## Sharing model

No impact on existing sharing: no OWD change, no sharing rule, no role-hierarchy change (PO note). The report inherits standard Opportunity sharing; scope `team` additionally walks the role hierarchy — both standard platform behaviour. The NEW limit object is created with ReadWrite OWD (house config pattern) and is invisible to everyone without the PS grant. Data classification: internal process data, no PII → no field-category/object-sharing entry owed.

## Governor limits

- Limit read: 1 SOQL per trigger invocation (all limit records, ≤ 10 rows), never inside a loop.
- `OpportunityStallTrigger`: in-memory field sets only, 0 SOQL, 0 DML (before-update pattern).
- `recomputeAll()`: 2 SOQL + chunked DML (2000/chunk) over 104 measured open records; nightly.
- `recomputeForStage()`: 1 selective SOQL + chunked DML, only on limit-record writes.
- Bulk import of 200 Opportunities with stage changes: trigger does 0 SOQL; the 449/319 mechanisms' own SOQLs are unchanged.
- No new DBIndex candidate (flags are computed values; volume is tiny).

## Test plan (technical AC — artefact per PO criterion)

| PO AC | Artefact | Test vehicle |
|---|---|---|
| AC1 timestamp + days visible | Layout items (3 new Readonly + 477's existing day counter) | E2E (record home); days value via Apex on the formula |
| AC2 clock restarts on any stage change | `LastStageChangeDate` platform anchor + `OpportunityStallTrigger` reset | Apex: set StageName forward AND backward, re-read anchor + flags (house warning: `LastStageChangeDate`/`CreatedDate` cannot be backdated via UI → Apex-constructed, 477 finding) |
| AC3 Won/Lost never stalled, never listed | trigger reset branch + formula NULL branch + report filter | Apex (close → flags false) + E2E on the report |
| AC4 limit change applies immediately | `StageStallLimitTrigger` after-branch → `recomputeForStage` | Apex: create/edit/delete a limit record, assert open deals of that stage recomputed in the same transaction chain |
| AC5 stalled over limit / not below | service rules `days > limit` | Apex incl. boundaries: days == limit → warning NOT stalled; days == 80 % → warning; days just below → neither |
| AC6 warning at 80–100 %, owner sees it | `Is_Early_Warning__c` + layout item | Apex (flags) + E2E (visibility on record) |
| AC7 list: open+stalled+viewer-visible, team scope | Report shape frozen above | E2E on the report (Playwright, frontdoor session per house rule); scope proof = oracle `scopeInfo` + E2E as manager AND as rep |
| AC8 pre-existing deals evaluated from day one | `Stage_Entry_Since__c` formula fallback + one-time `OpportunityStallBatch` run | Apex: an open deal with old CreatedDate and no LastStageChangeDate + a limit → batch marks it stalled; Org-Setup S3 read-back in Test-Org |
| AC9 no Sales-Ops-PS → no limit CUD | PS objectPermissions + absence for reps | Apex `System.runAs()` restricted user: assert object inaccessible, DML throws; shape = `SCRUM477CurrentStageDaysFlsTest`. Negative-access test is MANDATORY before Done (house rule) |

Required test classes (PR gate — deploy with `--test-level RunSpecifiedTests --tests <the new classes>`; scoped green does not reproduce the smoke gate, 6–7 pre-existing failures are known and one ticket cannot buy green smoke):

- `SCRUM505_StalledDealsTest` — all behavioural rows above + bulk 200-record SOQL-count sanity + **regression: after a stall-mechanism write, SCRUM-449's `Last_User_Change__c` anchor did not move** (the 319/449 contract broke once before; cheap to guard).
- `SCRUM505_StalledDealsFlsTest` — FLS rows: Read-PS user reads flags, cannot edit; no-PS user cannot touch the limit object (AC9); limit-PS user has full CUD on limits.

E2E (Tester-Agent): report E2E spec in the house shape (`SCRUM-378_lead-nachfassliste.spec.ts` lineage; `networkidle` forbidden on Lightning pages; locators probed, frontdoor session). Age-based ACs are Apex-constructed — the Tester must not try to backdate through the UI (house finding, cannot fail → proves nothing).

## Org-Setup-Schritte (preconditions with mandatory read-backs — never CI-gated Apex asserts)

| # | Where | Step | Read-back (evidence for handoff/release comment) |
|---|---|---|---|
| S1 | Test-Org (Developer) | Assign `SCRUM505_StalledDeals_Read` to CLI target user + human test account; assign `SCRUM505_StageStallLimit` to a test Sales-Ops user | `PermissionSetAssignment` SOQL + one field read back through a real session |
| S2 | Test-Org (Tester) | Sales-Ops test user creates the initial limit records through the UI (this IS the AC9 positive path; no seeding by the design — PO: no implicit defaults) | record count per stage |
| S3 | Test-Org (Developer) | Run the backfill ONCE after deploy: `Database.executeBatch(new OpportunityStallBatch());` | SOQL: `Is_Stalled__c=true` count == independently computed expectation (open deals with days > limit) |
| S4 | Test-Org (Developer) | `System.schedule('SCRUM-505 Stall Monitor', '0 0 5 * * ?', new OpportunityStallScheduler());` | Evidence chain instead of a Tooling row (CronTrigger/ScheduledJob not queryable in this org, measured 2026-12-05): `System.schedule` completed without exception + scheduler body proven by an anonymous run + **AsyncApexJob row for `OpportunityStallScheduler` after the first 05:00 fire** |
| S5 | Prod (DevOps, release) | Same as S1/S3/S4 in Prod + assign Read-PS to ALL users who can read Opportunity + Sales-Ops-PS to Sales Ops users + optional Lightning record-page placement (App Builder) if PO wants it | same read-backs in Prod, quoted in the release comment |

## Open decisions / notes (non-blocking for implementation)

- [ ] Report final name + label (Developer, house naming).
- [ ] `scope=team` availability for reportType Opportunity — oracle check is a Developer step; escalate to PO if absent (ADR-5).
- [ ] Lightning record-page placement — PO decision, org step S5; Classic (repo) covers the AC either way.
- [ ] Whether the 477 report (`Chancen_Over_30_Tage`, fixed >30) should later be retired in favour of this limit-driven list — PO call, out of scope here. Both may coexist; they answer different questions.
- [ ] Limit-record picklist drift if Sales adds an Opportunity stage (graceful: stage without limit = not evaluated, per PO decision).

## Handoff checklist (mandatory pre-handoff)

- Data model documented: yes (object + 3 fields + semantics).
- Permission Set / FLS design documented: yes (3 PS — Read-FLS for everyone, Sales-Ops object-CRUD only [required fields cannot carry FLS entries], Write-PS for automation users; assignment steps).
- Sharing model impact: documented — none on existing objects; new object ReadWrite + PS-gated.
- Governor-limit risks: documented (SOQL counts above).
- Flow apiVersion / naming: N/A — no Flow (ADR-3).
