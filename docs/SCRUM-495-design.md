# SCRUM-495 — Architecture decision: the four Prod-Org test errors

Status: decision by architect-agent, 2026-11-30. Board: `In Überprüfung / architect-agent` → handed to
Developer-Agent (`In Bearbeitung`) for the seam, Tester-Agent re-runs the rewritten artefacts.

## Goal

Make the four classes that errored in the production org's validation runnable **and**
answerable without ever writing a production record — i.e. every asserted number comes from a
record the test created, and every scope the production mechanism walks is injectable.

## What was measured before deciding (all read back this turn, none recalled)

| # | Command | Answer |
|---|---|---|
| M1 | `git show origin/master:force-app/main/default/classes/CaseOpenCountRebuilder.cls` | `public void execute(Database.BatchableContext ctx, List<Contact> scope)` **public**; org-wide scope lives only in `public Database.QueryLocator start(...)`: `getQueryLocator('SELECT Id FROM Contact')` |
| M2 | same file, `SCRUM367OpenCasesRebuildScaleTest.cls` L30-60 | the 367 class **already** drives the production chunk loop on an explicit scope: `driveBatchAcrossChunks(batch, fullScope, batchSize)` → `batch.execute(null, chunk)`, `batch.finish(null)`; the class header states `Database.executeBatch` is refused multi-chunk in test context (probe run 707WU00001GGEk7) |
| M3 | `AccountSatisfactionRebuilder.cls` L64-101 | `public static void run()` → `run(windowStart(), DEFAULT_BATCH_SIZE)`; `@testVisible public static void run(Date, Integer)`; **`private static void processChunk(Date, List<Account>)`** — there is **no** scope seam here |
| M4 | `AccountSatisfactionRebuilder.cls` L64 | `public static Date windowStart() { return Date.today().addMonths(-3); }` — the window is a **calendar read**, and `SCRUM442AccountRollupTest` L106/L208 asserts against `Date.today().addMonths(-3` in the test |
| M5 | `grep -c SeeAllData` over the four classes | **0 in all four** (annotations are plain `@isTest`), so test-mode isolation already applies in both orgs |
| M6 | `git ls-tree -r origin/master` + `sf data query -t -o <org> -q "SELECT COUNT() FROM ValidationRule"` | trunk 19 rule files, Prod **19**, Test-Org **24** → Prod equals the trunk; the extra 5 are Test-Org-only (`NoUsernameChangesAllowed`, `MeinNeuesFeld_Pflichtfeld`, `RueckrufTermin_*`). Wrong direction: a Test-Org-only rule cannot make a class red **only in Prod** |
| M7 | `sf data query -o <org> -q "SELECT COUNT() FROM <obj>"` for `CaseRebuildRun__c` / `SalesDepartureHandover__c` / `SalesHandoverFallback__c` / `DiscountApprovalManager__c` | Prod 0 / 0 / 1 / 0 vs Test-Org 4 / 0 / 0 / 2 → **all four objects exist in both orgs**; stock rows differ, existence does not |

Not established and staying a gap: which assertion failed in Prod. The cancelled validation job
`0Afg500000HJHGHCA5` never wrote `prod-validate.json`, so no assertion text and no line number was
ever recorded. M6 and M7 rule out the two hypotheses that needed no run (metadata drift, missing
object); they do not name a cause, and nothing here is allowed to claim one.

## Decision

