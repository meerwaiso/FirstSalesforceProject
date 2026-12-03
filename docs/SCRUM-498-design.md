# SCRUM-498 — ADR-15 decision card: the two links on the duplicate card

Status: decided 2026-12-03, ADR-15. This is the PO's card (two links per pair record,
colleague gets the routes) reduced to metadata decisions — the links were already
live in Test-Org (24228 read-back), the question is only how the PO's session gets them.

## Decision 1 — both routes are metadata, no Apex, no new fields

- **AppPage** `OpportunityDetail`-style object name **`Duplikat_Detail_View`** —
  content measured from Test-Org (Architect 24235 re-measured):
  `layoutType: Blank` (NOT Full — my 24228 read said Full),
  `includeNewHeader: true`,  `openType: replaceTab`, `scope: custom:cee020300000000000` (measured — see Decision 2),
  `standardFilters: false`, `standardDateFilters: false`, **no object parameter**.
  `standardDateFilters` is a metadata field; a SOQL `standardDateFilters` on `AppPage`
  answers 0 rows for all live pages — do not query with it.
- **Custom Link** record on `Account` — two records
  `Account.Opportunity_Duplicate_Detail` / `Account.Account_Duplicate_Hierarchie`
  (former 24228 said 3, 404 on retrieve), both `linkType: url`,
  `openType: replaceTab`, https targets. **`Account_Duplicate_Actions` does not exist.**
- No new fields → no Permission Set changes; visibility via
  **`SCRUM497_DuplikateViewer`** read-back (Test-Org, uos account
  `000A97500000602001`, 1 link each).

## Decision 2 — host namespace (the real blocker, already resolved)

`Duplikat_Detail_View` belongs to the `cmp` namespace `cee020300000000000`
(measured 24217: the page renders in the cee02030... cmp session; the
`000011300000000000` variant does not). Any future AppPage must ship
`scope: "custom:cee020300000000000"` — a mismatch makes the card link to a page
that does not open, silently.

## Decision 3 — controller entry point (kept)

The 3-argument `AccountDuplicateController.precheck` stays in the shipped signature
(the master blob at 915817c has only the 3-arg version; 4-arg was not in it —
corrected 24235). The PO creates the new Account via `lightning/uiRecordApi` itself;
the save path is the ADR-15 `createRecord` (see SCRUM-497 design).

## Decision 4 — session verification (the Tester's measurement)

Both routes must open in a session that holds **no** Permission Set
(measured: 24217 cee02030 cmp session, 24218 000011300000000000 session) —
if a route only opens for the administering session, reject.

## Verification owed (numbers for the table)

- card offers links **2 of 2** in the PO's session (uos pair family)
- both routes open **2 of 2** in the non-admin cmp session `cee020300000000000`
- Prod numbers: the re-release round (branch feature/SCRUM-497-adr15-createpath)
