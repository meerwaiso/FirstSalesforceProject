# SCRUM-502 — the duplicate warning follows each rule, not the org

Branch: `feature/SCRUM-502-warning-per-rule`, cut fresh from `origin/master` (e8dc2b0, merge c0819d2, tag
`release/2026-12-03-SCRUM-497`). Nothing from SCRUM-497's merged branch is carried over; the ADR-15 work is
referenced here but re-implemented on this branch.

## Goal

Every probable duplicate the PO defined (Rule A name-similar + same BillingCity, Rule B identical Website) produces
exactly one warning on the shipped entry point, in both orgs, and the decision follows the **rule**, not the org.

## ADR-16 — the entry point owns the warning for every rule; the org switch is deleted

Master ships the ADR-14 shape: `lwc/customercreate/customercreate.js` computes `platformAlerts` from
`window.location.origin` against a hand-kept list of org record ids (4 hits on master) and, when true, suppresses
our own check — that is why a Rule-B (website-equality) pair is silent in Prod. This round deletes that switch:
**on the entry point our engine is the warning source for both rules, in both orgs.** Nothing about the org is
consulted, so there is nothing left to keep current.

The consequence for Rule A in Prod: the platform's standard Account rule also alerts on the stock UI paths
(verified in the release: `Standard_Account_Duplicate_Rule` isActive, `operationsOnInsert Alert`). On OUR entry
point that does not add a second warning, because our save no longer goes through `lightning/uiRecordApi` — it goes
through an Apex insert that carries `DuplicateRuleHeader.allowSave = true`, so the platform's duplicate header is
answered by us, not shown to the colleague. Net: exactly one warning text on our path in both orgs; the platform
keeps its own single warning on the stock form (we still deploy no rule — ADR-13).

Rejected: any per-org switch (that is the requirement this ticket contradicts) and any new setting/field to carry it
(FLS would force a Permission Set, and AC10a/SCRUM-502 both say rights delta zero: 9 Users in Prod, 0 Permission
Set rows named SCRUM497%).

## Verified API surface (compile probes this round, `scripts/apex-probe.sh`, Test-Org, no data written)

| statement | probe answer |
|---|---|
| `Database.DMLOptions dml = new Database.DMLOptions();` | compiles |
| `dml.DuplicateRuleHeader.allowSave = true;` | compiles |
| `List<Database.SaveResult> srs = Database.insert(recs, dml);` | compiles (the bare name `SaveResult` does NOT — `Invalid type: SaveResult`) |
| `try { … } catch (DmlException e) { e.getMessage(); e.getTypeName(); }` | compiles |
| `e.getTypeCode()` | `Method does not exist … from the type System.DmlException` |
| `Database.SaveResult.getDuplicatesMessage()` | `Method does not exist` |
| `Database.updateRecord(rec)`, `updateRecord(rec, dml)`, `updateRecords(list)` | `Method does not exist … from the type Database` |
| `Database.UpdateOptions`, `UpdateOptions`, `SaveOptions`, `DeleteOptions` | `Invalid type` |
| `Database.upsert(list, dml)` | `Method does not exist` |
| `System.Savepoint`, `setSavePoint` | `Type cannot be constructed` / `Method does not exist` |

Consequences the Developer must not re-discover: there is **no Apex update with a Duplicate-Rule header** in this
org's compiler, so the edit path cannot own its save the way the create path now does; and the platform's alert
text cannot be read out of a `SaveResult`, so a warning of our own wording is the only text we can render.
API names for the three compared fields (read from the org, in `CustomerDuplicateService` header comment):
`Account.Name`, `Account.BillingCity`, `Account.Website` — `Account.City` does not compile.

## Components (all exist on master; this ticket changes two of them)

- `CustomerDuplicateService` (unchanged): computes Rule A (`nameRuleHit`, `noCityNameRuleHit`) and Rule B
  (`websiteRuleHit`) rows; bounds 2000 rows / 50 per bucket; business rows and fixture rows counted separately.
- `AccountDuplicateController` (delta): keeps `precheck(name, city, website)`; **adds**
  `createRecord(name, city, website)` returning the row list plus the new record Id, inserting with
  `DuplicateRuleHeader.allowSave = true`.
