# SCRUM-487 — Lead: every new lead gets an Owner automatically — Architecture-Design (Build-Spec)

Author: architect-agent · Date: 2026-11-29 · Repo survey: `origin/master` @ **075667d** (fetched 2026-11-29 before survey) · Org survey: **Test-Org** (`devops-agent@cline.test`), read-only — the Architect deploys nothing.

Authoritative build spec: **this file**. The Jira comment is a summary; the Jira Markdown converter corrupts API names (`__c` → bold markers) — the Developer builds from here, never from the comment (house pitfall SCRUM-375, comment 14873).

> **CUT 2026-11-29 (Developer-Agent) — PR #210 ships REGION DISTRIBUTION only.**
> Built here: postal code -> region (`SalesRegionAssignment__c`), the roster with
> its rotation order (`DiscountApprovalManager__c.Region__c`, `Rotation_Seq__c`),
> the fallback person (`SalesLeadFallback__c`), the trace fields without
> `Takeover_Count__c`, the trigger/handler that assigns on insert and marks a hand
> move, the fairness tally inside one run, the Permission Sets without the deferred
> grants, and the test classes for AC1-AC6, AC10, AC13, AC14, AC16, AC17.
> NOT built here (follow-up story): the absence skip AC7/AC8 (`Absence__c` rows,
> `Absence_Dates_Ordered`), the capacity limit AC9 (`Open_Lead_Limit__c`), the
> two-working-day takeover AC11/AC12 (`Takeover_Count__c`,
> `LeadOwnerTakeoverBatch`, `LeadOwnerTakeoverScheduler`, the nightly schedule)
> and the public-holiday list `SalesPublicHoliday__c`, which only that rule needs.
> Every section of this design that describes those parts is context, not a build
> instruction for this PR.

---

## 0. Ziel

At the moment a `Lead` is created — hand, website, or import — it gets an `Owner` from the sales team: the region its `PostalCode` falls in decides the candidate set, inside the region the least-loaded colleague is picked, absent and at-capacity colleagues are skipped, no postal code or a blocked region goes to one fallback person, and a lead nobody contacted within two working days is handed to the next colleague at most twice. Nothing else on the lead changes, no email is sent, existing leads keep their owner.

---

## 1. Measured facts (each with the command that produced it)

