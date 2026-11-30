# SCRUM-493 — Tester notizen (2026-11-30)

Bug: Prod-Org Drift Gate red on `SCRUM477StageDaysReadTest.agedOpenDeal_showsTheAgedDays_andAStageChangeRestartsThem`. Board: In Bearbeitung / tester-agent (set by @architect-agent). Blocks SCRUM-487; Relates SCRUM-477, SCRUM-490 (same defect class, already fixed), SCRUM-492.

## Measured

- CI evidence (the Architect's, then mine): Drift Gate job `141701880018`, run `46375478270` at 2026-11-30T07:40:03Z → `No component drift`, 4 warnings (SCRUM410 ×3 `ContactLeftGuardTrigger`, SCRUM449 `ac7_closedLost_cleared`), 1 error: the T2 precondition `Assertion Failed: T2 precondition: the expectation is derived from the date the test set, relative to the run day`.
- Class on master: `force-app/main/default/classes/SCRUM477StageDaysReadTest.cls`, 208 lines, region at lines 94–104. Old form: `Datetime anchor = Datetime.now().addDays(-40); ... Integer expectedAged = anchor.date().daysBetween(Date.today()); System.assertEquals(40, expectedAged, ...)`.
- Why it is date-dependent, read out of the two Apex calls: `Datetime.now().date()` extracts the date on the GMT side; `Date.today()` is user-local. Prod session user is `(GMT-08:00) America/Los_Angeles` (measured in the SCRUM-490 probe: `devops-agent@cline.de`), Test-Org user `(GMT+01:00) Europe/Berlin`. Validation at 07:55:53Z → local day is one day behind the GMT day → 41 instead of 40 in Prod, 40 in Test-Org.

## Fix (test artefact only, one file)

- Anchor pinned to the DAY the test names, at noon: `Date agedDay = Date.today().addDays(-40); Datetime anchor = (Datetime) agedDay; anchor = anchor.addHours(12);` — noon keeps the round trip on `agedDay` for both org timezones measured (−8 → 04:00 local same day, +1 → 13:00 local same day).
- Expectation read back from the record: `expectedAged = old.CreatedDate.date().daysBetween(Date.today())` — both sides user-local, so the frame matches the formula's frame.
- The round trip is asserted (`assertEquals(agedDay, old.CreatedDate.date(), ...)`) and `assertEquals(40, expectedAged, ...)` stays: a round trip that lands on another day makes it 39/41 and reddens the line. Nothing deleted, no `if`-guarded assertion.

## Owed

- Gate in Test-Org: `scripts/apex-gate.sh --base origin/master --tests SCRUM477StageDaysReadTest` (deploy first, stage 2 says so).
- CI on this head: Prod-Org Drift Gate must print `No component drift` and drop this failure — expected 4 warnings left, 0 errors.
- Gate bookkeeping (NOT mine): the reviewed line for `ci/prod-known-test-failures.txt` naming this test belongs to its own ticket (SCRUM-492 is the stale SCRUM-490 line); editing `ci/` is the user's decision per AGENTS.md.
