# SCRUM-575 — Booking with automatic waitlist promotion — Architecture Design

Author: architect-agent · Base: origin/master @ 1139437 (SCRUM-574 merged) · 2026-12-31

## Goal

Book a person from a customer account onto a course date; when the date is full the request goes onto a FIFO waiting list; cancellations or capacity increases promote automatically, in order, with notification — and a date can never be overbooked, even under simultaneous booking.

## ADR — Apex over Flow

Promotion is a cross-record recount under row locks (capacity vs booked count, FIFO selection, multi-promotion) with recursion boundaries and system notifications. Branching + bulk + concurrency logic → **Apex trigger + services**, house default. No Flow.

## ADR — House patterns reused (verified against origin/master @ 1139437)

1. **Concurrency (AC4): pessimistic row lock, house SCRUM-566 pattern.** `LagerBestandService` serialises concurrent stock bookings with `SELECT ... FOR UPDATE` on the affected rows, lock order sorted by Id (deadlock minimisation), plus a static flag to let system paths bypass a guard. 575 transfers this shape 1:1 to the course date: every status decision (book vs wait, promotion) locks the `Course_Date__c` row(s) first, then recounts. Two simultaneous bookings of the last place serialise on the date row: the second transaction counts the first one's committed booking and lands on Waiting. **Honest limit:** Apex tests run in one transaction — the sequential saturation (last place taken → next request waits) is testable and tested; a true two-session race is platform lock behaviour, verified by the lock design and optionally by a two-session E2E, never by a single-transaction assert.
2. **Notification (AC2): house SCRUM-553 shape.** `DemoReservationNotifier`: in-app = FeedItem on the recipient's user feed, email = inline `Messaging.SingleEmailMessage` (no EmailTemplate directory in this repo), email-limit check before sending (no hard fail when spent), recipients collected in bulk and deduplicated per user, queries/writes in SYSTEM_MODE, `@TestVisible sentInTest` seam so tests assert "who was notified" (email rows are not verifiable in Test-Org, house 537). 575 ships `BookingPromotionNotifier` copying that shape — the 553 class is not refactored across tickets.
3. **Recipient of the notification:** the user brief says "whoever made that booking should hear about it" and the AC says "notifies the original booker" — read as: the staff member who created the promoted (originally waiting) booking, i.e. `Booking__c.CreatedById`. Stated interpretation; PO may correct (non-blocking).
4. **Person = Contact.** "Book people from a customer account"; 578 speaks of a person changing employer — that is a Contact with AccountId. No new person object.
5. **574-carried decision (from the 574 handoff note):** booking does NOT re-validate trainer availability — the date's trainer is fixed at assignment time (574 guards G1–G3), booking only consumes a place. Therefore booking staff need **no** Absence__c FLS. Decision recorded here so 575 does not silently reopen it.

## Data model

### `Booking__c` (label "Course Booking", plural "Bookings")
- nameField: AutoNumber `BKG-{0000}` (house pattern)
- `Course_Date__c` Lookup(Course_Date__c) **required** — NOT master-detail: bookings must outlive date edits and feed 578 attendance / 581 reporting; cascade delete would destroy history. Related list on the (custom) Course_Date page renders with a lookup (house 553/568 measurement).
- `Contact__c` Lookup(Contact) **required=false in metadata + Apex null-guard** (house 564/574 pattern) — reason: a required field refuses `fieldPermissions` (measured SCRUM-505), and the contact lookup is THE PII gate (PO: participant name/email visible only to booking staff, assigned trainer, account team). An FLS entry is only possible on a non-required field.
- `Status__c` Picklist **required**: `Booked`, `Waiting`, `Cancelled`. Transitions: staff cancel (Booked/Waiting → Cancelled); promotion (Waiting → Booked) is **system-only** — a user-driven Waiting→Booked is blocked by guard (overbooking vector).
- `Requested_At__c` DateTime **required, system-set** on insert (`Datetime.now()`), user edits blocked by guard. FIFO order = `Requested_At__c`, tie-break `Id` (documented as "earliest request time, then higher Id" — never "newest", house SCRUM-476 lesson). The PO comment proposed the request timestamp explicitly; it also gives 582 a migration-controllable order.
- OWD: **ReadWrite** (house `Demo_Reservation__c` precedent, internal-only operational object). No customer-facing sharing (org has none). Access is gated by object-level permission (the two PSs below), so "not to other internal users" holds for the record itself; participant identity additionally behind Contact__c FLS.

### No changes to 574 objects — except one trigger event
`CourseDateTrigger` (574) gains an **after update** event for capacity increases (AC3: "bigger room" promotes). House rule one-trigger-per-object → the existing trigger file is extended, logic stays in the handler/service.

## Enforcement — `BookingTrigger` (before insert, before update, after update) → `BookingHandler` + `BookingPromotionService`

**before insert:**
- Contact__c null → addError. Requested_At__c = now (if blank).
- Status decision under lock: `SELECT Id, Capacity__c, Date__c FROM Course_Date__c WHERE Id IN :dateIds ORDER BY Id FOR UPDATE` (house 566 lock order), count Booked per date (one aggregate query), capacity from the locked rows: booked < capacity → Booked, else → Waiting.
- **Migration seam (582):** an explicitly provided Status__c on insert is respected, not recomputed — migrated historical bookings keep their real status. Live bookings leave it blank.

**before update:**
- Requested_At__c changed → addError (system-managed).
- Status Waiting → Booked outside a promotion run (static `isPromoting` flag, house LagerBestandService pattern) → addError.
- Course_Date__c changed → recompute status on the new date (same lock path).
- Cancel (→ Cancelled) allowed for staff.