| # | Finding | Command (2026-11-29, Test-Org) |
|---|---|---|
| M1 | The postal code on the Lead is **`PostalCode`** — `String(20)`, `createable=true`, `updateable=true`. `AddressZipCode` does **not** exist on Lead. | `sf sobject describe -o Test-Org -s Lead --json` (68 fields) |
| M2 | **71 Leads, only 2 have a PostalCode** (`27215`, `32306`), 69 blank. | `sf data query --query "SELECT PostalCode, Status, OwnerId, Last_Attempt_Date__c, LeadSource, CreatedDate, Company FROM Lead"` |
| M3 | **All 71 Leads already carry an Owner** (71/71 `OwnerId` set). Status: 49 `Open - Not Contacted`, 13 `Working - Contacted`, 5+4 Closed. Open per owner: **Meerwais Osmani 17, devops-agent 45**. | same query, grouped in code |
| M4 | `Lead.Status` picklist = exactly `Open - Not Contacted` / `Working - Contacted` / `Closed - Converted` / `Closed - Not Converted` → the house open-lead definition (PO + `Lead.Is_Due__c` formula) is those two values. | same describe |
| M5 | `Lead.Last_Attempt_Date__c` = `Date`, `createable=true`; **4 of 71** populated. `Lead.Is_Due__c` is a system formula (never writable). | describe + query |
| M6 | The SOQL owner field is **`OwnerId`**; `Owner` is rejected (`No such column 'Owner' on entity 'Lead'`). | query error, 2026-11-29 |
| M7 | Aggregate `GROUPBY` / `GROUP ON` / `COUNT(...)` are **all rejected on Lead** (5 syntaxes tried). The capacity count must be a plain query counted in Apex: `SELECT Id, OwnerId FROM Lead WHERE Status IN ('Open - Not Contacted','Working - Contacted') AND OwnerId IN :rosterIds` → **62 rows today**. | `sf data query` attempts, 2026-11-29 |
| M8 | **8 Users, only 2 real sales people** (Meerwais Osmani, devops-agent); `User.ManagerId` is NULL on all 8 → the user hierarchy carries no data (house SCRUM-483 F7). | `sf data query --query "SELECT Id, Name, IsActive, ManagerId FROM User"` |
| M9 | Roster object **`DiscountApprovalManager__c`** (`Rep__c` Lookup→User, `Manager__c` Lookup→User, `sharingModel=ReadWrite`, AutoNumber `DM-{0000}`) holds **2 rows in Test-Org**, **0 rows in Prod-Org** (SCRUM-486). | `sf data query ... FROM DiscountApprovalManager__c` |
| M10 | **`Absence__c` already exists and is live in Test-Org**: `Absent_User__c` Lookup→User, `Deputy__c` Lookup→User, `Start__c`/`End__c` `Date`, `sharingModel=Private`, AutoNumber `ABSENCE-{0000}` — **2 rows** (Meerwais 2026-10-31…2026-11-20; Automated Process 2026-11-02…2026-11-12). PSs `SCRUM457_AbsenceRead` / `_Write` / `_Absence_Teamleitung` are assigned to devops-agent **and** Meerwais. | `sf data query ... FROM Absence__c` · `scripts/fls-check.sh Absence__c Start__c Test-Org` |
| M11 | **`Absence__c` is NOT in Prod-Org** (`sObject type 'Absence__c' is not supported`) and its metadata is **not on `origin/master`** — SCRUM-457 sits in „Erledigt“, never „Release“. | `sf data query -o Prod-Org ...` · `git ls-tree origin/master -- force-app/main/default/objects` |
| M12 | `SalesHandoverFallback__c` (SCRUM-483, released) = singleton config, **0 rows in Test-Org**. Its fallback answers a different question (who takes a *departed* colleague's records). | query + `git show origin/master:.../SalesHandoverFallback__c.object-meta.xml` |
| M13 | House working-day arithmetic exists and is already verified: `CaseReminderService.workingDaysBetween(startAt, endAt)` + `isWorkingDay(Date)` (epoch anchor `1970-01-01`, `Date` has no `dayOfWeek()` in Apex — org-verified 2026-10-02). It deliberately **ignores public holidays**; SCRUM-487 must not. | `git show origin/master:.../CaseReminderService.cls` |
| M14 | House Lead triggers already coexist: `LeadDuplicateGuard on Lead (before insert, before update)` + `LeadCompanySizeCarry on Lead (after update)`. New Lead trigger = 3rd on the object. | `git show origin/master:force-app/main/default/triggers/...` |
| M15 | SCRUM-449's nightly sweep **never fired**: 0 `ScheduledJob` records in Test-Org (System.schedule is a runtime object, not metadata) — and its dirty-check compared a field that never changes (`now.X != was.X` → always false). Two separate causes, both must be closed here. | `docs/SCRUM-449-notizen-*.md`, ticket |
| M16 | `ScheduledJob` is **not queryable** by SOQL (`INVALID_TYPE` plain and `--use-tooling-api`), so the Tester cannot count it: the working read-back routes are `AsyncApexJob` and `CronTrigger` rows. | house proof SCRUM-449 (route 1: AsyncApexJob `707g5...`, CronTrigger `08eg5...`) |
| M17 | Open leads created before 2026-11-25: **57**, of them **1** with a PostalCode. Those leads are **not** takeover candidates (M18 below) — the existing records stay untouched by design. | `sf data query --query "SELECT ... WHERE Status IN (...) AND CreatedDate < 2026-11-25T00:00:00Z"` |

---

## 2. Data model — BEFORE any code

### 2.1 Reused, not rebuilt

| Record set | Reused as | Consequence |
|---|---|---|
| Sales-team roster | **`DiscountApprovalManager__c`** — one row per colleague (`Rep__c`, `Manager__c`) + **3 new fields** (§2.3) | PO requirement „one roster, not a second one“. SCRUM-486 is exactly this table's Prod data entry: its rows are the region rule's input. |
| Absence | **`Absence__c`** (SCRUM-457) — `Absent_User__c`, `Start__c`, `End__c` | PO CRUD row „sales management and the colleague“ is already satisfied: `SCRUM457_AbsenceWrite` grants create/edit/delete to both test users (M10). No new absence object, no new absence PS. |
| Open lead | `Lead.Status` ∈ {`Open - Not Contacted`, `Working - Contacted`} | capacity count and takeover both use this pair (house `Lead.Is_Due__c`). |
| Contact attempt | `Lead.Last_Attempt_Date__c` (`Date`) | „first attempt recorded“ ⇔ not blank (PO decision 5). |
| Postal code | `Lead.PostalCode` (read only — the mechanism **never writes** it) | M1/M2. |
| Owner | `Lead.OwnerId` | what gets set. |

### 2.2 New fields on `Lead` — 6, all system-written, none hand-editable

| # | API Name | Type / Shape | Content | Written by | FLS |
|---|---|---|---|---|---|
| 1 | `Owner_Distribution__c` | `Picklist`, `<restricted>true</restricted>`, 9 values (§4.3) | how the **current** Owner came by | Apex (trigger + batch) + hand-move marking | view only |
| 2 | `Owner_Distributed__c` | `Checkbox`, default false | current Owner came **from the mechanism** → eligible for the two-day rule; any hand move clears it | Apex | view only |
| 3 | `Owner_Change_On__c` | `Datetime` | timestamp of the current Owner | Apex | view only |
| 4 | `Owner_Prev__c` | `Lookup` → `User` (`relationshipName=Lead_Owner_Prev`) | who had the lead before | Apex | view only |
| 5 | `Owner_Region__c` | `Text(40)` | region the `PostalCode` resolved to at assignment time (blank ⇒ no region) | Apex | view only |
| 6 | `Takeover_Count__c` | `Number`, `precision 10, scale 0` | how often the two-day rule moved this lead (AC12 counter) | Apex | view only |

Fields 2 and 6 are **internal support state, not business information** (house precedent SCRUM-449 §1): 2 is the only discriminator that keeps AC13 (hand moves never undone), AC14 (existing leads untouched — their 6 fields are blank) and AC12 (≤ 2 moves) expressible at all; 6 is the counter without which „at most twice“ is unbounded. Field 5 is support state because AC10 demands *which region* a blocked lead belonged to — re-deriving it later would report the config, not the decision.

All six need their own explicit `fieldPermissions` entry — object-level CRUD on Lead says nothing about them (house rule; SCRUM-430 memory: FLS default of a new field is **never predictable**, it must be measured by the test class's own negative probe).

`Lookup → User` shape is the house shape of `CustomerTransfer__c` / `Absence__c` (M10/F4): `referenceTo`, `relationshipLabel`, `relationshipName`, `<required>false</required>`, `<type>Lookup</type>`. A Lookup **on the User object itself** is rejected by the platform (SCRUM-457 F3) — that is why the roster and absences are separate records pointing at Users, never User custom fields.

### 2.3 New fields on `DiscountApprovalManager__c` — the roster gains its region role

| API Name | Type / Shape | Content |
|---|---|---|
| `Region__c` | `Lookup` → `SalesRegionAssignment__c` (`relationshipName=Sales_Region_Members`) | the region this colleague serves. A **Lookup, not Text**: a typo in a Text region silently makes a colleague permanently ineligible — an invisible failure the org can never measure. |
| `Rotation_Seq__c` | `Number`, scale 0 | order inside the region (1,2,3…) — deterministic tie-break only (§3 D-4) |
| `Open_Lead_Limit__c` | `Number`, scale 0 | open leads this colleague may hold at once; **blank = no limit** (§5 O-1) |

These three files are new field files **on an existing object**; `DiscountApprovalManager__c.object-meta.xml` itself is already on `master` and must not be rewritten by this ticket.

### 2.4 New objects — 3

**a) `SalesRegionAssignment__c`** — one record per region.
Shape: house of `DiscountApprovalManager__c` (M9): `deploymentStatus=Deployed`, `sharingModel=ReadWrite`, AutoNumber `<displayFormat>REGION-{0000}</displayFormat>`, `label` „Sales Region“, description names SCRUM-487.

| Field | Type | Content |
|---|---|---|
| `Region_Name__c` | `Text(40)` | region name as sales management types it (shown on the Lead in `Owner_Region__c`) |
| `Postal_Areas__c` | `Text(255)` | comma-separated postal-code **prefixes**, e.g. `20,21,22,23,24,25,26,27,28,29` — one row per region, editable by sales management, no IT role involved (PO CRUD row) |

Matching (§4.2): trim, case-insensitive; a postal code matches a region if it **starts with** one of that region's prefixes; the **longest matching prefix wins** (so `2` and `21` can coexist). Two regions claiming the same prefix is a config error → Apex logs it into `Owner_Region__c` as `Region_Name + '?!'` and the Tester counts it (see §6).

**b) `SalesLeadFallback__c`** — the one person for leads without postal code, unknown region or a blocked region.
Shape copied from `SalesHandoverFallback__c` (M12): `sharingModel=Private`, AutoNumber `FALLBACKLEAD-{0000}`, exactly one record expected.

