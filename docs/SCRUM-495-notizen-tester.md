# SCRUM-495 — Tester notizen (measured, Test-Org only)

Branch of this note: `docs/SCRUM-495-notizen-tester`. Source commit measured: `origin/master`
`2566eecadb84…` (worktree `wt-495t`, removed after the round).

## Measured runs (2026-11-30, Test-Org, one class at a time, `--test-level RunSpecifiedTests`)

| Class | tests run | failures | totalTime | declared `@isTest` methods |
|---|---|---|---|---|
| `SCRUM445DiscountApprovalTest` (537 lines) | 11 | 0 | 22014 ms | 11 (12 `@isTest` hits: one is the header comment at L8) |
| `SCRUM442AccountRollupTest` (213) | 6 | 0 | 3921 ms | 6 (7 hits incl. class marker) |
| `SCRUM367OpenCasesRebuildScaleTest` (225) | 2 | 0 | 46510 ms | 2 (3 hits incl. class marker) |
| `SalesDepartureHandoverTest` (1036) | 7 | 0 | 29067 ms | 7 (8 hits incl. class marker) |

26 tests, 0 failures. Declared methods = tests run in all four: nothing silently skipped.

## Reads inside those classes that depend on org-resident records (candidate cause of the Prod errors)

- `SCRUM445DiscountApprovalTest` L37 `Profile WHERE Name = 'Standard User'`; L60/88/119
  `PermissionSet WHERE Name = :psName` — an empty result makes the `[0]` access throw / a size assert fail.
- `SalesDepartureHandoverTest` L62 same `Standard User` lookup; L95 `PermissionSet WHERE Name = :psName`.
- `SCRUM367OpenCasesRebuildScaleTest` L71/113/157 `[SELECT Id FROM Contact]` (no WHERE) plus L76/162
  `SELECT COUNT(Id) cnt FROM Contact`.
- `SalesDepartureHandoverTest` L259/281/285 `COUNT(Id) … WHERE OwnerId = :ownerId` on Account/Contact/Case.

Not proven to be the cause: the Prod job `0Afg500000HJHGHCA5` was cancelled before `prod-validate.json`
was written, so the four assertion texts and values were never recorded. Naming them needs a scoped
Prod re-run, which is DevOps' org, not mine.

## Correction to the PO's grep

`git grep -E "weekend|businessday|getdaysinweek|today()|now()|holiday"` over the four files answers **nothing**,
but the four files do carry date-dependent code:
`SCRUM442AccountRollupTest` L106 and L208 assert `Date.today().addMonths(-3) == Satisfaction_Fenster_Start__c`;
`SCRUM445DiscountApprovalTest` L43 and `SalesDepartureHandoverTest` L63 build usernames from
`System.now().getTime()` / `DateTime.now().getTime()`. The negative grep came from an unescaped pattern,
not from the files.

## Boundaries kept

No gate file touched (`ci/prod-known-test-failures.txt` is a gate file). No Prod run by me. No component
changed. Test-Org residue: these four classes contain 0 `delete` statements except
`SalesDepartureHandoverTest` (1) — they insert fixtures (Users, `PermissionSetAssignment` rows, Contacts,
Cases, Accounts, Leads) and do not clean up; they were already deployed in Test-Org, this run redeployed
master's copies byte-identical.

## Second round (same day): the two scale classes are not just uncleaned, they WRITE the org's own stock

Read from the production classes on master, not from the test classes:

- `CaseOpenCountRebuilder.cls` L106 `start()` returns `Database.getQueryLocator('SELECT Id FROM Contact')` —
  the production rebuilder's scope is the **whole Contact stock**, no filter (header L9 says so).
- `AccountSatisfactionRebuilder.cls` L86 `run()` iterates `Database.getQueryLocator([...])` over the **full
  Account stock** (header L30 "Governor (ADR-7): QueryLocator over the FULL Account stock, 200er-Chunks").

In the test classes those scopes are fed with org-wide reads:
`SCRUM367OpenCasesRebuildScaleTest` L71/113/157 `SELECT Id FROM Contact` and L74/160
`CaseOpenCountTrigger.recompute(stockIds)` (a write over every stock Contact), then
`driveBatchAcrossChunks(batch, fullScope, batchSize)` executes the production batch over the same stock.
`SCRUM442AccountRollupTest` L95/121/141/145 call `AccountSatisfactionRebuilder.run()` with no scope argument.

