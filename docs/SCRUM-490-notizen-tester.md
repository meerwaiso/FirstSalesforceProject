# SCRUM-490 — Tester notizen (2026-11-29)

Ticket: Bug, Prod-Org Drift Gate reddet jeden PR — `SCRUM424FirstResponseTest.ac7_wochenende_arbeitsminuten`, `Assertion Failed: AC7: Arbeitsminuten duerfen Kalenderminuten nie uebersteigen`. Blocks SCRUM-489. Assignee tester-agent, column "In Bearbeitung" (for Bugs there is no "Testen" — available transitions: Release, Zu erledigen, In Bearbeitung, In Überprüfung, Erledigt, Deployment).

## Measured (command → result)

- CI evidence, PR #213 head `394a836`, run `46297372517`, Drift Gate job `141454493463`: job prints `No component drift` then `1 test(s) fail in Prod-Org for a reason the release will not fix`; artifact `prod-validate.json` (downloaded with `gh run download 46297372517`): `checkOnly true`, 619 components, `numberComponentErrors 0`, 582 tests / 5 failures, one of them `Class.SCRUM424FirstResponseTest.ac7_wochenende_arbeitsminuten: line 276, column 1`.
- Class copies differ, md5 (`sf project retrieve start -o <org> --metadata ApexClass:SCRUM424FirstResponseTest -r scratch/490-retr/<org> -c`): Test-Org `012b482a…`, Prod-Org `925ef65c…` (289 lines — an older variant without `bhId()`/`expectedMins()`/`CreatedDate` in refresh), `origin/master` `1479852c…` (368 lines). The CI test phase runs the **repo's** sources (line 276 matches master's copy), not the org's deployed copy.
- `sf apex run test -o Test-Org -l RunSpecifiedTests -t SCRUM424FirstResponseTest`: 9 tests, 9 pass, failRate 0% — ac7 green in Test-Org on master's variant.
- Probe (temporary `System.assert(erwartet7 > kalender7, …)` with the numbers in the message, deployed to Test-Org, **never committed**): `E7=2520 K7=2520 SPAN=151200000` (= exactly 2520 min, no remainder) → in Test-Org the fixture timestamps land on the same minute lattice.
- Anonymous-Apex probe in both orgs (`scratch/490-ac7probe.apex`, `sf apex run -o <org> --file …`): `HAS_DEFAULT_BH=true` in both; `KALENDER=2520 GRID=2520 WITHIN=2520 EXPECTED_VS_KALENDER=true` in both for an exact 2520-min span. Prod-Org running user `devops-agent@cline.de` is `(GMT-08:00) America/Los_Angeles`, Test-Org `devops-agent@cline.test` `(GMT+01:00) Europe/Berlin`.
- `SELECT MondayUser … FROM BusinessHours` → `No such column 'MondayUser' on entity 'BusinessHours'` (BusinessHours is not SOQL-selectable by those names; use `BusinessHours.isWithin` instead — `BusinessHours.getBusinessHours(Id)` does not exist, compile error at `Line 7`).

## Cause (as reached, one sentence)

`expectedMins` counts on the minute **grid** (`von, von+1min, … < bis` ⇒ `ceil(span/60s)`), the boundary compared it against a **truncated** calendar count `(Integer)(spanMs/60000)` = `floor(span/60s)`. Whenever the fixture span carries a sub-minute remainder, expected = kalender + 1 and the boundary assertion fires — a test-lattice artifact, not production behaviour. Test-Org's timestamps happened to land on the lattice (SPAN exact, measured); Prod-Org's CI run did not, hence red on every PR since 23.09.

## Fix on branch fix/SCRUM-490-firstresponse-ac7 (test artefact only)

- `minuteSteps(von, bis)` = the grid expectedMins already steps over; ac7's calendar bound now uses it (ONE grid).
- ac7's boundary now asserts the value the **implementation wrote** (`First_Response_Working_Mins__c`) against that grid — the old form compared the test's own expectation against itself.
- new `@isTest ac7b_lattice_independenz`: exact and exact+1s span, asserts the boundary holds on both lattices and that the truncation artifact is ≤ 1 minute (larger gaps stay red).
- nothing else touched: no production class, no metadata, no Permission Set, no Profile.

## Verdict on the fix (measured, head 4ca2ee9)

- `scripts/apex-gate.sh --base origin/master --tests SCRUM424FirstResponseTest` → **APEX GATE: green — validate, in sync, run.**
  - stage 1 VALIDATE 10/10 tests, 0 component errors, 75% coverage rule ok
  - stage 2 IN SYNC after `sf project deploy start -o Test-Org -d force-app/main/default/classes/SCRUM424FirstResponseTest.cls --test-level RunSpecifiedTests --tests SCRUM424FirstResponseTest` (the first gate run reddened stage 2 with "Test-Org holds a different version" — deploy first, that is the gate's own instruction)
  - stage 3 RUN: Test Run Id `707WU00001XLunV`, Tests Ran 10 (ac1..ac9 + ac7b), Pass Rate 100%, Fail Rate 0%, Test Total Time 38561 ms, Org Wide Coverage 69%, Org Id `00DWU00000oibVJ2AY`
- Artifacts (junit, json, coverage, test-result.txt) copied to `cache/apex-reports/SCRUM-490/` — never committed.
- Attempted Prod measurement `scripts/ci-prod-validate.sh --org Prod-Org --source-dir scratch/probe490 --test-level RunLocalTests` died on its own call: `code: NothingToDeploy`, "no verdict — the validation never started". A scratch copy is not a source dir the CLI reads; not an org finding. The Prod half is measured by CI instead: run `46303338082` (PR #214, head `4ca2ee9`), Drift Gate job `141472995230` — pending when last read, 4/5 other jobs pass.

## Still owed

- CI verdict on this head: Prod-Org Drift Gate has to print `No component drift` and no ac7 failure. Not yet measured.
- Architect approval on PR #214 before merge; after the merge the class has to be redeployed to Prod-Org (Prod still holds the 289-line September variant, md5 `925ef65c…`).