| Field | Type | Content |
|---|---|---|
| `Fallback_User__c` | `Lookup` → `User` (`relationshipName=Lead_Fallback_User`) | the chosen person |

**c) `SalesPublicHoliday__c`** — the public-holiday list PO decision 2 puts under sales management.
Shape: house (Private, AutoNumber `HOLIDAY-{0000}`).

| Field | Type | Content |
|---|---|---|
| `Holiday_Name__c` | `Text(40)` | name of the holiday (optional business data) |
| `Holiday_Start__c` | `Date` | first day |
| `Holiday_End__c` | `Date` | last day, **inclusive** (same rule as `Absence__c.End__c`, SCRUM-457 PO assumption 1) |

Why an object and not `BusinessHours`: `BusinessHours` is one org-level Setup record, its holiday slots are not a range list, and it is IT-level Setup — PO decision 2 says sales management maintains the list. `BusinessHours.diff` also measures minutes, not whole working days, which is the wrong granularity for „two working days“ (§3 D-6).

### 2.5 Validation Rules — 2 (house shape: `Lead/validationRules/Letzter_Versuch_KeineZukunft.validationRule-meta.xml`)

| Name | Object | errorConditionFormula | errorMessage |
|---|---|---|---|
| `Absence_Dates_Ordered` | `Absence__c` | `AND(NOT(ISBLANK(Absence_Start__c)), NOT(ISBLANK(Absence_End__c)), Absence_Start__c > Absence_End__c)` | „Absence: the end date lies before the start date.“ |
| `Postal_Area_Region_Name` | `SalesRegionAssignment__c` | `ISBLANK(Region_Name__c)` | „Every region needs a name.“ |

