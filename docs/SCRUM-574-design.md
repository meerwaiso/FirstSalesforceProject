# SCRUM-574 — Course catalogue and date scheduling — Architecture Design

Author: architect-agent · Base: origin/master @ 36b235b · 2026-12-31

## Goal

Maintain courses (with device models, price, qualification validity, approved trainers) and their dates (location, trainer, capacity, minimum participants) in Salesforce, with trainer constraints enforced on assignment.

## ADR — Apex over Flow

All enforcement rules are cross-record queries (absence window, same-day double-booking, approval membership) plus change-detection on past dates. That is branching/bulk logic → **Apex trigger + handler**, house default. No Flow. Rationale documented here per role rule; no Flow element is used anywhere in this ticket.

## ADR — Reuse of existing org objects (verified against origin/master @ 36b235b and Test-Org)

1. **Device model = `Product2`.** The org's device catalogue is Product2 (Test-Org: 27 records — CloudyBot/RainbowBot/Assembly systems); `Delivered_Device__c.Product__c` already references it (SCRUM-564). No new "device model" object. Course↔model is many-to-many → junction `Course_Device_Model__c`. This also lays the track SCRUM-578 (qualification per device model) needs.
2. **Trainer absence = existing `Absence__c`** (SCRUM-457, org-only object, fields `Absent_User__c` (User), `Start__c`, `End__c`; semantics measured in `AbsenceSyncHandler`: absent through `End__c` inclusive). Trainers are Users, so the absence check is a direct query — no new absence object, no double entry.
   - **Side-effect analysis:** `AbsenceSyncTrigger` mirrors absences onto Accounts where the absent user is the account manager. A trainer who manages no Account produces zero mirror rows; a trainer who does manage Accounts gets the mirror — which is the SCRUM-457 behaviour working as specified. Accepted.
   - **Deliberate deviation:** SCRUM-457 treats blank `End__c` as "incomplete, shows nothing". For trainer scheduling an open-ended absence **blocks** the assignment (`Start__c <= d AND (End__c == null OR End__c >= d)`), because "cannot teach while on holiday" must not depend on an end date being filled in. Documented so the Tester does not read it as a bug.
3. **Approved trainers = junction `Course_Trainer__c`** (Course__c ↔ User), not a multi-select picklist: UserIds in a picklist break on user deletion/rename and are not queryable by the guard.

## Data model (all new, `force-app/main/default/objects/`)

### 1. `Course__c` (label "Course", plural "Courses")
- nameField: AutoNumber `CRS-{0000}` (house pattern, cf. `Recall__c`, `Einsatz__c`)
- `Title__c` Text(120) **required** — course name
- `Price__c` Currency(12,2) **required**
- `Qualification_Valid_Months__c` Number(3,0), optional — validity granted on passing, in months
- `Qualification_Never_Expires__c` Checkbox, default false
- VR `SCRUM574_Validity_Rule`: exactly one of the two —
  `OR(AND(Qualification_Never_Expires__c, NOT(ISBLANK(Qualification_Valid_Months__c))), AND(NOT(Qualification_Never_Expires__c), BLANKVALUE(Qualification_Valid_Months__c, 0) < 1))`
  → error "Validity: months >= 1 XOR never-expires".

### 2. `Course_Date__c` (label "Course Date", plural "Course Dates")
- `Course__c` **Master-Detail** → Course__c, required (a date cannot exist without a course; cascade delete accepted — cancellation in 576/577 is a status, never a delete)
- `Date__c` Date **required**
- `Location_Type__c` Picklist **required**: `Own_Premises` ("Our premises"), `Customer_Site` ("Customer site")
- `Trainer__c` Lookup(User), optional (date may be created before a trainer is assigned; guarded when set)
- `Capacity__c` Number(3,0) **required**; VR `SCRUM574_Capacity_Rule`: `Capacity__c < 1` → error
- `Min_Participants__c` Number(3,0), optional; VR `SCRUM574_Min_Rule`: `AND(NOT(ISBLANK(Min_Participants__c)), Min_Participants__c > Capacity__c)` → error (min > capacity is nonsensical; design decision, non-controversial)

### 3. `Course_Trainer__c` (junction, label "Course Trainer")
- `Course__c` Master-Detail → Course__c, required
- `Trainer__c` Lookup(User) **required**
- Apex duplicate guard: same (Course, Trainer) pair twice → error (Salesforce has no unique constraint; VR cannot query)

### 4. `Course_Device_Model__c` (junction, label "Course Device Model")
- `Course__c` Master-Detail → Course__c, required
- `Product__c` Lookup(Product2) **required**, label "Device model"
- Apex duplicate guard as above

## Enforcement — one trigger per object (house rule), thin triggers, logic in handlers