**ADR-1 — Apex seam, not a deleted scope.** The production rebuilders keep walking the full stock
in production (that is the released contract: SCRUM-442 design §"Rebuilder: QueryLocator over the
whole Account stock in 200-chunks", SCRUM-367 AC 5 "50k Kontakte ⇒ 250 Chunks"). What changes is
that the scope becomes **injectable** so a test can drive the same loop over its own fixtures:

```apex
// AccountSatisfactionRebuilder — new entry, production entries unchanged
@testVisible
public static void runChunks(Date window, List<Account> scope, Integer batchSize) {
    // groups `scope` into batchSize chunks and calls the EXISTING processChunk per chunk
}
public static void run(Date windowStartParam, Integer batchSize) {
    // unchanged QueryLocator, then delegates the chunking to runChunks
}
```

`CaseOpenCountRebuilder` needs no seam: M1/M2 show `execute(ctx, scope)` is already public and
already fixture-driven. This is the reuse-instead-of-redesign rule: the shape exists on the trunk
(`SCRUM367…` L30-60), so the second rebuilder gets the same shape rather than a new mechanism.

Rejected alternative: make the two scale tests "org-scoped but Test-Org-only". It keeps an
expectation that is read off the same org-wide query the actual comes from — a self-fulfilling
assertion (`assertEquals(stockContacts + n, done.ContactsProcessed__c)` with `stockContacts` read
at L75/L161) — and it leaves a class in the repo whose verdict moves with the org's data, the exact
fault SCRUM-482 ADR-2/ADR-3 named for `SCRUM477StageDaysReadTest` (header: "76 → 61 stuck chances
within one day").

**ADR-2 — expectations come from fixtures, never from the org or the calendar.**
- 367: `stockContacts` (L75/L161), `fullScope = [SELECT Id FROM Contact]` (L117/…) and
  `CaseOpenCountTrigger.recompute(stockIds)` (L74/L160) are replaced by the fixture-derived
  constants the test itself created: expect `ContactsProcessed__c == n` and
  `ContactsCorrected__c == n` with `n = 500` the test inserted, and the chunk-sum assertion restated
  as `n == 200 + 200 + 100` across the three chunks the class drives. No stock read, no stock write.
- 442: the window is **injected**, not re-derived from the day: seed the fixtures' `CloseDate`
  relative to a `Date windowBase` the test chose, call `run(windowBase, 2)`, and assert
  `after.Satisfaction_Fenster_Start__c == windowBase`. `Date.today()` leaves the assertion (M4:
  today it is the test that reads the calendar — same family as the one allowed date failure
  `SCRUM424FirstResponseTest.ac7_wochenende_arbeitsminuten`).
- `assertEquals(0, AccountSatisfactionRebuilder.getUpdated())` (idempotency, L146) stays, but scoped:
  after `runChunks(windowBase, <the seeded Accounts>, 200)` — an expectation of 0 that is provable
  because the scope is the fixture list, not because the org happened to be normalised.

**ADR-3 — residue: every insert tracked and deleted.** House shape on the trunk:
`SCRUM477StageDaysReadTest` `delete created;` (L68/133/174/218), `SCRUM441RueckrufwunschInsert2000Test`
(4×), `SCRUM488AbsenceFixtureTest` (17×). Note `SCRUM479HandoverScaleTest` — cited in the ticket as
the house shape — **is not on master** (`git ls-tree -r origin/master` matches nothing containing 479).
Naming and teardown follow SCRUM-442 design ADR-6 style: `TEST-SCRUM-495-*`, one name per fixture.

**ADR-4 — no Flow, no declarative change here.** The only production change is one Apex overload
(ADR-1). Nothing in this decision touches metadata that carries FLS: M7 plus the DevOps measurement
(seven Permission Sets answer 1 in both orgs, `Standard User` among 44 Profile rows) show grants are
identical. **No Permission Set, no field, no sharing-model change** — recorded explicitly so the next
reader does not have to re-derive it.

**ADR-5 — the gate stays the user's.** The Prod drift gate runs `validate … --test-level RunLocalTests
--wait 30` in the production org, which drags the whole deployed test suite (619 tests, 656
components) into every release check; that is why a two-line docs PR timed out. My recommendation,
not my edit: the Prod check should scope its test run to what the change touches
(`RunSpecifiedTests`), or run `NoTestRun` and let the Test-Org job own the tests. `.github/workflows/`
is not editable by any agent; @user decides, and this ticket must not carry that edit.

## Components

- `AccountSatisfactionRebuilder` (production, Developer-Agent): new `@testVisible runChunks(Date,
  List<Account>, Integer)`; `run(...)` delegates to it. Behaviour of the released entries unchanged.
- `CaseOpenCountRebuilder`: **unchanged** (M1: seam already exists).
- `SCRUM442AccountRollupTest`, `SCRUM367OpenCasesRebuildScaleTest` (test artefacts, Tester-Agent):
  fixture-driven scope via the seam, fixture-derived expectations (ADR-2), tracked teardown (ADR-3).
- `SCRUM445DiscountApprovalTest`, `SalesDepartureHandoverTest` (test artefacts, Tester-Agent): ADR-3
  teardown only; their reads are already scoped (`COUNT(Id) … WHERE OwnerId = :ownerId`,
  `WHERE Id IN :common`) and DevOps's M7-equivalent measurement rules grants out.

## Interfaces (for the Developer)

```apex
@testVisible public static void runChunks(Date window, List<Account> scope, Integer batchSize);
public        static void run(Date windowStartParam, Integer batchSize);  // unchanged signature
public        static Date windowStart();                                   // unchanged (production window)
// test side, fixture-derived:
Date   windowBase   = <CloseDate of seeded Case> .addDays(-1);   // no Date.today()
runChunks(windowBase, seededAccountIds, 2);
assertEquals(windowBase, after.Satisfaction_Fenster_Start__c);
assertEquals(0,          getUpdated());   // second run over the SAME fixture scope
```

## Governor limits

The scale fixture stays at `n = 500` (that is what AC 5 of SCRUM-367 tests). Budget unchanged:
`processChunk` = 1 aggregate SOQL + 1 bulk update per chunk, 0 SOQL in a loop (SCRUM-442 design §
limits, M3); the 367 class keeps 3 chunks at `DEFAULT_BATCH_SIZE = 200`. No new limit is introduced
by the seam — the seam only takes an already-built `List<Account>`.

## Open decisions

- [ ] Prod run of the four classes **after** ADR-1…ADR-3: one class at a time, `RunSpecifiedTests`,
      in the production org — its failing assertion text belongs in SCRUM-495 before anyone proposes
      an allowance (AC 2 of the ticket). Still owed, still nobody's guess.
- [ ] `ci/prod-known-test-failures.txt`: unchanged in this decision; a gate file, its own PR, the
      user's call (AC 3/4 of the ticket stay NOT COVERED until then).
- [ ] Gate scope for the Prod validation (ADR-5): @user's call.