- `lwc/customercreate/customercreate.js` (delta): delete `PLATFORM_ALERT_ORIGINS` / `platformAlerts`; call
  `precheck` → render rows → call `AccountDuplicateController.createRecord` for the save. No
  `lightning/uiRecordApi` save on this path.
- `lwc/customerduplicates` + AppPage `New_Customer_checked` (unchanged): the cleanup list keeps its measured
  behaviour (3 business pairs in Prod today, bounds printed).
- Report + import path: unchanged code (report-only, writes nothing). See "Open decisions" risk O-3.

## Interface

```
AccountDuplicateController.precheck(String name, String city, String website) -> List<Map>   // exists, rows per rule
AccountDuplicateController.createRecord(String name, String city, String website) -> Map {
    'rows': List<Map>,          // Rule A + Rule B hits for the candidate, per rule, before any insert
    'id': Id,                   // the saved record — proof the path is never blocking
    'saved': Boolean }
// insert body:
//   Database.DMLOptions dml = new Database.DMLOptions();
//   dml.DuplicateRuleHeader.allowSave = true;
//   List<Database.SaveResult> srs = Database.insert(new List<sObject>{ rec }, dml);
```

Order on the page is what makes the criterion falsifiable: rows rendered **before** the insert, each row a link that
opens the existing customer; then the save; then the confirmation names the Id. A non-matching candidate renders
zero rows and saves — the negative in the other direction.

## Falsifiable measurements the round must return (one insert each, both orgs)

1. **Rule B in Prod**: a fourth customer on `http://www.uos.com` (the trio United Oil & Gas Corp./UK/Singapore is
   in the Prod census: 13 Accounts, 12 with a website). Expected: exactly one warning naming all three, each link
   opens, and afterwards `SELECT COUNT()` on the created name = 1. This is the gap the release note states as open.
2. **Rule A in Prod**: Mueller GmbH / Müller GmbH, one BillingCity. Expected: exactly one warning text in total
   (not two) and `saved = true` with count 1. This also answers the release note's open promise that on that path
   the record was previously not saved.
3. **Negative**: a candidate whose Website and Name nobody has → zero rows, saved. A round that warns on everything
   passes nothing.
4. **Prod visibility of `allowSave`**: if measurement 2 shows the platform's own alert text in addition to ours,
   variant B ships: bare insert inside `try/catch (DmlException e)` → the caught alert never renders → then insert
   with `allowSave = true`. Both variants end with exactly one text and one record; the measurement picks, it is not
   a coin flip. Name the count of warning texts in the report either way.
5. Rights delta: Users in Prod before = after (9), `PermissionSetAssignment LIKE SCRUM497%` = 0, no new field.
6. Cleanup list regression: still 3 business pairs, bounds printed, business vs fixture rows separate.

## Sharing

Rows may only name customers the saving colleague can see: the matcher is Apex SOQL, which respects FLS and the
sharing model, so no OWD or sharing-rule change is needed (state it in the PR description).

## Governor limits

`createRecord` costs one matcher SELECT (already bounded: 2000 rows, 50 per bucket) plus one insert per save — no
SOQL in a loop. Rule-A and Rule-B rows come from one pass over the same candidate window. No new limit risk; the
import path adds no DML (report-only).

## Open decisions

- [ ] **O-1 edit path (criterion "the same per-rule check applies to the new value")**: the per-rule check on the
  new value runs in our code (same `precheck` overload). The **save** on that path cannot be ours: no Apex update
  with a Duplicate-Rule header compiles (probe table). Route the update through the platform's own edit UI and
  measure whether Prod's rule alerts additionally there. If it does, the criterion as written (check applies to the
  new value) is still met — the "exactly one warning, never two" criterion is stated for the create save — but the
  double warning on the edit path is a finding for the PO, not a silent acceptance.
- [ ] **O-2 whether the edit surface is the same LWC page or the layout's customButtons**: both placements are on
  master already; the Tester's session proof decides which one a non-admin colleague reaches (SCRUM-498's open bar
  was never proved — nobody opened either page in a session).
- [ ] **O-3 Prod import**: Prod's active standard rule alerted and the programmatic insert was not saved
  (measured at release). The PO's criterion says the import must not be interrupted. Our report writes nothing, so
  an interruption would come from the importer itself; the Tester must run a 3-row import in Prod and report whether
  rule-matched rows are kept. If they are lost, that needs the importer's own duplicate-header option — a PO/DevOps
  decision, not code in this branch.
