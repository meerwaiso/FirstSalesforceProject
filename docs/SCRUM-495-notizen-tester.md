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
