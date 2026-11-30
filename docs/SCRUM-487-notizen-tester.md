# SCRUM-487 — Tester notizen (Test-Org, 2026-11-30)

Verifierte Wert / Command, each line one measurement. Read this file first
after every compaction; it survives the session, the context does not.

## Session / auth
- Org: Test-Org only. `baseURL` = `resolveOrg()` from `tests/e2e/org.ts` (never a
  hardcoded host). frontdoor.jsp exchange in `globalSetup` (`auth.setup.ts`).
- Smoke gate at this round: `npm run test:e2e -- --grep "SMOKE"` -> **2 passed (17.6 s)**.
  Session healthy before the spec was touched.

## New-Lead form locators (probe, 2026-11-30, AXTree of /lightning/o/Lead/new)
`cdp('Accessibility.getFullAXTree')['nodes']` on the new-Lead form, one probe:
- `textbox "Last Name"`, `textbox "Zip/Postal Code"`, `textbox "Company"`,
  `combobox "Lead Source"`, `button "Save"`, `button "Save & New"`, `button "Cancel and close"`.
- The 5 trace fields render on the same form: `checkbox "Owner distributed automatically"`,
  `textbox "Owner region"`, `combobox "Owner Distribution"`, `combobox "Previous owner"`,
  `textbox "Date"`.
- `Company` carries `*` in this org's layout (required): a save without it shows
  `RECORDS-RECORD-EDIT-ERROR` -> "We hit a snag. Review the following fields: Name, Company"
  and creates **0 records**. Filling Company makes the save go through.
