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
- Board: transition id 5 → `Testen / tester-agent` (jira_get_transitions read this turn; read-back status=Testen).
- Worktree `wt-495-tester` on branch `fix/SCRUM-495-account-rebuilder-seam` (the ticket's branch; PR #226). Notes pushed at 13fc2fc.
- Seam class read: `AccountSatisfactionRebuilder` — processChunk(Date, List<Account>) @testVisible public static (line 107); run(Date,Integer) resets counters, QueryLocator FULL stock only inside run(); getUpdated/getProcessed static counters.
- 445 class read: grant lists (L145/206/234/262/293) carry SCRUM459_FollowupMonitoring_Read/_Write; header L9-13 documents SCRUM-480: "Without them the save fails 'No such column Followup_Required__c'… measured red in Prod-Org". The (b) cause is the stale Prod bytecode predating SCRUM-480 → same fix owner as (a): Prod redeploy of the CURRENT class bytecode.
- Specs written this round (fixture-scoped rewrites + teardown + TEST-SCRUM-495-* naming):
  - SCRUM442AccountRollupTest.cls — processChunk seam, injected window pinned once (Date.today() left the assertions), delta getUpdated 1 then 0, per-method `delete created;`.
  - SCRUM367OpenCasesRebuildScaleTest.cls — scope = 500 fixture Contacts, 3 chunks at 200; asserts processed==500, corrected==500/0, healed/stillCorrect==500; no org-wide SELECT/recompute any more.
  - SCRUM495FollowupFlsCauseTest.cls (new) — negative+positive FLS pair reproducing the Prod signature in Test-Org via runAs with/without SCRUM459 grants.
- (runs go here)
- REWRITE RUNS (2026-11-30, worktree wt-495-tester, head be171ab pushed):
  - Deploy runner (RunSpecifiedTests, Test-Org, Deploy 0AfWU00000dY61J0AS after fixes): 10/10 green, 44.6s.
  - APEX GATE --base origin/master --tests <my three>: GREEN — validate, in sync (ok all 4 incl seam), run 10/10 Pass Rate 100%.
  - Gate-runner CPU fact: 500 fixture Contacts red 'Apex CPU time limit exceeded' in `sf apex run test` (solo, clean org, stack in SCRUM453 after-insert recompute via ContactLeftGuardTrigger) — deploy runner passed the same class at 38.6s. 250 fixtures green in BOTH runners; still multi-chunk (>200).
  - House facts this round: `delete createdCases; delete createdAccounts;` order required (DELETE_FAILED attached children, measured); `delete` on List<User> rejected by compiler; probe teardown impossible (MIXED_DML PSA->Opportunity, same house constraint as 445) -> rollback cleanup.
  - PROD bytecode read (read-only, Tooling API): Prod body of SCRUM445DiscountApprovalTest has SCRUM459_FollowupMonitoring 0x, orgFixturePair 0x, cline.test 6x; master (branch copy) has SCRUM459 grants 5x, orgFixturePair 5x, cline.test 1x (comment L73). => (a)+(b) ONE measured root cause: Prod test-class bytecode predates SCRUM-448 AND SCRUM-480.
  - Probe result: negative 'withoutFollowupFls_reproducesProdSignature' Pass (asserts message contains Followup_Required__c AND OpportunityFollowupMonitorTrigger, 2548 ms); positive 'withFollowupFls_savePasses' Pass (Closed Won landed, 3962 ms).
## Handoff state
- Verdict: causes named for all four Prod errors (3 pass in Prod per DevOps; 445 = stale bytecode, owner DevOps redeploy at Release). AC3/AC4 = gate-file/user decision, NOT COVERED by Tester, named in comment. Ticket -> DevOps-Agent, column Deployment.
- Tree left clean: scratch-gate/ + apex-gate.json deleted (never committed), worktree removed after handoff.