### `CourseDateTrigger` (before insert, before update) → `CourseDateHandler`
Fires when `Trainer__c`, `Date__c` or `Course__c` changed (insert: trainer set):
- **G1 approval:** `Course_Trainer__c` exists for (Course, Trainer), else `addError` on the record (measured 2026-12-31: `AuraHandledException` throws `LimitException` outside VF/Aura context, so trigger guards must use `addError`; house rule 457 applies to controller context only).
- **G2 absence:** `Absence__c` where `Absent_User__c = Trainer__c` and window covers `Date__c` (semantics above), else error.
- **G3 double-booking:** another `Course_Date__c` with same `Trainer__c` + same `Date__c` (Id != self), else error.
- **G4 past-date lock (before update only):** `Date__c < TODAY` AND `ISCHANGED(Capacity__c)` OR `ISCHANGED(Min_Participants__c)` → error (AC: "changed before the date has passed").
- **Bulkification:** collect trainer Ids / (course,trainer) pairs / (trainer,date) pairs from the whole trigger.new, then **three constant SOQLs** (Q-absence `IN :trainerIds`, Q-dates `IN :trainerIds`, Q-approvals filter in Apex). No SOQL in loops, no per-record DML. Governor risk: low; worst realistic volume (hundreds of dates) stays at 3 queries.
- **Residual race window (honest note):** two truly simultaneous saves of the same trainer+date can both pass G3. Full serialisation of concurrent writes is the SCRUM-575 booking problem (its AC names overbooking under concurrency explicitly); the 574 guard covers the normal path and 575 must not regress it.

### `CourseTrainerTrigger` / `CourseDeviceModelTrigger` (before insert, before update)
Duplicate-pair guard only; one SOQL each, bulkified. Thin triggers, logic in `CourseJunctionGuard` (shared handler).

## Permission Sets (house pattern SCRUM382/386/388 — never Profile edits)

fls-gate exemption rule applied: **required and Master-Detail fields need no `fieldPermissions` entry**; every OPTIONAL new field is listed.

### `SCRUM574_Training_Management` (training programme manager)
- objectPermissions: Create/Read/Edit/Delete on all four objects
- fieldPermissions (all fields, visible+editable; required/MD fields exempt but harmless to list — list only the settable ones): `Price__c`, `Qualification_Valid_Months__c`, `Qualification_Never_Expires__c`, `Date__c`*, `Location_Type__c`*, `Trainer__c`, `Capacity__c`*, `Min_Participants__c` (* = required → exempt, do NOT list: platform refuses fieldPermissions on required fields, measured SCRUM-505)
  → **settable list:** Course: `Qualification_Valid_Months__c`, `Qualification_Never_Expires__c`; Course_Date: `Trainer__c`, `Min_Participants__c`; junctions: none (all fields required/MD).
- **`Absence__c` read FLS** (`Absent_User__c`, `Start__c`, `End__c`): the guard runs in the acting user's FLS mode (measured SCRUM-459/505 — trigger DML/SOQL is NOT system-mode). Without this the manager's own assignment save fails with "No such column". Read-only, no Edit.
- Assign to BOTH org users: `devops-agent` CLI user and Meerwais Osmani (Test-Org), read-back via `PermissionSetAssignment` before handoff.

### `SCRUM574_Training_Viewer` (sales/service staff, trainers)
- objectPermissions: Read only, all four objects
- fieldPermissions read: `Qualification_Valid_Months__c`, `Qualification_Never_Expires__c`, `Trainer__c`, `Min_Participants__c` (the optional fields; required/MD visible via object Read)
- **NO `Absence__c` access** — PO: absence data is internal only, edit rights are manager-only; staff never trigger the guard (no Edit CRUD on Course_Date__c).
- Assign to both org users as well.

## Sharing model

- OWD for all four new objects: **Read** (Public Read Only) — precedent `Feiertag__c`. Record access is gated by object-level permission (granted only via the two PSs), so "internal only" holds without sharing rules.
- No sharing rules, no role-hierarchy changes, no impact on existing objects' OWD. **Explicitly: no sharing impact beyond the four new objects.**
- Product2/User access for the lookups: standard read, already granted org-wide in this org (Product2 is referenced by Delivered_Device__c without extra PS).

## Layouts / Tabs (repo scope)

- Classic `.layout-meta.xml` for all four objects (house tracks Classic only) + Tabs for Course__c and Course_Date__c (house pattern `force-app/main/default/tabs/`).
- Related lists on Course layout: Course Dates, Course Trainers, Course Device Models.
- ⚠️ **Befund:** Lightning record pages live in the Org, not in source control → App Builder placement is an **Org step for @devops-agent** at deploy time; Tester verifies both Classic layout and Lightning page.

## Test artefacts (PR gate, not bonus)

- `SCRUM574_CourseCatalogueTest`: positive (course+date+trainer saved, junctions) and negative (G1 unapproved trainer, G2 absence incl. open-ended, G3 same-day double-booking bulk — 200 records in one trigger invocation to prove 3-query bulkification, G4 past-date change blocked / future-date change allowed, both VRs, duplicate-junction guard).
- FLS negative probe per house pattern: user without the Management PS cannot edit Course_Date__c (runAs).

## Open decisions (non-blocking)

- [ ] None blocking implementation. One carried-forward note for SCRUM-575: if the booking flow re-validates trainer availability for the acting staff user, that user would need Absence__c read FLS — decide in 575's design, not here.

## Authoritative spec

This file. Jira comment carries decisions in short form + commit SHA only.