⚠️ `Absence_Dates_Ordered` fires **inside SCRUM-457's record set** and is therefore charged to **this** ticket — but it also guards SCRUM-457's own ACs. Before deploying it, the Developer runs `scripts/fls-gate.py` + the SCRUM-457 test classes check-only and reports whether any of them saves an `Absence__c` pair with inverted dates (house rule SCRUM-442: a new rule on a record set reddens **every** test class that can save a record in the blocked state — count by result state, not token). If SCRUM-457 cannot be touched, drop the rule and have the Apex skip inverted ranges (`Start__c > End__c` ⇒ never absent) — stated as a finding, not a guess.

No rule on `Lead`: nothing here may reject a lead, and AC3 forbids it.

---

## 3. ADRs

**A-1 · Apex, not Flow.** Branching over 3 config tables, bulkified DML over a 2000-record import, per-batch error tolerance that must not abort the import, governor-limit control, and a time-driven second entry point. Flow has none of these cleanly, has repeatedly failed schema/`apiVersion` validation on this project, and the repo carries **zero Flows**. House decision (SCRUM-483 ADR-1, SCRUM-449, SCRUM-410). → **Apex + declarative metadata only.**

**A-2 · Assignment in `beforeInsert`, not a separate save.** Setting `rec.Owner__...` on the record being saved adds **no DML statement**, cannot recurse, cannot send emails, and cannot touch other fields. An `after` hook would need a second `update` (2000 extra DML statements on an import, plus mixed-DML risk). House proof of the trigger shape: `LeadDuplicateGuard on Lead (before insert, before update)` (M14).

**A-3 · Hand moves detected in `beforeUpdate` with a transaction flag, not by inference.** The two-day batch performs an explicit `update`; that update would look exactly like a hand move to the trigger. The service carries `public static Boolean automaticMoveInProgress` (house: `CaseCommentFirstResponse` `isReceiving` guard) — set true by the batch before its `update`, read by the handler to skip the hand-move marking. Without it AC11 and AC13 contradict each other.

**A-4 · Fairness = least open leads wins, `Rotation_Seq__c` breaks ties — no stored cursor.** A per-region cursor would be a field write on a config record inside the assignment transaction: **mixed DML** (Lead is core, the config object is not) against 2000 records — and the house memory says setup-object DML may not share the transaction (SCRUM-438/442/483). The count rule needs no write, satisfies AC6 exactly (9 leads / 3 colleagues ⇒ 3/3/3, each pick takes the currently lowest count), and matches AC9 with the *same* number (capacity is a count of open leads). Batch-internal assignments are tallied in a `Map<Id,Integer>` so a chunk of 200 already balances (AC3/AC6 inside one import).

**A-5 · Two-day takeover in a Scheduler, not in the trigger.** There is no hook for „time passed“; every org-wide, time-driven scan in this repo is a Scheduler (`AccountReactivationBatch` 388, `CaseReminderBatch` 436, `AccountSatisfactionBatch` 442, `OpenOpportunityHistoryScheduler` 417, `SalesDepartureHandoverBatch` 483). Cadence is a business decision, so it must be visible (§5 O-2).

**A-6 · Trace lives on the Lead only — no per-move log record.** PO demands per-lead traceability (§2.2) and AC10/AC11 visibility via a report. A log object would put a second (non-core) DML into the takeover transaction ⇒ mixed DML, and would duplicate the trace. House precedent for the decision: SCRUM-483 needs a log because the moved records are *other* objects; here the trace is on the record that moves.

**A-7 · Reuse `Absence__c` and `DiscountApprovalManager__c`, but NOT `SalesHandoverFallback__c`.** SCRUM-483's fallback answers „who takes a departed colleague's records“; SCRUM-487's answers „who takes a lead no region can take“. One record serving both means one Setup edit silently changes two features and two AC sets. New singleton (§2.4b), same house shape.