**after update (recursion boundary):**
- React ONLY to transitions into Cancelled (old ≠ Cancelled, new = Cancelled). Promotion's Waiting→Booked writes therefore never re-trigger promotion — no static flag needed for trigger re-entry, the transition set is the boundary.
- Affected dates → `BookingPromotionService.promote(dateIds)`.

**`BookingPromotionService.promote(dateIds)`:**
- Skip dates with `Date__c < TODAY` (no promotion for passed dates — also the 582 migration guard).
- Lock date rows FOR UPDATE (sorted Id) → recount Booked → free = capacity − booked.
- Waiting bookings per date ordered `Requested_At__c, Id` → promote the first `free` per date (single bulk update).
- Multi-promotion (AC3): several cancellations in one transaction group per date and promote that many in order; capacity increase (CourseDateTrigger after update, Capacity__c raised) calls the same service for that date.
- Governor: per trigger event ≤ 5 constant queries (lock, capacity/date read, booked aggregate, waiting list, notification targets), no SOQL in loops, one DML. Proven by a 200-booking bulk test (house 574 pattern).

**`BookingPromotionNotifier`:** FeedItem + email per promoted booking's CreatedById, deduplicated per user, SYSTEM_MODE, email-limit check, `@TestVisible sentInTest` (house 553 shape).

## Permission Sets (house 574 pattern — Management/Viewer pair; never Profile edits)

fls-gate rule applied: required fields (Course_Date__c, Status__c, Requested_At__c) are FLS-exempt; **only Contact__c needs entries** (the PII gate).

### `SCRUM575_Booking_Staff` (sales/service staff — the booking group)
- objectPermissions: Booking__c Create/Read/Edit (no Delete — cancellation is a status)
- fieldPermissions: Contact__c read+edit
- Assign (Test-Org) to BOTH org users: devops-agent CLI user + Meerwais Osmani; read-back via PermissionSetAssignment before handoff. Prod assignment list = PO/DevOps step.

### `SCRUM575_Booking_Viewer` (assigned trainer + customer account team)
- objectPermissions: Booking__c Read only
- fieldPermissions: Contact__c read (names visible, per PO: trainer and account team see who is booked)
- No Create/Edit: a trainer must not create or cancel bookings (PO role line).
- Same both-user assignment rule in Test-Org.

**No Absence__c access for either PS** (decision 5 above).

## Sharing model

- Booking__c OWD ReadWrite; object access only via the two PSs. No sharing rules, no role-hierarchy changes, no impact on existing objects' OWD. **Explicitly: no sharing impact beyond Booking__c.**
- Account-owner visibility ("bookings must be visible to the owner of the customer account"): satisfied for owners who are in the staff/viewer assignment groups (sales/service). An account owner OUTSIDE those groups sees nothing — flagged as an open item below, PO/DevOps assignment decision.

## Layouts / Tabs (repo scope)

- Classic layout `Booking__c-Course Booking Layout` (Contact__c, Status__c, Requested_At__c, Course_Date__c) + tab.
- Course_Date layout gains a related list "Bookings" with columns Contact__c, Status__c, Requested_At__c — **no AutoNumber Name column** (invalid in RL columns, measured 574).
- ⚠️ Lightning record pages are not in source control → App Builder placement is an **Org step for @devops-agent** at deploy (574 precedent: Classic fallback renders until then).

## Test artefacts (PR gate, not bonus)

`SCRUM575_BookingWaitlistTest` (house 574 shape: @testSetup for users/PS/setup-DML in own transaction, business DML inside runAs):
- AC1: capacity 2, three bookings → two Booked, the third Waiting; FIFO order asserted on Requested_At.
- AC2: cancel the Booked one → first Waiting promoted (Status Booked) + `sentInTest` contains the original booker's user id.
- AC3: two cancellations in one transaction → two promotions in order; capacity increase 2→4 on a full date → two promote.
- AC4 (sequential saturation): last place taken → next request Waiting (lock path exercised); true two-session race documented as platform-lock behaviour, not a single-transaction assert.
- AC5: related-list columns present (layout) + booked and waiting counts per date.
- Guards: Requested_At edit blocked; user Waiting→Booked blocked; null Contact blocked; migration seam (explicit status respected); past-date promotion suppressed.
- FLS negative (house pattern): runAs user without either PS — Booking__c invisible; Viewer-only user sees Contact__c name but cannot create/cancel.
- Bulk: 200 bookings in one trigger run, query count asserted (house 574 pattern).

## Open decisions (non-blocking)

- [ ] **Capacity decrease below the booked count**: not covered by any AC; the promotion service does NOT demote anyone. Proposed default for PO: block a capacity decrease below current Booked count (guard), or accept the overbooked state deliberately. Decide in 576/577 or a follow-up — 575 ships without demotion.
- [ ] **Account owner outside the PS groups**: sees no bookings. If the PO wants every account owner to see their customers' bookings, the assignment list (not the design) must include them — DevOps/PO step at Prod release.
- [ ] Notification recipient interpretation (CreatedById = the staff booker) — PO may correct; the notifier seam makes a recipient change a one-line test change.

## Forward notes for the queue

- **576:** cancellation is `Booking__c.Status__c → Cancelled`; fee tiers hook into that transition; `Feiertag__c` (SCRUM-550) exists for working days.
- **578:** attendance hangs off `Booking__c` (the person–date link); the addendum's visibility split (sales see qualification, never failure/no-show) lands on 578's objects, not on Booking__c.
- **580:** "already booked on a refresher → suppress reminder" = query Booking__c for a future date of a refresher course for that Contact.
- **582:** migration must set Status__c explicitly (seam above) and Requested_At__c to historical values; past-date suppression keeps notifications/reminders silent for history.

## Authoritative spec

This file. Jira comment carries decisions in short form + commit SHA only.