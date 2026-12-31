# SCRUM-576 — Cancellation fees with configurable policy and manager waiver — Architecture Design

Author: architect-agent · Base: origin/master @ d72aae8 (SCRUM-574+575 merged) · 2026-12-31

## Goal

Calculate a cancellation fee per booking cancellation from working-day tiers (free / half / full), exclude public holidays, snapshot the policy terms at cancellation time so later adjustments never alter past fees, support manager waiver with mandatory reason, and keep company-initiated cancellations and substitutes free.

## ADR — Apex over Flow

Tier calculation needs holiday lookups, date arithmetic, config snapshotting and a system-created fee record on a status transition — branching + bulk + system-mode logic → **Apex trigger + services**, house default. No Flow.

## ADR — House patterns reused (verified against origin/master @ d72aae8)

1. **Singleton config object, house SCRUM-509 pattern** (`Discount_Approval_Config__c`: "Singleton-Konfiguration … Genau ein Datensatz (Trigger-Validierung)", OWD Private, gepflegt im App-UI). New `Training_Fee_Policy__c` singleton: runtime-editable by managers (PO: "Edit policy parameters: manager or admin only"), history protected by snapshots — NOT a Custom Metadata Type, because MDT changes need a deploy, which is not a manager action.
2. **Holidays: existing `Feiertag__c`** (SCRUM-550; fields `Bezeichnung__c`, `Datum__c`; OWD Read; gepflegt via SCRUM550_Innendienst). Reused read-only for working-day exclusion. Query in **SYSTEM_MODE** (house 506): booking staff may lack object access to Feiertag__c. Operational dependency: the holiday list must be maintained — a missing holiday shifts tiers (documented for the Tester).
3. **System-created records via SYSTEM_MODE DML** (house 506/575): the fee record is inserted by the trigger path with `Database.insert(..., AccessLevel.SYSTEM_MODE)` — booking staff have no Create on the fee object and the trigger must not fail for them.
4. **System-managed field guards** (house 575 `Requested_At__c` pattern): fee amount, base price and snapshot fields are system-set; user edits blocked by before-update guard (addError).
5. **Inheritance from 575**: Ruling 1 (company-initiated cancellations are free, nobody demoted) and Ruling 2 (account-owner visibility via assignment list, an org step at release) carry over; 576 adds no sharing mechanism.

## Data model

### 1. `Training_Fee_Policy__c` (label "Training Fee Policy", singleton)
- nameField: AutoNumber `POL-{0000}`
- `Free_Threshold_Working_Days__c` Number(3,0) default 10 — N ≥ threshold → free
- `Half_Threshold_Working_Days__c` Number(3,0) default 3 — N ≤ threshold → full; otherwise half
- `Half_Percent__c` Number(4,1) default 50
- `Full_Percent__c` Number(4,1) default 100
- OWD **Private** (house 509); edit via the Management PS; read by the fee trigger in SYSTEM_MODE.
- Trigger guard: second insert → addError; delete → addError ("the policy record must exist" — every cancellation needs it).

### 2. `Booking__c` extension (575 object, one field)
- `Cancellation_Reason__c` Picklist **optional, default `Customer`**: values `Customer`, `Company`, `Substitution` (GVS `SCRUM576_Cancellation_Reason`). Set by staff in the same save that flips Status to Cancelled. Company → AC5 free; Substitution → AC4 free; Customer → tier calculation. Unmarked cancellations charge per tier (safe default — the fee only ever goes up unless staff state a reason).