**A-8 · The config read is FLS-critical, and its failure must be visible.** A trigger runs in system mode for *writes* (house SCRUM-436: a read-only user's trigger wrote a system field with no exception), but **reading** another user's config records obeys record visibility and field FLS for the acting user — measured as an actual failure in SCRUM-449 („Operation failed due to fields being inaccessible on Sobject Opportunity“, cause never pinned). Therefore: (a) `SCRUM487_Config_Read` must be assigned to **every user who may create leads**, not only to sales management; (b) the handler calls `refreshForeignVisibility()` **once per transaction** (house SCRUM-449) and, when the roster is unreadable, leaves `Owner` untouched and writes `Owner_Distribution__c = 'Config_Zugang'` so the case is countable instead of silent. This is exactly the trap that made SCRUM-449's sweep read green and behave dead.

---

## 4. Components & interfaces

```
force-app/main/default/
├─ classes/
│   ├─ LeadOwnerDistributionConfig.cls      (constants: picklist values, open statuses,
│   │                                        DML_CHUNK_SIZE 2000, working-day anchor)
│   ├─ LeadOwnerDistributionService.cls     (pure functions, no side effects)
│   ├─ LeadOwnerDistributionHandler.cls     (trigger-side: assign on insert, mark on update)
│   ├─ LeadOwnerTakeoverBatch.cls           (scheduler-side: scan + move, bulkified)
│   ├─ LeadOwnerTakeoverScheduler.cls       (System.schedule entry, cadence in header)
│   ├─ SCRUM487OwnerDistributionTest.cls    (behaviour, AC1-AC16 fixtures)
│   ├─ SCRUM487OwnerDistributionFlsTest.cls (negative FLS probe, falsifiable)
│   └─ SCRUM487OwnerBulkTest.cls            (AC3: 2000-record import tolerance)
├─ triggers/LeadOwnerDistributionTrigger.trigger
├─ objects/Lead/fields/<the 6 field-meta.xml of §2.2>
├─ objects/DiscountApprovalManager__c/fields/<the 3 field-meta.xml of §2.3>
├─ objects/SalesRegionAssignment__c/…  objects/SalesLeadFallback__c/…  objects/SalesPublicHoliday__c/…
├─ objects/Absence__c/validationRules/Absence_Dates_Ordered.validationRule-meta.xml   (§2.5, see ⚠️)
├─ permissionsets/SCRUM487_Config_Read · SCRUM487_Config_Set · SCRUM487_Lead_Trace_Read · SCRUM487_Trace_System
├─ layouts/Lead-Lead Layout.layout-meta.xml        (delta: the 6 trace columns — see §7 B-3)
└─ manifest/scr487-01-*.xml … (deploy sets: object+fields → handler/service → trigger → PSs;
                               house order F12: fields exist before a PS may name them)
```

### 4.1 Trigger (exact shape, house M14)

```java
trigger LeadOwnerDistributionTrigger on Lead (before insert, before update) {
    if (Trigger.isInsert) {
        LeadOwnerDistributionHandler.assignOnInsert(Trigger.new);
    }
    if (Trigger.isUpdate) {
        LeadOwnerDistributionHandler.markHandMove(Trigger.new, Trigger.oldMap);
    }
}
```

`before update` only marks hand moves — it must never assign (an edit of an unowned lead is not a creation; AC14).

### 4.2 Service — the whole rule as pure functions

```java
public static String resolveRegion(String postalCode);      // longest-prefix match, case-insensitive
                                                            // ''/unknown -> null
public static Region resolveForLead(Lead l);                 // region + its members (roster rows)
public static Boolean absentOn(User u, Date today);          // Absence__c: Start__c <= today <= End__c
                                                            // inverted range => never absent
public static Map<Id,Integer> openLeadCount(Set<Id> rosterUserIds);
        // ONE query: SELECT Id, OwnerId FROM Lead
        //           WHERE Status IN ('Open - Not Contacted','Working - Contacted')
        //             AND OwnerId IN :rosterUserIds      -> counted in Apex
        // (aggregate GROUPBY is rejected on Lead — M7; do not retry syntaxes)
public static Integer workingDaysBetween(Date from, Date to, List<Holiday> holidays);
        // house CaseReminderService algorithm (M13: epoch anchor 1970-01-01, no dayOfWeek in Apex)
        // MINUS every day covered by SalesPublicHoliday__c (PO decision 2)
public static Owner pickRegionOwner(...);                    // least open count, then Rotation_Seq__c
public static Boolean automaticMoveInProgress = false;       // A-3 transaction flag
```

Config cache: `Map`s are built **once per transaction** and reused for all records of the chunk — never a SOQL inside the record loop (house: SCRUM-424 „BusinessHours is looked up ONCE, not per comment“; SCRUM-449 „refreshForeignVisibility() ONCE per transaction“).

### 4.3 `Owner_Distribution__c` values (exactly nine, restricted)

| value (label) | when |
|---|---|
| `Region` | postal code matched a region, nobody skipped |
| `Skipped_Absent` | region pick, at least one member skipped because absent |
| `Skipped_Voll` | region pick, at least one member skipped at/above capacity |
| `Ohne_Postalcode` | postal code blank or known to belong to no region → fallback |
| `Region_Ohne_Eligible` | region had nobody eligible → fallback (**AC10**: `Owner_Region__c` names the region) |
| `Two_Day_Rule` | moved by the two-day rule to the next region colleague |
| `Takeover_Limit` | terminal fallback after 2 moves (AC12) |
| `Hand` | owner set by a human (AC13, AC15) |
| `Config_Zugang` | distribution could not read its config (A-8) — the lead got no owner, countable |

Precedence when several apply: `Two_Day_Rule`/`Takeover_Limit` > `Config_Zugang` > `Ohne_Postalcode`/`Region_Ohne_Eligible` > `Skipped_Absent`/`Skipped_Voll` > `Region`. A single pick may skip both an absent and a full colleague — then write the one that applied to the **deciding** constraint (full blocks capacity, absent blocks eligibility); the Tester's AC6/AC7/AC9 counts are on the *resulting owners*, which this settles unambiguously.

### 4.4 Handler / batch — pseudocode

```
assignOnInsert(newLeads):
    if config unreadable -> mark 'Config_Zugang', return          // A-8, never throw
    load config once (roster, regions, absences, fallback, holidays)
    counts = openLeadCount(rosterUserIds)                        // 1 query
    for l in newLeads:
        if l.Owner != null: continue                              // never fight an owner
        region  = resolveRegion(l.PostalCode)
        elig    = members(region) with !absent and !atLimit(counts)
        if region == null          -> owner = fallback;  reason = 'Ohne_Postalcode'
        elif elig empty            -> owner = fallback;  reason = 'Region_Ohne_Eligible'
        else                       -> owner = min(counts) of elig, tie by Rotation_Seq__c
                                       reason = 'Region' / 'Skipped_Absent' / 'Skipped_Voll'
        if owner == null           -> reason = 'Config_Zugang'     // no fallback configured
        l.OwnerId                = owner
        l.Owner_Distribution__c  = reason
        l.Owner_Distributed__c   = true
        l.Owner_Change_On__c     = now
        l.Owner_Region__c        = region.name or ''
        l.Owner_Prev__c          = null
        counts[owner] += 1                                        // batch-internal tally (A-4)
    wrap the whole loop in try/catch; NEVER rethrow (AC3, §7 B-1)

markHandMove(newLeads, oldMap):
    if automaticMoveInProgress: return                            // A-3
    for l: if l.Owner != oldMap[l.id].Owner:
        l.Owner_Distribution__c = 'Hand'; l.Owner_Distributed__c = false
        l.Owner_Prev__c = oldMap[l.id].Owner; l.Owner_Change_On__c = now
        l.Takeover_Count__c = old value                            // hand moves do not count

takeoverBatch():
    cand = SELECT Id, OwnerId, Owner_Distributed__c, Takeover_Count__c, CreatedDate,
                 Status, PostalCode, Last_Attempt_Date__c
           FROM Lead WHERE Owner_Distributed__c = true
             AND ISNULL(Last_Attempt_Date__c)
             AND Status IN ('Open - Not Contacted','Working - Contacted')
             AND CreatedDate >= <today - 30 working days>          // §7 B-4 bound
    for c in cand:
        if workingDaysBetween(c.CreatedDate, today, holidays) < 2: continue
        if Takeover_Count__c >= 3: continue                        // terminal, do nothing
        if Takeover_Count__c == 2: owner = fallback; reason = 'Takeover_Limit'
        else: owner = next region colleague of c (skip current owner, absent, full)
              if none -> owner = fallback; reason = 'Region_Ohne_Eligible'
              else    -> reason = 'Two_Day_Rule'
        c.Takeover_Count__c += 1; c.Owner_Prev__c = c.Owner; c.Owner_Change_On__c = now
        c.Owner_Distribution__c = reason
    automaticMoveInProgress = true
    try { update toWrite; } catch { log per record, never lose the batch }
    finally { automaticMoveInProgress = false; }
```

### 4.5 Permission Sets — four, no Permission Profile anywhere (house)

| PS | grants | assigned to |
|---|---|---|
| `SCRUM487_Config_Read` | `objectPermissions` read (create=false, edit=false) on `SalesRegionAssignment__c`, `SalesLeadFallback__c`, `SalesPublicHoliday__c`; `fieldPermissions` read-only on their fields and on the 3 new roster fields of `DiscountApprovalManager__c` | **every user who may create a lead** — sales management, regional managers, the salespeople (A-8), plus the CLI target user |
| `SCRUM487_Config_Set` | create/edit/delete on the 3 new objects + `fieldPermissions` editable on their fields and on the 3 roster fields | sales management only (PO CRUD rows) |
| `SCRUM487_Lead_Trace_Read` | `fieldPermissions` `readable=true, editable=false` on the 6 Lead fields of §2.2 | everyone who can read the lead (sales, regional managers) — **never** prospects/Experience-Cloud users |
| `SCRUM487_Trace_System` | same 6 fields `editable=true`; `Lead` `objectPermissions` allowRead/allowEdit (no modifyAllRecords); `classAccesses` on Service/Handler/Batch/Scheduler/Config | the running user of the trigger (sales users) **and** the user who runs the Scheduled Job (CLI target user) |

House notes for the Developer:
* No `User` `objectPermissions` entry anywhere: measured twice (SCRUM-483, 2026-11-29) that Test-Org **drops** such entries — an entry the org never stores reads later as a grant that does not exist.
* A PS cannot be deployed before its fields exist (SCRUM-457 F12): manifest order **fields → PS**.
* Deploying a PS grants nothing until it is **assigned**. The Developer handoff comment must carry (a) the `PermissionSetAssignment` list for each of the four PSs and (b) one field read back through a real session — else the symptom is a `No such column` that looks like a missing field (SCRUM-382/386/388/390/394/398, six times).
* AC17's negative probe must be **falsifiable** (house SCRUM-430/470): `System.assertEquals(false, sField.getDescribe(...).isAccessible())` under `System.runAs(<restricted user>)` — never a flag set inside a `catch` with an assert there (that can never fail).

---

## 5. Technical acceptance criteria for the Developer (PO's 18 stay the business gate)

| PO AC | artefact that proves it | measured count expected (Test-Org 2026-11-29) |
|---|---|---|
| AC1 | `SCRUM487OwnerDistributionTest` insert fixture + one SOQL read-back of `OwnerId`/`Owner_Distribution__c` | fixture ≥ 1 |
| AC2 | same fixture with `LeadSource='Web'` (8 such leads exist today) | ≥ 1 |
| AC3 | `SCRUM487OwnerBulkTest` makes of 2000 + `@TestSetup` config + asserts **0 exceptions** and every created lead owned | 2000 |
| AC4 | fixtures with named postal codes + the region table of the fixture; report names each postal code → region | fixture rows ≥ 3 |
| AC5 | fixture postal code unknown + blank | ≥ 2 |
| AC6 | 3 colleagues in one region, 9 leads over **≥ 2 runs**; report `min`/`max` inside the region | difference ≤ 1, never > 1 |
| AC7 | `Absence__c` row covering today for one colleague (org has 2 rows today, neither covers today — the Tester **creates** one) | 0 leads to that colleague, > 0 to the others |
| AC8 | E2E: sales user opens the absence record page, enters start/end | 1 record created by that user, not IT |
| AC9 | a colleague at `Open_Lead_Limit__c` (org today: Meerwais 17 / devops-agent **45** open) | 0 leads to them; below limit ⇒ chosen |
| AC10 | report §6 grouped by `Owner_Region__c`+`Owner_Distribution__c` | > 0 rows in the blocked case |
| AC11 | two-day batch + report; **> 0 takeovers in the released org** (§7 B-5) | > 0 |
| AC12 | `Takeover_Count__c` = 2 then next event ⇒ `Owner_Distribution__c='Takeover_Limit'` and the person is the fallback | exactly the 3rd move |
| AC13 | hand `OwnerId` edit ⇒ `Owner_Distribution__c='Hand'`, `Owner_Distributed__c=false`; then run the batch ⇒ owner unchanged | > 0 |
| AC14 | count of Leads with all 6 new fields blank **before** and **after** any run | 71 unchanged today |
| AC15 | `Owner_Distribution__c`+`Owner_Change_On__c`+`Owner_Prev__c` filled on every moved lead | = moves |
| AC16 | no `sendEmail`/`Message` call on any new file; diff of the other Lead fields empty; `git diff` touches no other record type | 0 |
| AC17 | `SCRUM487OwnerDistributionFlsTest` negative probe | **0 records** readable by the restricted user |

## 6. Report (house shape `reports/Sales/…`)

`SCRUM487_Owner_Distribution` on `LeadList`, `<scope>org</scope>` (house SCRUM-394: scope **is** source-persistable; report-level sharing is a Setup step and belongs to the DevOps release note, not to code), filter `Owner_Distribution__c != ''`, `groupingsDown` = `Owner_Distribution__c` then `Owner_Region__c`. Column tokens must be taken from `sf api request rest /services/data/v68.0/analytics/reportTypes/LeadList` (house: **the Analytics API, never a guess**) — the Developer runs that call, reads the token names, and only then writes the XML.

## 7. ⚠️ Befunde that change what other agents do

**B-1 · AC3 forbids the house error pattern.** Any exception escaping the trigger **fails the importing records** (and a bulk save abort rolls back the chunk). So: `try/catch` per batch, never rethrow, write `Config_Zugang`, log via `ApexDebugLog`-free means (`Owner_Distribution__c` + the report). The Developer must not copy the `SalesDepartureHandoverException` pattern of SCRUM-483, which *does* throw (its PO allowed failing the record, ours does not).

**B-2 · Prod-Org Drift Gate will redden on `Absence__c` and on the roster fields until they are released.** `Absence__c` is live **only in Test-Org** (M11) and `DiscountApprovalManager__c` has **0 rows in Prod** (M9). The gate uploads branch source and *runs our test classes against Prod-Org*: a test touching another ticket's Test-Org-only object reddens it (house SCRUM-483 memory). Two dependencies, neither optional:
  1. **SCRUM-486** fills the roster in Prod — without rows the region rule has no input and nothing is demonstrable (PO flagged exactly this).
  2. **SCRUM-457** must reach „Release“ so `Absence__c` exists in Prod; until then AC7/AC8 cannot be shown in Prod and our branch must not carry SCRUM-457's object files.
  The Developer reports both as open items; the Tester reports them as **not measurable in Prod today**, not as passes.

**B-3 · Do not rewrite the Lead layout from the org.** The repo's `Lead-Lead Layout.layout-meta.xml` is the master file; the branch file = master + this ticket's delta (house SCRUM-468/469: an org-retrieved layout carries Test-Org-only fields and reddens the Prod Drift Gate).

**B-4 · Every existing test class that saves a Lead now runs a new trigger.** M14 shows 2 Lead triggers already coexist; ours is the 3rd. Consequence for CI: the 6 classes that build Leads (`SCRUM386LeadDuplicateTest`, `SCRUM394DataQualityTest`, `SCRUM413LastRealContactDateTest`, `SCRUM472CompanySize*`, `SCRUM476CompanySizeTest`) now execute `assignOnInsert`. The handler must be **inert** when (a) `Owner` is already set, (b) the roster table is unreadable, (c) the roster has no eligible rows — and must never throw. The Developer runs the full Test-Org suite once (house: one broad run at a time) and reports new reds; the CI smoke gate is org-wide and 6-7 failures are **pre-existing** (house SCRUM-483: a green smoke gate is not buyable by one ticket) — the Developer names *our* methods inside the org-wide run, never a scoped green as the gate.

**B-5 · „Deployed“ is not the acceptance evidence for the two-day rule (PO's SCRUM-449 warning, made concrete).** SCRUM-449's sweep never fired because of two independent causes (M15): the **ScheduledJob did not exist** (M15: 0 jobs in Test-Org; `System.schedule` is a runtime object, metadata deploys never create it), and the dirty-check compared an unchanging field. Two further traps measured today: the existing 57 open leads are **not** candidates (no `Owner_Distributed__c` — AC14 protects them), and only **1** of those 57 has a postal code. So the live proof is a **new** lead, left 2 working days, and the Tester counts `Takeover_Count__c >= 1` — `ScheduledJob` itself is **not queryable** (M16); the read-back routes are `AsyncApexJob` and `CronTrigger` rows. Cadence and the measured delay belong to the DevOps release note (house SCRUM-483 accepted the window).

**B-6 · Fairness has two candidate definitions.** PO decision 3 („round-robin inside the region“) and AC6 („each of 3 gets 3, difference never > 1“) are satisfied by the count rule (A-4). A literal rotation cursor is implementable but costs mixed DML and per-batch writes. If the PO wants order-semantics regardless of load, that changes the pick, the fixture names and the release wording — §5 O-3.

**B-7 · Capacity is counted from *all* open leads of a colleague, including hand-assigned and pre-existing ones.** Measured today: devops-agent holds **45** open, Meerwais **17**. A limit below 45 makes devops-agent permanently ineligible in Test-Org — which is a legitimate AC9 positive/negative pair but makes AC6 fixtures misleading if the fixture author assumes otherwise. §5 O-4.

## Open points (do **not** block the implementation; owner named)

* **O-1 (PO)** `Open_Lead_Limit__c` blank = no limit. If „every salesperson has a limit“ must be enforced, the roster row is required to carry a number — a Validation Rule on `DiscountApprovalManager__c` (`ISBLANK(Open_Lead_Limit__c)`) is the mechanism; decide before the Developer writes the field file.
* **O-2 (DevOps/PO)** Cadence of `LeadOwnerTakeoverScheduler`: proposed daily 07:00. Taken slots today: 01:00 (436), 02:00 (388), 03:00 (417), 04:00 (442), 05 min (483, hourly), 06:00 (319/414). DevOps reads the schedule list back before taking the slot; the release note states the delay in plain words.
* **O-3 (PO)** Fairness definition — see B-6.
* **O-4 (PO)** Capacity basis (B-7): all open leads, or only the automatically distributed ones? The count changes AC9 fixtures.
* **O-5 (PO)** `Absence__c` is SCRUM-457's record set; PO's data row asks for an **optional reason** field. Deliberately not added: adding a field to another story's object means two stories own one object's metadata. If wanted, it is one `Text(80)` field file — say so, and the Developer adds it under this ticket.
* **O-6 (Developer)** Whether SCRUM-457's test classes tolerate the new `Absence_Dates_Ordered` rule (§2.5 ⚠️) — run `scripts/fls-gate.py --base <ref> --org Test-Org` and the SCRUM-457 classes check-only; if not, drop the rule and keep the Apex skip.
* **O-7 (Tester)** AC4's region evidence needs real postal codes; only **2** exist in Test-Org (`27215`, `32306`) and 69 Leads have none. The fixtures must set `PostalCode` explicitly and name the tested codes and their region in the report.
