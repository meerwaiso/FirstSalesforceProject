# SCRUM-506 — Decision Maker auf hochpreisigen Deals: Build Design (Architect, authoritative spec)

Surveyed against `origin/master` @ `2a04ab0`. Org facts measured in Test-Org on 2026-12-05 via `sf sobject describe -s …` / `sf data query` (commands named inline). House pattern: SCRUM-505 (Stalled Deals, released to Prod 2026-12-05) — reuse its shapes, do not rebuild them.

## Goal

Every open Opportunity shows whether a decision maker is recorded and who it is; at/above a Sales-Ops-configurable amount, a deal cannot move into a late open stage (from a configurable start stage, default Negotiation/Review) without one — with a clear German message; removal marks the deal without stage pushback; a team-scoped report lists the manager's above-threshold open deals without a decision maker, largest first; Won/Lost are never gated and never marked.

## Resolved open questions (PO comment 24316 — answered against the org)

**Q1: How is a decision maker identified in the existing contact/role model?**
`OpportunityContactRole.Role` already carries the active picklist value **`Decision Maker`** (measured 2026-12-05, `sf sobject describe -s OpportunityContactRole`; full active list: Business User, Decision Maker, Economic Buyer, Economic Decision Maker, Evaluator, Executive Sponsor, Influencer, Technical Buyer, Other). The designation mechanism therefore **exists — no new designation is introduced**. The rep records a decision maker through the normal flow: link the Contact to the Opportunity (OCR related list) with Role = Decision Maker. The PO's own note already points here: „The decision maker comes from Contact and the existing contact/role mechanism."

**Q2: Does „recorded" mean one flagged contact or a single designated one?**
**At least one.** Rationale: (a) the OCR model natively holds many role-tagged contacts per deal, and the user's requirement is plural („which contacts are involved and in which role"); (b) a single designated contact would need a NEW mechanism — `IsPrimary` on OCR is a separate standard concept (primary contact ≠ decision maker) and must not be conflated with it; (c) AC1's „who it is" is answered by listing ALL decision-maker contact names, sorted, in a maintained text field.
Scope note: `Economic Decision Maker` is a SECOND, distinct picklist value. The rule keys on the literal value `Decision Maker` only. If Sales wants Economic Decision Maker counted too, that is a one-line change (the role set lives in ONE service constant) — PO call, non-blocking.

## Measured org facts (do not re-derive)

- OCR data today: **exactly 1 record**, Role=`Customer` (a value not even in the active picklist — legacy). **0 OCRs with Role='Decision Maker'.**
- **104 open Opportunities** (`SELECT COUNT() FROM Opportunity WHERE IsClosed=false`).
- StageName picklist order (describe = process order): Prospecting(0), Qualification(1), Needs Analysis(2), Value Proposition(3), Id. Decision Makers(4), Perception Analysis(5), Proposal/Price Quote(6), **Negotiation/Review(7)**, Closed Won(8), Closed Lost(9). The gate's „at/above the start stage" is an index comparison in THIS order, Closed values excluded.
- `Opportunity.Amount`: precision=18, scale=2 (measured) → the threshold field is Currency(18,2) so the comparison is scale-identical.
- Test-Org has only standard profiles (no rep/manager/ops profiles) → user groups are discriminated by Permission Set grants alone (house 457).
- 505's released artefacts are the proven shapes: report with `scope=team` on reportType Opportunity, boolean filter `<value>1</value>`, groupingsDown, CREATED_DATE timeframe; config object with AutoNumber + ReadWrite; before-trigger in-memory flag writes without any Write-PS; required custom fields cannot carry fieldPermissions entries.

## ADR — build vs customize

