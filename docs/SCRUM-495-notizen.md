# SCRUM-495 Notes (Tester)

Ticket: 4 Prod-Org validation test errors ohne Erklärung — SCRUM445DiscountApprovalTest, SalesDepartureHandoverTest, SCRUM367OpenCasesRebuildScaleTest, SCRUM442AccountRollupTest. Gate-Bild `ci/prod-known-test-failures.txt` (1 allowance: SCRUM424FirstResponseTest.ac7_wochenende_arbeitsminuten, gate-file = user decision).

## Board
- Tester owns it: `Testen / tester-agent` (transition id 5 on this issue, verified this turn).

## Established earlier (whose measurement, how)
- Tester R1 (20:49): alle 4 classes GREEN in Test-Org via `RunSpecifiedTests`, 26/26 tests, 0 fail. So errors belong to org-state/data differences, not to class content at master.
- Prod scoped run (DevOps, 21:59, user-approved, `sf apex run test -o Prod-Org -l RunSpecifiedTests -n <Class> -y -w 20 -r human`, Org Id 00Dg500000DkTtzEAF):
  - SCRUM445DiscountApprovalTest FAILED 2/11 — (a) 6x `System.QueryException: List has no rows for assignment to SObject` at `orgUser: line 73` = Prod holds STALE bytecode (pre-SCRUM-448): scalar SELECT on username `devops-agent@cline.test`, Prod roster (9 Users) lacks it. Owner of fix: redeploy `ApexClass:SCRUM445DiscountApprovalTest` to Prod (DevOps, only in Release; user decision).
    (b) 3x `DmlException ... CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY, OpportunityFollowupMonitorTrigger ... No such column 'Followup_Required__c' on entity 'Opportunity'` — frames: FollowupMonitoringHandler.recalculate L115 -> onOpportunityUpdate L91 -> Trigger L10. Existence+CLI visibility RULED OUT (fls-check: field exists Checkbox, PS `SCRUM459_FollowupMonitoring_Read/_Write` je 2 users in BOTH orgs; SOQL 33 rows Prod). Remaining hypothesis: running user inside trigger via `System.runAs(...)` at class L178 lacks SCRUM459 FLS. NOT PROVEN — owed to test artefact.
  - Other 3 classes PASSED in scoped Prod run (handover 7/7, 367 2/2, 442 6/6). Prod residue after run: ZERO (all counters identical before/after; fixture-name queries 0).
  - Month-end note: calendar NOT the cause — `windowStart()` in prod class = `Date.today().addMonths(-3)`, same expression on same org day => equal.
- Tester R2 (21:04): 367 + 442 read expectations off ORG-WIDE stock (367: `SELECT Id FROM Contact` no WHERE L71/113/157, `recompute(stockIds)` L74/160; 442: `AccountSatisfactionRebuilder.run()` over full 13 Prod Accounts, `getUpdated()`/`ContactsProcessed` expectations) => verdict moves with org data (SCRUM-482 ADR-2/ADR-3 fault). Their Prod failure inside RunLocalTests = cross-test contamination of that same org-wide read; scoped run passes.
- Architect decision (21:16, docs/SCRUM-495-design.md @ 5290287180, branch docs/SCRUM-495-architecture-decision):
  1. Apex seam: AccountSatisfactionRebuilder gets testVisible chunk entry (Developer implemented `processChunk(Date, List<Account>)` private static -> @testVisible public static; run() byte-unchanged; PR #226, branch fix/SCRUM-495-account-rebuilder-seam @ 6a194207507f85aa37d2046dadc486fcd99863e0, live in Test-Org, Deploy ID 0AfWU00000dXu9p0AC, retrieve-diff exit 0, @testVisible at line 107).
  2. Expectations from FIXTURES only: 367 drops stockContacts/fullScope/recompute(stockIds), asserts ContactsProcessed__c == n and ContactsCorrected__c == n on its own 500 inserts; 442 injects windowBase from seeded Case CloseDate, asserts Satisfaction_Fenster_Start__c == windowBase (Date.today() leaves the assertion).
  3. Tracked teardown every insert, naming `TEST-SCRUM-495-*`; house shapes on master: SCRUM477StageDaysReadTest (`delete created;` L68/133/174/218), SCRUM441RueckrufwunschInsert2000Test, SCRUM488AbsenceFixtureTest (17 deletes). SCRUM479HandoverScaleTest NOT on master (dead precedent).
  4. No Permission Set / no field / no sharing change.
  5. Gate change stays user's: recommendation was to scope the Prod gate check (RunSpecifiedTests/NoTestRun) — nobody edits .github/workflows.
- Org state facts (measured by DevOps, both orgs): all 7 PS names resolve 1/1 in both; Standard User in Prod (44 Profiles); triggers ContactLeftGuardTrigger/OpportunityFollowupGuardTrigger/OpportunityFollowupMonitorTrigger org-resident in BOTH; ValidationRule trunk 19 = Prod 19, Test 24; stock: Prod Contact 20, Account 13, open Case 3 vs Test 696/324/621; DiscountApprovalManager__c Prod 0 vs Test 2; SalesHandoverFallback__c Prod 1 vs Test 0.

## Open as start of this round
- AC2 for 445(b): name the FLS running-user cause by test artefact in Test-Org.
- Rewrite 367 + 442 per decision, green in Test-Org (RunSpecifiedTests scoped).
- AC3 (allowance PR) and AC4 (negative gate check): user decisions — gate stays user's.

## This round — measurements
(to be filled in)