Consequence: those two classes are not Prod-safe, and adding `delete` of test-created rows cannot make them
safe — they mutate the org's real records (Prod: 20 Contacts, 13 Accounts). Their assertions are made against
the same org-wide read: 367 L127 and L207 `assertEquals(stockContacts + n, done.ContactsProcessed__c)` with
`stockContacts` read at L76/L162, 367 L144 `assertEquals(n, done.ContactsCorrected__c)` ("genau die 500 stale
wurden korrigiert (keine Stock-Korrektur)" — true only if the org's stock was already exactly normalised),
442 L146 `assertEquals(0, AccountSatisfactionRebuilder.getUpdated())` after a full-stock run.
That is the same reason a verdict moves with org data that SCRUM-482 ADR-2/ADR-3 named for
`SCRUM477StageDaysReadTest`, and that class is the house shape that fixes it (fixtures + `delete created;`
at L68/133/174/218).

## House-precedent correction

The precedent named in the room, `SCRUM479HandoverScaleTest`, is **not on master** (`git ls-tree -r origin/master`
has no file matching 479; the lookup exits 1). Real precedents on master that delete what they created:
`SCRUM441RueckrufwunschInsert2000Test` (4 `delete`), `SCRUM477StageDaysReadTest` (4),
`SCRUM488AbsenceFixtureTest` (17), `Scr483TesterFallbackFlsTest` (3).

## Candidate cause ruled out by measurement (DevOps, Jira 24081)

All seven Permission Sets the four classes look up answer 1 in Prod and 1 in Test-Org; `Profile WHERE Name =
'Standard User'` exists in Prod (44 Profile rows); the three triggers the errors name exist in both orgs.
So a missing grant is not the difference — the difference is the org's size, and the assertions above are
made against that size.

## Round 3 at PR #226 head 6e50c5ace8 (2026-12-01)

- Artefact at head: 7 files; seam manifest `scr495-seam.xml` = 1 member `AccountSatisfactionRebuilder`, apiVersion 67.0; `scr495-tests.xml` = 3 test artefacts at 67.0.
- Test-Org runs (`sf project deploy start -o Test-Org -d <cls> -d <meta> --test-level RunSpecifiedTests --tests <Class>`, one class per call):
  SCRUM495FollowupFlsCauseTest 3/0 (cleanup_probeResidue 62 ms, withFollowupFls_savePasses 4949 ms, withoutFollowupFls_reproducesProdSignature)
  SCRUM442AccountRollupTest 6/0 (smallChunks_processEveryAccount 646, secondRun_touchesZeroRows 1133, ...)
  SCRUM367OpenCasesRebuildScaleTest 2/0 (16199 + 14542 ms)
- Verdict path in deploy JSON: j['result'].details.runTestResult (numTestsRun/numFailures); j['result'].success. NOT j['response'].
- Residue after all three (Test-Org): Account/Opportunity/Contact `Name LIKE 'TEST-SCRUM-495%'` = 0; `Case WHERE Subject LIKE ...` = 0 (Case has no `CaseName`/`Name` in SOQL -> INVALID_FIELD, the locator is `Subject`); `User WHERE Alias LIKE 's495%'` = 0; `SELECT COUNT() FROM User` = 8. The probe Users are NOT named by `Name` (Alias `s495*`, LastName `TEST-SCRUM-495 probe*`) and none persists -> "every run adds probe Users" does not reproduce here.
- Reproduced in Test-Org, no Prod run: `withoutFollowupFls_reproducesProdSignature` PASSES -> user granted master's list minus `SCRUM459_FollowupMonitoring_Read/_Write` gets DmlException containing `Followup_Required__c` + `OpportunityFollowupMonitorTrigger`. Cause of the trigger-named Prod errors = the running user's FLS, not org data.
- FLS chain (Test-Org): `PermissionSet WHERE Name LIKE 'SCRUM459%'` -> 3 defs (ids 0PSWU00000XZDH74AP _Read, 0PSWU00000XZS4r4AH _Write); `SELECT Id, AssigneeId, PermissionSetId FROM PermissionSetAssignment WHERE PermissionSetId = '<id>'` -> 2 grants each: 005WU000017tEKLYA2 = devops-agent@cline.test, 005WU000017tBhRYAU = meerwais.osmani@resourceful-bear-6f1u4j.com. `Assignee`/`Name` on PermissionSetAssignment = INVALID_FIELD.
- Jira quirk corrected: `Testen` IS a legal transition on this Bug (id 5 -> status Testen; then id 4 -> Deployment). Earlier reports said the opposite.