1. **Config: custom object `Decision_Maker_Rule__c`, NOT Custom Metadata / Custom Settings.** Identical reasoning to 505 ADR-1 (released): CMT edits need a version increment + activation → do not apply immediately → violate AC5; CMT/Custom-Settings edits are Setup actions, while the PO names record verbs and Sales-Ops self-service („without asking IT"). A custom object record Sales Ops maintains through a list view, CRUD gated by a Permission Set, applies the moment it is saved.
2. **Decision-maker designation: reuse OCR Role=`Decision Maker` (see Q1).** No new object, no new flag on OCR, no lookup on Opportunity. Two sources of truth would emerge the moment a parallel mechanism exists; the org has zero DM OCRs today, so there is no existing data to migrate — the backfill computes the flags from the (empty) OCR reality and is correct by construction.
3. **Enforcement: Apex before-trigger `addError`, NOT a Validation Rule and NOT a Flow.** (a) A VR cannot read the config object (no SOQL in VRs) — the threshold and start stage are record data; mirroring them onto every Opportunity would be a second maintenance path. (b) A VR on Opportunity is the house-442 lesson: it reddens every unrelated test class that saves the object. (c) House rule: Apex over Flow for non-trivial logic — this spans three objects (Opportunity, OCR, config), a gate, flag maintenance and an async recompute → non-trivial. **No Flow is created → no apiVersion/naming debt.**
4. **Flags: stored fields written by Apex, NOT formulas.** A formula cannot aggregate OCR child records (formulas traverse parent-ward only), and the report filter (AC7) needs a boolean that encodes the CONFIG-DRIVEN threshold — a formula cannot read the config object. Stored flags match the 505/449/477 family and give the report a trivial boolean filter.
5. **The gate reads LIVE OCR data, never the flags.** The flag state may lag by one async hop (path P2 below); the gate must be correct at the instant of the stage change, so it SOQLs the deal's DM OCRs directly. Flags serve visibility (AC1), marking (AC6) and the list (AC7) — never enforcement. This also makes a hand-edited flag powerless against the gate.
6. **Flag-write paths respect the house-459 FLS measurement** (code-issued SOQL/DML runs in the ACTING USER's mode; before-context assignment to Trigger.new does not — 436-proven and shipped by 505). The PO's CRUD spec says the rep gets **Read** on the indicator — so the rep-driven path (adding/removing a DM contact) must NOT require edit FLS on the flags:
   - **P1 — Opportunity before-trigger (in-memory):** amount/stage/close/reopen changes recompute the flags by assignment on Trigger.new. No DML, no SOQL on flag fields → no PS needed for the acting rep. (505 shipped exactly this shape for rep stage changes.)
   - **P2 — OCR trigger → Queueable (async, system context):** when a DM-role OCR is inserted/updated/deleted/undeleted, the trigger enqueues ONE queueable job that recomputes the parent deals. Async Apex runs in system context → the rep stays read-only on the flags per PO spec. **MANDATORY PROBE (first test in the FLS class):** `runAs(rep WITHOUT the Write PS)` inserts a DM OCR → assert the flags updated and no FLS exception — this measures system-context behaviour in THIS org instead of assuming it. If the probe is red: STOP, escalate to Architect; the fallback is a PO conversation, never a silent grant of rep edit rights.
   - **P3 — config trigger (Sales-Ops context):** rule create/edit/delete → `recomputeAllOpen()` DML in the editing user's context → Sales-Ops users hold the Write PS (house 459: „a config-object edit by a Sales-Ops user firing the recompute").
   - **P4 — backfill batch (CLI user):** run once after deploy (AC9); the CLI target user holds the Write PS (505 shipped this assignment).
7. **The gate also fires on INSERT into a late stage.** AC2 says „moving into"; a deal created (or imported) directly at Negotiation/Review above the threshold would otherwise bypass the gate permanently. Same rule, same message, no extra machinery. Documented interpretation — stricter, consistent.
8. **Closing is never gated; closed deals carry no flags (AC10 literal).** „Won/Lost deals are neither gated nor marked" → the gate excludes Closed Won/Closed Lost as target stages, and all three flags reset to false/blank on close. Reopen recomputes (P1). A deal sitting already in a late stage when the rule is configured is NOT pushed back — it is marked (AC6 spirit; the Missing flag is what the report shows).
9. **No nightly scheduler.** Unlike 505 (a day clock), nothing in 506's rules advances with time alone: every state change (OCR, amount, stage, close, config) fires a path. Event coverage is complete; the operational fallback for a failed queueable job is re-running the backfill batch (named in Org-Setup).
10. **The list: Report with `scope=team`** — 505 proved team scope for reportType Opportunity in Prod. A rep without subordinates sees own; a manager sees the team via role hierarchy → AC7+AC8 with no discriminator needed (house 457 lesson: do not invent group discriminators that do not exist in the org).

## Data model (decided before implementation)

### 1. New custom object `Decision_Maker_Rule__c` (singleton)

`force-app/main/default/objects/Decision_Maker_Rule__c/Decision_Maker_Rule__c.object-meta.xml` — house shape from `Stage_Stall_Limit__c`: `sharingModel` ReadWrite, `deploymentStatus` Deployed, AutoNumber nameField `DMR-{0000}` (label „Decision-Maker-Regel Nr."), label **„Decision-Maker-Regel"**, plural „Decision-Maker-Regeln". Description names SCRUM-506 and the Sales-Ops ownership.

Fields (`fields/` dir, house shape — no `.field` marker files ever existed in this repo):

- `Amount_Threshold__c` — **Currency(18,2)** (scale-identical to Opportunity.Amount, measured), **required**, label „Schwellwert (USD/EUR)" — Developer picks the currency-neutral label; the value is compared against Amount numerically.
- `Start_Stage__c` — **Picklist, required**, label „Regel gilt ab Stage", values exactly the 8 OPEN stage values measured on 2026-12-05 (Prospecting … Negotiation/Review; no Closed values — closed deals are never evaluated), `<default>true</default>` on **Negotiation/Review** (PO default). Same drift note as 505: if Sales adds a stage later, the picklist needs a metadata update; until then that stage is „no rule value → not evaluated" (graceful).
- **Validation rule `Amount_Threshold_Positive`** on the custom object: `Amount_Threshold__c > 0`. Custom object only — it cannot redden other tickets' Opportunity test classes (house 442 lesson does not apply here; 505 shipped `Limit_Days_Positive` the same way).
- **Singleton: exactly one record, enforced in Apex** (`DecisionMakerRuleTrigger`, before insert: a rule record already exists → `addError`, German message, house 505 pattern) — there is no platform unique constraint on a single-record config.
- Rule OFF = delete the record (after-delete recompute sets all Missing flags false and switches the gate off). No „active" checkbox needed; PO did not ask for one.

### 2. New Opportunity fields (3) — all system-maintained, never hand-edited

`force-app/main/default/objects/Opportunity/fields/`:

- `Has_Decision_Maker__c` — **Checkbox**, label „Hat Decision Maker". True on OPEN deals iff ≥1 active OCR with Role=`Decision Maker`. Closed → false (AC10). Threshold-independent: this is the AC1 visibility fact, computed even when no rule record exists.
- `Decision_Maker_Names__c` — **Text(255)**, label „Decision Maker(s)". Open deals: the Contact names of ALL DM OCRs, sorted alphabetically, joined `"; "`, truncated at 255 chars. Closed → blank. Maintained by the same paths as Has_Decision_Maker__c. Known limitation (accepted): a Contact RENAME does not re-fire the recompute; the authoritative „who" is the OCR related list, this field is the at-a-glance copy. Non-blocking note below.
- `Is_Decision_Maker_Missing__c` — **Checkbox**, label „Decision Maker fehlt". True iff OPEN **and** `Amount >= rule.Amount_Threshold__c` **and** `!Has_Decision_Maker__c`. No rule record, Amount blank (null is treated as below threshold), or closed → false. This is the AC6 mark AND the AC7 report filter — one flag, two consumers, no threshold literal anywhere in the report.

**Attribution rule (wording for test/report expectations — house rule from 476):** 0 DM OCRs exist in Test-Org today (measured 2026-12-05). At go-live, all 104 open deals therefore read `Has_Decision_Maker__c = false`; that is a measured fact with its count, not an „expected 0" criterion. Every later `true` value is attributable to exactly one write path: creation (or role change into) an OCR with Role=`Decision Maker` on that deal — no other mechanism writes the field.

### 3. No changes to OpportunityContactRole

Standard object, standard related list. The Role picklist already has the value; nothing is added, no trigger guard on OCR itself (the recompute trigger is additive and read-only against OCR).

## Components

1. **`Decision_Maker_Rule__c`** + 2 fields + 1 validation rule — `force-app/main/default/objects/Decision_Maker_Rule__c/` (shapes above).
2. **3 Opportunity fields** — `force-app/main/default/objects/Opportunity/fields/` (shapes above).
3. **`OpportunityDecisionMakerTrigger`** (Opportunity, before insert + before update) — thin trigger, house 449/505 shape:
   - **Gate (P1-adjacent):** rule loaded once per transaction (service, cached static). No rule → gate off. On insert, and on update where `IsChanged(StageName)`: target stage open AND stageIndex(target) ≥ stageIndex(rule.Start_Stage__c) AND Amount ≥ threshold AND **live DM-OCR check** (1 SOQL, `IN :Trigger.newMap.keySet()`, never in a loop) finds no DM OCR → `StageName.addError(<German message>)`. Message states WHY (deal is above the configured threshold and the rule applies from the configured stage) and WHAT TO DO (link the contact with role „Decision Maker" first, then change the stage again). Exact wording: Developer, house German (505's trigger messages are the tone precedent).
   - Stage index: `Opportunity.StageName.getDescribe().getPicklistValues()` order (measured = process order). Rule value not found in the picklist (stage removed later) → graceful „not evaluated", 505 precedent.
   - **Flag maintenance (P1, in-memory only):** for records whose IsClosed/Amount/StageName changed (or on insert): recompute the three flags by assignment on Trigger.new. The DM-OCR fact comes from the same SOQL the gate already ran (one query per invocation covers both). 0 DML, no recursion, no FLS need (436-proven shape; the record's own save is the platform's, not a code DML).
   - **Not** a validation rule, **not** an after-trigger: all logic is in-memory on the trigger records.
4. **`OpportunityContactRoleDecisionMakerTrigger`** (OCR, after insert/update/delete/undelete) — thin: collect parent OpportunityIds where the DM role is involved (new OR old Role = `Decision Maker`; on update compare old vs new), enqueue ONE `DecisionMakerRecomputeQueueable` with the id set. No DML, no SOQL beyond what the job does. Wiring is test-provable via the service's `@TestVisible` enqueue counter (queueables enqueued in a test do not execute — house test shape: call the service directly for logic, assert the counter for wiring).
5. **`DecisionMakerRecomputeQueueable`** (implements Queueable) — calls `DecisionMakerService.recomputeForOppIds(...)`. System context (ADR-6/P2): SOQL sees all records; class is `without sharing` (house service pattern).
6. **`DecisionMakerService`** (`without sharing`, house service shape — the ONLY place the rules live, 505 precedent):
   - `loadRule()` — 1 SOQL on the config object, static-cached per transaction; null when no record exists.
   - `dmContactNames(Set<Id> oppIds)` — 1 SOQL: OCRs with Role=`Decision Maker` for the deals, joined with Contact names; returns Map<OppId, List<ContactName>> (sorted).
   - `evaluate(Opportunity, rule, names)` — pure function setting the three flags per the semantics table above; returns „changed" boolean (505's `applyRules` shape).
   - `recomputeForOppIds(List<Id>)` — queueable job body: 1 SOQL opps + 1 SOQL DM-OCRs + rule; chunked DML (2000/chunk, house 459 shape: fresh sObjects carrying Id + the three flags only).
   - `recomputeAllOpen()` — P3/P4 path: 2 SOQL (open opps, their DM OCRs) + rule + chunked DML over the measured 104 open records.
   - `isLateStage(String stage, String startStage)` — describe-order index comparison, Closed excluded; unknown start value → false (graceful).
   - Role set: ONE constant `Set<String> DM_ROLES = {'Decision Maker'}` — the single place Q2-scope (Economic Decision Maker) would change.
7. **`DecisionMakerRuleTrigger`** (config object, before insert/update + after insert/update/delete) — house `StageStallLimitTrigger` shape:
   - before: singleton guard (`addError`, German: „Es gibt genau eine Decision-Maker-Regel.").
   - after: `DecisionMakerService.recomputeAllOpen()` — a threshold/stage change applies immediately to ALL open deals (AC5), in the editing Sales-Ops user's context (they hold the Write PS, house 459).
   - after delete: same recompute (rule off → Missing false everywhere, gate off).
8. **`DecisionMakerBackfillBatch`** (Database Batchable, `without sharing`) — one-shot AC9 backfill: `recomputeAllOpen()`. No scheduler class, no nightly job (ADR-9). Run once after deploy via `Database.executeBatch(new DecisionMakerBackfillBatch());` (Org-Setup S3) and re-runnable as the operational fix for a failed queueable.
9. **Permission Sets (3)** — `force-app/main/default/permissionsets/`, house 505 shapes:
   - **`SCRUM506_DecisionMaker_Read`** — `fieldPermissions`: readable=true, **editable=false** on the three Opportunity fields; `objectPermissions` on `Decision_Maker_Rule__c`: **allowRead=true only** (create/edit/delete=false, viewAll/editAll=false). Assigned to EVERYONE who can see an Opportunity (reps, managers — they need the indicator AND the gate's config SOQL runs in their context; PO: „Automation must be able to Read the configuration even for users without Edit rights"). Reps get NO edit anywhere → flags stay system-computed (PO CRUD spec: rep = Read).
   - **`SCRUM506_DecisionMaker_Rule`** (Sales Ops) — `objectPermissions` CRUD=true on `Decision_Maker_Rule__c` (viewAll/editAll false; ReadWrite OWD covers cross-record access). **NO fieldPermissions**: both rule fields are required → the platform rejects FLS entries on required fields (measured 2026-12-05 in 505's deploy: „You cannot deploy to a required field"; `scripts/fls-gate.py` exempts required fields — `is_fls_settable`). Regular reps: no grant anywhere → the AC-negative test passes by absence.
   - **`SCRUM506_DecisionMaker_Write`** — `fieldPermissions` editable=true + readable on the three Opportunity fields. Assigned to: the CLI target user (backfill-batch runner, P4) and Sales-Ops users (config-trigger recompute context, P3 — house 459 names exactly this path). **Never to regular reps** (505 precedent: flags stay read-only for humans; the queueable path needs no grant because it is system context).
   - Assignment is half the work (house rule, six tickets shipped unassigned PS): Org-Setup S1/S4 below with `PermissionSetAssignment` SOQL read-back + one field read back through a real session.
10. **Layout** — delta to the EXISTING `force-app/main/default/layouts/Opportunity-Opportunity Layout.layout-meta.xml`: master version + three `<layoutItem>`s (Readonly), inserted in the house 477/505 Readonly block next to `Is_Overdue__c`/`Is_Stalled__c`/`Is_Early_Warning__c`. **Never an org-retrieved copy** (Test-Org-only fields redden the Prod Drift Gate — house 468/469). Lightning record-page placement is an Org step (App Builder) — FLS makes the fields available, placement is org-side; PO decides whether it is wanted (non-blocking).
11. **Report `Chancen_Ohne_Decision_Maker`** (name/label the Developer may refine; the SHAPE is frozen to the released 505 template):
    - `reportType` Opportunity, `format` Summary, `showDetails` true, **`<scope>team</scope>`** (505 proved team scope for this reportType in Prod; Developer re-verifies via the analytics oracle `sf api request rest /services/data/v62.0/analytics/reportTypes/Opportunity` → `scopeInfo` per house rule — if `team` were absent, escalate to PO, never substitute `organization`).
    - filter criteriaItems: `Opportunity.Is_Decision_Maker_Missing__c` operator `equals` value `1` (the 505-proven boolean shape) + `STAGE_NAME` `notEqual` `Closed Won,Closed Lost` (belt-and-braces for AC10 — the flag is already false when closed; the filter keeps the list correct even against a stale flag).
    - `groupingsDown`: `AMOUNT`, `sortOrder` Desc — „largest first" (AC7). **New shape**: 477/505 grouped by a custom Number field with `dateGranularity` Day; AMOUNT is a standard currency field → omit `dateGranularity`, verify the grouping against the oracle (`detailColumnInfo`/grouping support) BEFORE freezing; each distinct amount becomes one group, descending — with `showDetails` the deals sit under their amount group. If the platform rejects AMOUNT as a grouping field: STOP and escalate — do not silently drop the sort (AC7 names it) and do not substitute a different order.
    - columns: `OPPORTUNITY_NAME`, `FULL_NAME` (owner), `STAGE_NAME`, `AMOUNT` — all four tokens proven in 505's released report. (No DM-names column: every listed deal has none by construction.)
    - `timeFrameFilter`: `CREATED_DATE`, `INTERVAL_CUSTOM`, 2000-01-01 … 2099-12-31 (449/505-proven; `CLOSE_DATE` silently drops open deals — measured in 449).
    - `params`: copy 505's (`open=all`, `probability>0`, `co=1`) — proven-deployable shape for this reportType.
    - Deploy order inside one commit/PR: object+fields → PS → triggers/classes → layout → report (a report referencing a not-yet-deployed field fails validation; house 505 note). CI Prod-Drift-Gate uploads the whole branch source, so fields+report validate together against Prod; this ticket's own new objects do not redden the gate (house 483).

## Sharing model

No impact on existing sharing: no OWD change, no sharing rule, no role-hierarchy change (PO note). The report inherits standard Opportunity sharing; `scope=team` additionally walks the role hierarchy — both standard platform behaviour, and exactly AC8 („only deals the viewer may see"). The NEW rule object is ReadWrite OWD (house config pattern) and invisible to everyone without the Read/Rule PS grant. Data classification: the decision-maker identity inherits the existing Contact classification (PO note) — no new sensitive category, no field-category/object-sharing entry owed. The Names field is a copy of Contact names already visible to anyone who can see the deal's contacts; record-level sharing on the Opportunity governs who sees it.

## Governor limits

- Gate: 1 config SOQL per transaction (cached) + 1 DM-OCR SOQL per trigger invocation (`IN :ids`) — never in a loop; insert/update of 200 deals = 2 SOQL total.
- P1 flag maintenance: reuses the gate's SOQL, in-memory assignment, 0 DML.
- Queueable (P2): 1 SOQL opps + 1 SOQL DM-OCRs + 1 cached config + chunked DML (2000/chunk); one job per OCR transaction.
- `recomputeAllOpen()` (P3/P4): 2 SOQL + chunked DML over the 104 measured open records.
- Config trigger: the singleton-guard SOQL is 1 per transaction.
- Bulk import of 200 late-stage deals above threshold without DMs: gate SOQLs stay at 2; `addError` is per record (importer sees per-record messages with `Database.insert(..., false)`; a plain insert fails whole — enforcement working as specified, named so the Developer does not „fix" it by softening the gate).
- No new DBIndex candidate (flags are computed values on a 104-record object).

## Test plan (technical AC — artefact per PO criterion)

| PO AC | Artefact | Test vehicle |
|---|---|---|
| AC1 visibility (has/who) | 3 fields + layout items | Apex (flag + names values) + E2E (record page shows indicator and names after a DM contact is linked — queueable hop: poll the field, never `networkidle`) |
| AC2 gate blocks + message | trigger `addError` | Apex: above threshold + move to Negotiation/Review without DM → DML in try/catch, assert the exception carries the message (house addError-test shape); E2E: the rep sees the German message on save |
| AC3 not gated below threshold / before start stage | trigger condition | Apex boundaries: Amount == threshold → gated; threshold−0.01 → NOT gated; Amount null → NOT gated; stage below start (e.g. Proposal/Price Quote with default rule) → NOT gated; no rule record → NOT gated |
| AC4 allowed with DM | live OCR check | Apex: DM OCR present → the same stage change succeeds; DM OCR role changed away → blocked again |
| AC5 config self-service | rule object + Rule PS + rule trigger | Apex: edit threshold → all open deals recomputed in the same transaction chain (P3); E2E: Sales-Ops user creates/edits the record through the UI (no IT, no deploy) |
| AC6 removal mark, no pushback | OCR trigger + queueable | Apex: remove the DM OCR → Missing true, Has false, **StageName unchanged**; E2E likewise |
| AC7 manager list | report | E2E: manager sees own team's above-threshold open deals without DM, largest first; Won/Lost absent |
| AC8 sharing | scope=team + OWD | E2E as manager AND as rep (each sees only their visible deals); oracle `scopeInfo` proof |
| AC9 backfill | batch + P1 | Apex: an open deal with an old CreatedDate and no DM OCR reads Has=false after `recomputeAllOpen()`; with a DM OCR reads Has=true + names; Org-Setup S3 read-back in Test-Org |
| AC10 Won/Lost unaffected | trigger close branch | Apex: closing an above-threshold deal WITHOUT a DM succeeds (never gated) and resets all three flags; reopening recomputes |

Required test classes (PR gate — deploy with `--test-level RunSpecifiedTests --tests <the new classes>`; scoped green does not reproduce the smoke gate, 6–7 pre-existing failures are known and one ticket cannot buy green smoke):

- `SCRUM506_DecisionMakerTest` — all behavioural rows above + bulk 200-record SOQL-count sanity + **regression: the flag writes must not move SCRUM-449's `Last_User_Change__c` anchor** (the three new fields are NOT members of its `userEditedRecord()` list — guard it the way `SCRUM505_StalledDealsTest` guards the 319/449 contract; cheap, broken once before) + insert-into-late-stage gate row + singleton-guard row.
- `SCRUM506_DecisionMakerFlsTest` — house shape (`mkUser` + PSA + one `System.runAs`, setup DML strictly first, mixed-DML rule 442/467): Read-PS holder reads the three fields and the rule object, `isUpdateable()=false` on the flags, cannot CUD the rule; a user with NO grant cannot see the fields (describe inaccessible + rejected SOQL) and cannot touch the rule object (mandatory negative-access test before Done — house rule); Sales-Ops PS holder has full CUD on the rule; Write-PS holder can edit the flags (P3/P4 contexts work). **Plus the ADR-6/P2 probe as its own test method:** `runAs(rep WITHOUT Write PS)` inserts a DM OCR → the queueable recompute updates the flags with no FLS exception (measures system-context async in this org). Red probe → escalate to Architect, never grant rep edit.

E2E (Tester-Agent): house shape (`SCRUM-378_lead-nachfassliste.spec.ts` lineage; frontdoor session via globalSetup/storageState; `networkidle` forbidden on Lightning pages; locators probed, exactly one per element). The queueable hop means flag assertions poll with a timeout — do not assert instantly after the OCR save. Age/date-based setup is Apex-constructed; the Tester must not try to backdate through the UI (house finding: cannot fail → proves nothing).

## Org-Setup-Schritte (preconditions with mandatory read-backs — never CI-gated Apex asserts)

| # | Where | Step | Read-back (evidence for handoff/release comment) |
|---|---|---|---|
| S1 | Test-Org (Developer) | Assign `SCRUM506_DecisionMaker_Read` to the CLI target user + the human test account + the Tester's users; `SCRUM506_DecisionMaker_Rule` AND `SCRUM506_DecisionMaker_Write` to the Sales-Ops test user (Meerwais — 505 shipped the same three-way assignment) | `PermissionSetAssignment` SOQL + one flag field read back through a real session |
| S2 | Test-Org (Sales-Ops test user) | Create the single rule record through the UI (threshold + start stage; Negotiation/Review pre-filled as default) — this IS the AC5 positive path; the after-trigger recompute fires | record count = 1; `Is_Decision_Maker_Missing__c=true` count == independently computed expectation (open deals above threshold without DM OCR — today: all 104 minus any deal that gains a DM) |
| S3 | Test-Org (Developer) | Run the backfill ONCE after deploy: `Database.executeBatch(new DecisionMakerBackfillBatch());` | SOQL: `Has_Decision_Maker__c=true` count == 0 while 0 DM OCRs exist (attribution rule above), and every later true traces to a DM OCR creation |
| S4 | Prod (DevOps, release) | Same as S1–S3 in Prod + assign the Read PS to ALL users who can read Opportunity + Rule/Write PS to the Sales-Ops users + optional Lightning record-page placement (App Builder) if PO wants it | same read-backs in Prod, quoted in the release comment |

No scheduler step: 506 has no nightly job (ADR-9). Operational note for DevOps: if a queueable job ever fails (AsyncApexJob red), re-run the backfill batch — that is the self-heal.

## Open decisions / notes (non-blocking for implementation)

- [ ] Report final name + label (Developer, house naming — proposal above).
- [ ] `scope=team` oracle re-check + AMOUNT-grouping oracle check — Developer step before freezing the report XML (escalate if either is rejected; never substitute).
- [ ] Lightning record-page placement — PO decision, Org step S4; Classic (repo) covers the AC either way.
- [ ] `Economic Decision Maker` counted or not — PO call; one-constant change in the service (ADR Q2-scope).
- [ ] Contact-rename staleness of `Decision_Maker_Names__c` — accepted limitation (OCR related list is authoritative); revisit only if Sales complains.
- [ ] Exact German gate-message wording — Developer, tone precedent = 505's trigger messages; must state why + what to do (AC2).

## Handoff checklist (mandatory pre-handoff)

- Data model documented: yes (rule object + 2 fields + VR; 3 Opportunity fields with semantics + attribution rule).
- Permission Set / FLS design documented: yes (3 PS — Read-FLS + config-read for everyone, Sales-Ops object-CRUD only [required fields cannot carry FLS entries], Write-PS for the batch runner and Sales-Ops recompute context; assignment steps S1/S4 with read-backs).
- Sharing model impact: documented — none on existing objects; new object ReadWrite + PS-gated; report scope=team walks the existing hierarchy (AC8).
- Governor-limit risks: documented (SOQL counts above).
- Flow apiVersion / naming: N/A — no Flow (ADR-3).