- `Lead Source` (picklist combobox): `locator.fill()` refused ("Element is not an
  <input>, <textarea> or [contenteditable]"); `combobox.click()` +
  `getByRole('option', {name:'Web'})` timed out (30 s), no option element. Not
  automatable with the role locators -> AC2's internal half stays uncovered.

## Record page (Details tab) reading
- House pattern from SCRUM-416: `div.slds-form-element` -> label text ->
  `.test-id__field-value`. Used for AC15 in the UI.

## Org state measured (2026-11-30, Test-Org)
- `SELECT COUNT() FROM Lead` -> **71**
- `SELECT COUNT() FROM Lead WHERE Owner_Distribution__c != null` -> **0** (fixtures roll back)
- `SELECT COUNT() FROM Lead WHERE OwnerId != null AND Owner_Distribution__c = null` -> **71** (all hand-owned)
- `SELECT COUNT() FROM DiscountApprovalManager__c` -> **2** (pre-existing, `Region__c` = null)
- `SELECT COUNT() FROM SalesRegionAssignment__c` -> **0**
- `SELECT COUNT() FROM Absence__c` -> **2**
- Residue check after the E2E run: `Lead WHERE LastName LIKE 'TEST-SCRUM-487-UI%'` -> **0**,
  `SalesRegionAssignment__c WHERE Region_Name__c='TEST-487-E2E'` -> **0**.

## Fixture learnings
- `Name` on `SalesRegionAssignment__c` / `DiscountApprovalManager__c` is **AutoNumber**
  (measured value `DM-0003`); `sf data create record ... Name=...` ->
  "Unable to create/update fields: Name". Rows are identified by content
  (`Region_Name__c`, `Region__c` + `Rep__c`) instead.
- Record Ids of those custom objects start with `a0E`/`a03`, not `0` -> an Id regex
  of `0[0-9A-Za-z]{14,17}` misses them; use `[0-9a-zA-Z]{15,18}`.
- `Lead` seeding via `sf data create record` is refused (FLS on `Lead.Name` for the
  CLI user, see SCRUM-494) -> the UI fixture creates the record **in the browser**.
- Roster rep used by the E2E fixture: `005WU000017tBhRYAU` (a User that is **not**
  the session user `005WU000017tEKLYA2`), so a passing Owner assertion cannot be
  the platform default `OwnerId = CreatedById`.
- Region fixture: `Region_Name__c=TEST-487-E2E`, `Postal_Areas__c=93`, lead
  `PostalCode=93001`. Created idempotently, deleted in `afterAll`.

## Verdicts measured this round
- Apex (unchanged by me, blobs identical between `e3cfff3` and the pushed head):
  `SCRUM487OwnerDistributionTest` + `SCRUM487OwnerBulkTest` +
  `SCRUM487OwnerDistributionFlsTest` -> **16 tests, 0 failures**, measured twice:
  scratch/487-reg4.json at branch head `4fb612e` and scratch/487-reg5.json at
  `e3cfff3` (both `numTestsRun=16`, `numFailures=0`, `numberComponentErrors=0`).
  (An earlier attempt, scratch/487-reg.json, ran **0** tests with 5 component
  errors: the class used `LeadId`/`CompanyName`, which do not exist on Contact.)
  Blob read-back at HEAD: `c38d358c…` / `67d67bb0…` / `d5fd94bf…` — identical.
- Playwright E2E `tests/e2e/SCRUM-487-owner-distribution.spec.ts` -> **2 passed (39.5 s)**.
  Observed in the org after the UI save: `OwnerId` = `005WU000017tBhRYAU` (not the
  creator), `Owner_Distribution__c` = `Region`, `Owner_Region__c` = `TEST-487-E2E`,
  `Owner_Distributed__c` = true, `Owner_Prev__c` empty, `Owner_Change_On__c` set,
  `PostalCode` = `93001`, `Company` = typed value, `Email/Phone/Description/Street/City/Country`
  empty, `Status` = `Open - Not Contacted`, `LeadSource` empty.

## Playwright API notes (this installed version)
- `expect(x).notToBe(...)` and `notToBeVisible()` are **not functions** -> TypeError.
  Portable forms that work: `toBe`, `toBeGreaterThan`, `toBeLessThanOrEqual`,
  `toBeNull`, `expect(count).toBe(0)` via `locator.count()`.

## CI measured
- My pushes: two earlier runs at `be3202f`/`4b2934d` came back **cancelled**
  (a push during a run cancels it). The run for the pushed head `ad0e4bf` is
  `46427865719` (`in_progress` at 13:23:14Z) - verdict read back in this file below the line.
- After the notizen push the newest run is `46428914368` (head `09a81a2`),
  `in_progress` at 14:37 - verdict read back below this line.
- A push while a run is in flight cancels that run: commit, wait for the gate,
  then push.

## Criterion numbering: the Apex class does NOT use the ticket's AC ids
Measured by reading the method bodies at head `09a81a2`; this mapping is what the
coverage table is built from. Quote it, do not re-derive it.

| class method | ticket AC | fixture / observed |
|---|---|---|
| `ac01_ohne_postalcode_zum_fallback` | AC5 (no postal -> fallback) | 1 lead, OwnerId = fallback user, reason `Ohne_Postalcode`, `Owner_Region__c` null |
| `ac02_unknown_postalcode` | AC5 (postal names no region) | same reason value `Ohne_Postalcode` |
| `ac03_und_ac04_region_distributed` | AC4 + AC6 (one region, fair split) | 6 leads, 3 colleagues, `perRep.size()==3`, `max-min<=1`, `min>=1` |
| `ac05_two_regions` | AC4 (two regions keep their own rep) | 2 leads, north/south each get their own region's rep |
| `ac10_region_ohne_eligible` | AC10 (region nobody can take -> fallback) | 2 leads -> fallback user, reason `Region_Ohne_Eligible` |
| `ac13_hand_move_marked` | AC13 | hand move marks `Owner_Distribution__c='Hand'`, `Owner_Prev__c` = previous owner, `Owner_Distributed__c=false` |
| `ac13b_hand_owner_survives_a_later_save` | AC13 (direction) | re-save keeps handOwner / 'Hand' / false (lines 432-436) |
| `ac14_without_owner_untouched` | AC14 | lead without owner is not touched |
| `ac14b_marked_population_keeps_its_owner` | AC14 (0-record gap) | `assertEquals(3, markedCount, ...)` marked rows, save changes no owner, `moved == 0` |
| `ac15_trace_date_on_every_move` | AC15 | 4 leads, every one `Owner_Change_On__c != null` inside `[saveStart-1min, saveEnd+1min]`, `assertEquals(4, traced, ...)` |
| `ac16_other_records_untouched` | AC16 | unattached `Contact` + `Account` read before/after, `LastName`/`OwnerId` unchanged; lead `Company/LastName/Street/City/PostalCode/Phone` unchanged |
| `ac03_bulk_import_never_fails` (BulkTest) | AC3 | `bulkCount = 2000` real records in one insert, all `Owner_Distribution__c='Region'`, `OwnerId != null`, `Owner_Distributed__c=true`, 3 reps |
| `ac04_multi_chunk_balance` (BulkTest) | AC6 (>200 chunks) | 450 records = at least three chunks of 200, `max-min == 1` |
| `ac17_negative_config_incomplete` / `ac17_positive_voll_granted` / `ac17_negative_fl_described` (FlsTest) | AC17 | negative + positive FLS, `System.runAs` on restricted users (the 4 PS ids looked up by name: `SCRUM487_Config_Set`, `SCRUM487_Config_Read`, `SCRUM487_Lead_Trace_Read`, `SCRUM487_Trace_System`) |

Not covered by any of the 16: ticket AC2 (Web-to-Lead source), AC7/AC8/AC9/AC10b
(absence, capacity, holidays, the no-fallback-rep half), AC11, AC12 - deferred to
SCRUM-491 by the CUT comment in `docs/SCRUM-487-design.md` (read 2026-11-29).
AC1 no-email half has no counter (see Apex notes above).


## Branch / artefacts
- Branch `feature/SCRUM-487-lead-owner-distribution`; spec pushed, head after my commits:
  `ad0e4bf` (spec only, no production file touched).
- Worktree of this round: `../wt-487t5` (remove at handoff).
- HTML report of the run: `test-report/index.html` (gitignored, not committed).