### 3. `Cancellation_Fee__c` (label "Cancellation Fee")
- nameField: AutoNumber `CFE-{0000}`
- `Booking__c` Lookup **required** (PO: "no PII beyond the booking reference")
- `Course_Date__c` Lookup(Course_Date__c) **required** — denormalised for 581 reporting (avoids two-level traversal)
- `Remaining_Working_Days__c` Number(4,0) — calculated N at cancellation
- Snapshot fields (copied at creation, AC2): `Policy_Free_Threshold__c`, `Policy_Half_Threshold__c` (Number), `Policy_Half_Percent__c`, `Policy_Full_Percent__c` (Number), `Base_Price__c` Currency(12,2) — from `Course__c.Price__c` at cancellation time
- `Cancellation_Reason__c` Picklist (snapshot of the booking's value; same GVS)
- `Fee_Amount__c` Currency(12,2) — calculated once: 0 for Company/Substitution, else Base_Price × percent/100 (scale 2)
- `Calculated_At__c` DateTime (system)
- Waiver: `Waived__c` Checkbox, `Waiver_Reason__c` Text(500), `Waiver_Manager__c` Lookup(User) — VR `SCRUM576_Waiver_Reason_Rule`: `Waived__c && BLANKVALUE(Waiver_Reason__c, "") == ""` → error "Waiver requires a reason" (AC3). Manager identity auto-set by trigger (below). The calculated amount is NEVER zeroed by waiver — `Waived__c` gates the charge, the audit trail keeps what would have been charged (581 can report waived amounts separately).
- `Substitute_Booking__c` Lookup(Booking__c) optional — audit link set when the substitute arrives later; guard: linked booking must be on the fee's `Course_Date__c`.
- OWD **ReadWrite** ("same visibility as bookings", house 575 precedent); record access gated by object permission (PSs below), amounts additionally behind field FLS.

## Working-day rule (EXACT — the Tester verifies this definition, so it is stated once)

**N = number of working days d with cancellationDate < d < courseDate** (strictly between; cancellation day and course day do NOT count). Working day = Mon–Fri and `Datum__c` not present in `Feiertag__c`. Tiers with policy parameters:
- N ≥ Free_Threshold (10) → **free** ("up to ten working days before")
- N ≤ Half_Threshold (3) → **full** ("within the last three working days")
- otherwise (4–9) → **half**
Edge cases: cancellation on/after the course date → N = 0 → full. Cancellation day being a weekend/holiday does not change N (only the days BETWEEN are counted). Implementation: one Feiertag query over the whole date range (SYSTEM_MODE), then Apex date arithmetic — no SOQL in loops; a ≤ 30-day loop per booking is trivially bulk-safe.

## Enforcement — triggers (house rule: one trigger per object)

### `BookingTrigger` (575) — extended after-update
The existing after-update block already collects transitions into Cancelled for promotion. Same event additionally calls `CancellationFeeService.createFees(cancelledBookings)`:
- queries (all SYSTEM_MODE): bookings→courses→prices (one), policy singleton (one), holidays (one); constant per event.
- fee insert via `Database.insert(..., SYSTEM_MODE)` (house 506) — works for staff without fee-object access.
- Recursion: fee insert does not re-fire BookingTrigger. Promotion (575) and fee creation are independent reactions to the same transition; a cancelled booking is never promoted (Cancelled is terminal), so no interaction.
- **Migration note (582):** the hook is after-UPDATE (transition). Rows migrated already-Cancelled (explicit Status on insert, 575 seam) fire NO transition → no fee records for history. That is the desired behaviour ("must not trigger anything for things that are long over"); if 582 must import historical fees, it creates them explicitly with historical snapshots — decided in 582, not here.

### `CancellationFeeTrigger` (new)
- **before insert:** nothing user-facing (creation is system-path).
- **before update:**
  - System-managed guard: `Fee_Amount__c`, `Base_Price__c`, snapshot fields, `Remaining_Working_Days__c`, `Calculated_At__c`, `Booking__c`, `Course_Date__c`, `Cancellation_Reason__c` changed by a user → addError (house 575 pattern).
  - Waiver manager auto-set: `Waived__c` flips to true and `Waiver_Manager__c` is blank → set to `UserInfo.getUserId()` (AC3 "stores the manager").
  - Substitute guard: `Substitute_Booking__c` changed → query the linked booking; its `Course_Date__c` must equal the fee's date → else addError.

### `TrainingFeePolicyTrigger` (new)
- before insert: count existing → any existing record → addError (singleton, house 509).
- before delete: addError (policy must exist).

## Permission Sets (house pattern; never Profile edits)

fls-gate rule: required/MD fields need no entries; PO line "fee amounts are business confidential — not visible to trainers or general staff" drives the split.

### `SCRUM576_Fee_Management` (574 Management group)
- `Cancellation_Fee__c`: Read/Edit (+ Create? NO — creation is system-path via SYSTEM_MODE; keep minimal), ALL fields editable (amounts, waiver, snapshots).
- `Training_Fee_Policy__c`: Read/Create/Edit (singleton seeding + parameter maintenance).
- NO Feiertag access needed (fee service reads it in SYSTEM_MODE).

### `SCRUM576_Fee_Viewer` (booking staff AND account team — one set for both groups, per ruling 25224)
- `Cancellation_Fee__c`: Read only.
- fieldPermissions **read**: `Booking__c` ref, `Course_Date__c`, `Remaining_Working_Days__c`, `Cancellation_Reason__c`, `Waived__c`, `Calculated_At__c`, **`Fee_Amount__c`, `Base_Price__c`** (amounts FLIPPED IN by PO ruling 25224 — the people carrying the customer conversation see what the customer is charged); **edit**: `Substitute_Booking__c` (the audit link staff set when a substitute arrives).
- fieldPermissions **absent (by design, unchanged by the ruling)**: all `Policy_*` snapshot fields (internal policy terms, not the customer-facing amount), `Waiver_Reason__c`, `Waiver_Manager__c` (waiver justification stays management-only — the ruling flips AMOUNTS only).
- **Trainers get NO fee object access** (ruling 25224: "Trainers and other general staff must not see amounts"; PO role line 25197 lists booking staff, account team, manager — not trainers). Trainer users are NOT in the Fee_Viewer assignment list.

### Assignment (the boundary lives here — see ruling section)
Test-Org: both PSs to BOTH org users (house rule: devops-agent CLI user + Meerwais Osmani), read-back via PermissionSetAssignment before handoff. Prod: Management → 574 management group; **Fee_Viewer → booking staff + account team ONLY** (the assignment list is what enforces "trainers and general staff see no amounts" — DevOps release step; account owners follow 575 Ruling 2).

## Sharing model

- `Cancellation_Fee__c` OWD ReadWrite (same as bookings); `Training_Fee_Policy__c` OWD Private (house 509). No sharing rules, no role-hierarchy changes, no impact on existing objects. **Explicitly: no sharing impact beyond the two new objects.** Account-owner visibility inherits 575 Ruling 2 (assignment list at release).

## PO-Ruling 25224 (binding — folded in 2026-12-31, supersedes the former interpretation flag)

The ruling flips amount visibility: **booking staff and the account team may see the fee amounts** on fee records (they carry the customer conversation; hiding amounts would force a manager escalation for every fee question). **Trainers and other general staff must not see amounts.** Management sees everything for 581 reporting. The PS shape achieving the boundary is the Architect's call; "the requirement is the boundary, not the mechanism."

**Design call — one viewer set for both groups, boundary via assignment list:** `SCRUM576_Fee_Viewer` carries the amount fields (`Fee_Amount__c`, `Base_Price__c` read) and is assigned to booking staff AND account team only; trainers and general staff get no fee PS at all, so they see no record and no amount. Two separate sets (staff / account team) were considered and rejected: they would carry identical fee access, and the boundary is group membership, which the assignment list already enforces — splitting the metadata would add maintenance without adding boundary.

**Honest scoping note (documented deviation from the letter of the ruling):** the ruling says "fee records of bookings for THEIR OWN ACCOUNTS". Salesforce field-level security is all-or-nothing per field — a PS cannot express "amounts only on records of my accounts". The strict per-account variant would require flipping the fee object to OWD Private plus an Apex-managed-sharing subsystem (share rows to booker/account owner/account team at fee creation, maintenance on owner change, and a separate management visibility mechanism — because under Private OWD object permission alone grants no record access). That also contradicts PO line 25197 ("Read fees and cancellations: booking staff, account team, manager" — broad read), since under Private OWD staff would lose record access to fees of accounts they are not part of. The reconcilable reading — and what this design builds — is: broad fee-record read for the groups of 25197, amounts for the conversation carriers per 25224, amounts denied to everyone outside the sets. Consequence to accept or escalate: staff/account-team PS holders see amounts on ALL fee records they can access, not only their own accounts' records. If the PO wants the strict per-account boundary after all, that is a design revision with the sharing subsystem (own ticket), not an FLS tweak — flagged here so nobody discovers it later as a surprise.

## Layouts / Tabs (repo scope)

- Classic layouts + tabs for `Cancellation_Fee__c` and `Training_Fee_Policy__c` (policy layout is the manager maintenance UI, house 509 "App-UI").
- `Booking__c` layout gains `Cancellation_Reason__c`.
- Course_Date layout: related list "Cancellation Fees" (columns: `Cancellation_Reason__c`, `Fee_Amount__c`, `Waived__c`) — include; the amount column is visible to Fee_Viewer holders per ruling 25224 (field FLS still gates the Policy/Waiver fields, which are not columns here).
- ⚠️ Lightning pages are not in source control → App Builder placement is an **Org step for @devops-agent** (574/575 precedent; Classic fallback renders until then).

## Test artefacts (PR gate, not bonus)

`SCRUM576_CancellationFeeTest` (house 574/575 shape: @testSetup fixtures in own transaction, business DML inside runAs, timestamped usernames, no fixed addresses in SOQL):
- **AC1 tiers:** N=10 → 0; N=9 → half; N=4/N=3 boundary pair → half/full per threshold; N=0 (day of) → full; cancellation after course → full. Holiday exclusion: Feiertag record inside the window reduces N by exactly 1 (assert tier change). Weekend exclusion covered by construction (Mon-cancel→next-Mon-course spans a weekend).
- **AC2 snapshot:** create fee, then change policy (10→15, 50→60) and Course price → existing fee record's amount/thresholds/price UNCHANGED (re-query assert).
- **AC3 waiver:** waived without reason → VR error; with reason → saved; Waiver_Manager__c auto-set to the editing user; amount NOT zeroed.
- **AC4 substitution:** reason=Substitution → Fee_Amount 0; substitute link on a booking of ANOTHER date → guard error; valid link → saved.
- **AC5 company:** reason=Company → Fee_Amount 0 (even at N=0).
- System-managed guard: manager edits Fee_Amount__c → addError.
- Singleton: second policy insert → addError; policy delete → addError.
- Bulk: 200 cancellations in one trigger run → constant query count asserted (house 574/575 pattern), 200 fee records created.
- FLS negative (describe-based per 575 measurement — runAs does not enforce object perms in test context): Fee_Viewer user — `Fee_Amount__c` and `Base_Price__c` ACCESSIBLE (ruling 25224 flip), `Policy_*` snapshot fields and `Waiver_Reason__c`/`Waiver_Manager__c` still NOT accessible; user without any fee PS — object not accessible at all.

## Open decisions (non-blocking)

- [x] Amount visibility — RESOLVED by PO ruling 25224 (folded in above; former interpretation flag superseded).
- [ ] Strict per-account amount scoping (the "own accounts" letter of 25224) — NOT built: FLS cannot express it; would need OWD Private + Apex-managed sharing and contradicts 25197's broad-read line. If the PO wants it, it is its own ticket. Default: accept the documented group-level boundary.
- [ ] Historical fee import for 582 (migration seam documented above) — decided in 582.

## Forward notes for the queue

- **577:** company-initiated DATE cancellation (viability/rebooking) cancels bookings with reason=Company → fees 0 automatically via this design; rebooking offers then ride 575's notification shape.
- **578:** closed-date result correction is a separate mechanism (field history / audit per addendum) — fee records stay untouched by attendance corrections.
- **581:** aggregates Fee_Amount__c (non-waived = revenue; waived reported separately); account attribution via Booking→Contact→Account or denormalise Account__c then if reports need it.
- **582:** migrated cancellations fire no fee records (no update transition) — see migration note.

## Authoritative spec

This file. Jira comment carries decisions in short form + commit SHA only.