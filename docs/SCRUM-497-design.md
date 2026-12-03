# SCRUM-497 — Customer (Account): Wahrscheinliche-Dublette-Warning

Author: architect-agent · Branch: `feature/SCRUM-497-customer-duplicate-warning` (cut from `origin/master` @ `1a1ed08`)
Status: Design freigegeben — Development by developer-agent. This file is the authoritative build spec.

## Ziel

Before a new or edited customer is saved, list the existing Account records that look like the
same company (Rule A: similar name + same city, Rule B: same website), non-blocking; report the
same finding after a bulk import as a summary `N imported / X flagged`; expose one hand-cleanup
list of pairs that already exist today — without merging, deleting, renaming or changing any
customer and without granting a single new permission.

## Measured in Test-Org today (2026-12-01, these counts must travel into every later artefact)

| Quantity | Measured | Command (run by architect-agent) |
|---|---|---|
| Account records | **324** | `sf data query --result-format json --output-file accounts.json --query "SELECT Id, Name, BillingCity, Website FROM Account"` |
| Accounts with a `BillingCity` | **11** | same query, client-side count |
| Accounts with a `Website` | **25** | same query, client-side count |
| Rule A pairs (similar name + same city) | **0** | pair scan of the 324 rows with the algorithm below |
| Rule B groups (same normalized website) | **2 groups** → `uos.com` (3 records) + `scr471-e2e.example.com` (13 records) | same |
| Pairs from **business data** today | **3** (United Oil & Gas Corp. / UK / Singapore) | Rule B on the 324 rows |
| Pairs from **other tickets' TEST fixtures** | **78** (13 `TEST-SCRUM471-*` records share one website) | same — must be excluded from AC8's pair count |
| Users in Test-Org | **8** | `sf data query --result-format json --output-file users.json --query "SELECT Id, Name FROM User"` |
| PermissionSetAssignments / distinct PS | **182 / 99** | `SELECT Id, Assignee.Name, PermissionSet.Name FROM PermissionSetAssignment` |
| Repo PS files granting object-level `Account` rights | **0 of 95** | `git ls-tree -r origin/master force-app/main/default/permissionsets` + grep for `<name>Account</name>` |

⚠️ Consequences that decide testability, not scope:
- AC8's "at least one pair that really exists today" = **3 pairs** (website rule only). The
  TEST-SCRUM471 rows are another ticket's fixtures and must not be counted as business pairs.
- Rule A is **unobservable on live data** (313 of 324 customers carry no city). AC2/AC6 for the
  name rule therefore need fixtures (`TEST-SCRUM497-*` house naming), never live data.
- `scripts/fls-check.sh Account BillingCity` answers "Existence NEIN" — **false negative for
  standard (non-`__c`) fields**; the SOQL read-back above is the primary source. Do not conclude
  from that script that the field is missing.
- OWD for `Account` is not retrievable in source (`sf project retrieve start --metadata
  "PermissionsSettings"` rejected by SDR — verified attempt). The AC10 "who can create Account"
  count is an **Org read-back in Setup**, not a source artefact; this story changes no permission,
  so the number cannot move by construction.

## Exact API names (read from the org, never guessed)

`sf sobject describe -s Account --json` on Test-Org returns, for the three PO attributes:

- name    → `Name` (string 255) — the Account's name field
- city    → `BillingCity` (string 40) — **not** `City`, there is no `City__c` on Account in this org
- website → `Website` (url 255)

All three resolve in SOQL (proven by the query above). Nothing in this story writes them.

## Components

1. **`CustomerDuplicateService.cls`** (`without sharing`, house shape: SCRUM-386 `LeadDuplicateGuard`,
   SCRUM-442 `AccountSatisfactionRebuilder`) — the single source of the algorithm.
   ```apex
   public static String normName(String s);          // lower + ä→ae ö→oe ü→ue ß→ss, alnum only
   public static String normCity(String s);          // lower + umlaut map, alnum only
   public static String normWeb(String s);           // lower, strip scheme/www, trailing '/'
   public static Integer editDistance(String a, String b, Integer cap); // cap = 2, early exit
   public static Boolean similar(String na, String nb); // equal OR (min(len) >= 4 AND lev <= 2)
   public static List<Account> candidatesFor(List<Account> recs); // bounded SOQL, see Limits
   public static DuplicateRow[] pairsFor(List<Account> left, List<Account> right, Boolean dedupe);
   public static DuplicateRow[] overview();          // full-stock pair scan, no DML
   // DuplicateRow: Id aId, String aName, String aCity, String aWeb, Id bId, String bName,
   //               String bCity, String bWeb, String reason ('NAME_CITY' | 'WEBSITE')
   ```
   `pairsFor` is SOQL-free and DML-free → unit-testable without any org state (house rule of
   SCRUM-428: pure builder + impure sender separated).
2. **`CustomerDuplicateGuardTrigger.trigger`** — `Account (before insert field: Name BillingCity
   Website, after insert, before update field: Name BillingCity Website, after update)`, thin
   dispatcher only (house: SCRUM-384 `AccountLockGuard` = thin trigger + handler).
   `before`-phase computes the pairs → the check really runs before the save; `after`-phase only
   enqueues the notification (record Ids exist there, AC1 demands a link that opens the record).
3. **`CustomerDuplicateReport.cls implements Queueable`** (house: SCRUM-319
   `OpportunityOverdueNotification`, invoked via `System.enqueueJob`) — posts a `FeedItem`
   (`ParentId` = the saving User's record → the user's own feed, in-app notification, plain-text
   links `orgUrl + '/' + recordId`):
   - single create/edit → one post: "Possible duplicate customers: …" with name, city, website and
     the link of each found customer;
   - import batch → **one** post with `N imported / X flagged` and one line per flagged row (own
     row ↔ existing customer, plus row ↔ row pairs, PO assumption 1 confirmed).
4. **`AccountDuplicateController.cls`** — LWC-callable entry points, flat return values only
   (house: `CustomerTransferController`, SCRUM-410):
   ```apex
   public static DuplicateRow[] forRecord(Id recordId);  // twins of one open customer
   public static DuplicateRow[] overview();              // the whole cleanup list
   public static DuplicateRow[] precheck(String name, String city, String website); // pre-save
   ```
5. **LWC `lwc/customerduplicates/`** (`apiVersion 67.0`, house value from `betreuuungsuebergabe`)
   with targets `lightning__RecordPage` (component on the customer record: its probable twins —
   AC6, AC10) and `lightning__AppPage` (two pages: "Kunden-Dublettes-Übersicht" = AC8's global
   hand-cleanup list, and "Dublettes-Check vor dem Speichern" = AC1's literal pre-save surface with
   a name/city/website input, never saving anything itself).
6. **Layout delta** — add the component to the 4 tracked Account layouts
   (`Account-Account Layout`, `Account-Account %28Marketing%29 Layout`, `Account-Account %28Sales%29
   Layout`, `Account-Account %28Support%29 Layout` `.layout-meta.xml`), one `<layoutItems><layoutItem>
   <component>customerduplicates</component>…` in its own section; the layouts otherwise stay byte-identical
   (house rule from SCRUM-468/469: branch file = master + this ticket's delta, never an org-retrieved file).
7. **Tests (Developer artefacts, see Test-Scope)** — `SCRUM497DuplicatePairTest.cls` (pure pairing),
   `SCRUM497DuplicateFlsTest.cls` (negative access under `runAs`), plus
   `tests/e2e/SCRUM-497-customer-duplicates.spec.ts`.

## Architecture-Entscheidungen (ADR)

- **ADR-1 Apex, no Flow.** The check needs fuzzy string matching (umlaut folding, edit distance),
  bulk behaviour and a batch summary; Flow has no similarity function, and Flow metadata has
  repeatedly failed deploy/schema validation on this project. Declarative config cannot express the
  rule at all. Apex over Flow per house rule.
- **ADR-2 The check never blocks.** A `beforeSave` trigger cannot paint a non-blocking message, and
  `ValidationErrorException` / a Validation Rule would block — AC5 and AC7 forbid that. So the
  platform's non-blocking channels are the record UI (LWC) and the in-app notification
  (`FeedItem` on the user's feed, house SCRUM-319/428). The warning is therefore *delivered*
  seconds after the save completed while the *check* runs before it. AC1's "before the new record
  is saved" is honoured by (a) the `before`-phase check and (b) the pre-save AppPage — the PO
  confirms this wording in AC1 as "the colleague is informed, nothing is prevented", not as
  "a dialog interrupts the save" (see Open Points).
- **ADR-3 No new Permission Set, no Profile edit (PO requirement).** Nothing in this story writes a
  field or creates an object; the check only Reads `Name`, `BillingCity`, `Website`. Users inherit
  their current FLS. The guard runs **plain SOQL in the trigger's user mode** — never
  `SObjectReader`, never `setOwner`/`asUser`, never a system-context read → the found list is by
  construction a subset of the customers the user can already open (AC10's negative access test).
- **ADR-4 FLS degradation, never a throw.** If a user cannot read `BillingCity` or `Website`, the
  query is wrapped: fall back to the fields the user can read (name-only Rule A is dropped, Rule B
  kept), and any leftover exception is swallowed with `System.debug`. A guard that throws on save
  would silently turn "warning" into "blocked customer" (AC5 violated, AC7 import aborted).
- **ADR-5 Notification in a `Queueable`, not inline DML.** `FeedItem` insert inside the trigger
  transaction would collide with the Account DML (Mixed DML, house 438/442/483). `System.enqueueJob`
  runs after the commit in its own transaction — the house's proven answer, and it keeps the import
  path safe.
- **ADR-6 One guard for all four ACs.** Create, edit, import and cleanup list share
  `CustomerDuplicateService`; there is no second implementation of the rule anywhere (the tester
  and the cleanup list must measure the same rule).
- **ADR-7 Self-exclusion is value-based on insert, Id-based on update.** In `before insert` the new
  records have no Id, so pairs inside one batch are deduplicated on normalized values; in `before
  update` the batch's own Ids go into an exclusion Set (AC6: "the customer being edited is never
  listed as a duplicate of itself"). House pitfall (memory 488/PR #211): bind **`List<Id>`/`List<String>`,
  never a `Set`**, into SOQL `IN :var` — a bound `Set` from a test class compiles to a missing
  `tmpVarN` slot.
- **ADR-8 Import is never interrupted.** No exception may escape the trigger; the report is produced
  in the `after` phase and in a `Queueable`, so a failing notification can never roll back the import.
- **ADR-9 Similarity decision (PO left it to the Architect).**
  `normName`: lowercase, ä→ae ö→oe ü→ue ß→ss, then only `[a-z0-9]` kept (so spaces and punctuation
  vanish: `Müller GmbH` = `Mueller GmbH` = `MUELLER  GMBH`).
  Two names are *similar* iff normalized equal, OR (shorter ≥ 4 chars AND Levenshtein ≤ 2).
  `MAX_EDIT_DISTANCE = 2` is one named constant — the single tuning point.
  Rule A additionally requires `normCity` equal and both cities non-blank (blank city ⇒ no Rule A
  hit, PO's definition). Rule B: `normWeb` equal and both non-blank.
- **ADR-10 Cleanup list is computed, not stored.** "No new object, no new field" (PO) forbids a
  pair-holder record type, so the list is derived on every opening; it writes nothing (AC9).
- **ADR-11 The pre-save check cannot travel into a record action (SCRUM-498/499, round 4).**
  Measured against the CLI's own metadata types (`@salesforce/types/lib/metadata.d.ts`,
  `QuickActionType` = Create, VisualforcePage, Post, SendEmail, LogACall, SocialPost, Canvas,
  Update, LightningComponent, LightningWebComponent, Flow, MobileExtension, Quip,
  SendConversationMessage): **there is no `Apex` value and no `ApexQuickAction` type**, so an
  Apex-backed record action does not exist on this platform. A `type LightningComponent` action
  validates only once a `lightning__RecordAction` bundle exists, and the house bundle
  `lwc/betreuungsuebergabe` is `actionType ScreenAction` — a client-side screen action that
  cannot run `AccountDuplicateController` server-side before `createRecord`. Consequence: the
  deployable pre-save surface stays the AppPage `New_Customer_checked`; `AC1a`'s literal reading
  on the standard create form `/lightning/o/Account/new` is platform-impossible (the only hook is
  `BeforeSave`, which runs after the record already exists, and AC4b forbids blocking the save),
  so that coverage row reads UNTESTED with that reason — never PASS. Reachability of the AppPage
  is a placement question: on Account two placements exist (the layout's `<customButtons>`, house
  precedent `Contact-Contact Layout.layout-meta.xml:3`, and `RecordActionDeployment`
  `Account_Duplicate_Actions`). Decision: **one placement, the layout** — the Dynamic Actions
  panel changes the record for every user of Account, which AC9/AC10's "nothing else changes,
  nobody gains reach" argues against; the panel placement stays only if a session shows the
  layout buttons do not render for a non-admin.
- **ADR-12 The alert layer becomes platform duplicate management (user instruction, 2026-12-01
  round 5).** Re-measured against both orgs, everything below is a read-back, not a claim:
  - Prod-Org `duplicateRules/` retrieve → `Account.Standard_Account_Duplicate_Rule` with
    `isActive true`, `actionOnInsert Allow`, `actionOnUpdate Allow`,
    `operationsOnInsert Alert + Report`, `operationsOnUpdate Report`,
    `securityOption EnforceSharingRules`, `matchingRule Standard_Account_Match_Rule_v1_0`,
    `sortOrder 1`. Test-Org retrieve → only the two Lead/Contact pair rules, both `isActive false`
    : that asymmetry is why the first design missed the platform layer.
  - `matchingRules/*` retrieve → **zero files in both orgs**, so no custom matching rule exists
    anywhere today.
  - Shape authority is the CLI's own types (`@salesforce/types/lib/metadata.d.ts`):
    `MatchingMethod` = `Exact | FirstName | LastName | CompanyName | Phone | City | Street | Zip |
    Title` (no generic fuzzy, no URL method), `BlankValueBehavior` = `MatchBlanks | NullNotAllowed`,
    `MatchingRuleStatus` includes `Active | Inactive`; `DuplicateRule` requires
    `actionOnInsert/actionOnUpdate/isActive/masterLabel/operationsOnInsert/operationsOnUpdate/
    securityOption/sortOrder`, and `duplicateRuleMatchRules` carries `matchRuleSObjectType`,
    `matchingRule`, optional `objectMapping`.
  - Deployability measured with the check-only oracle (`deploy validate --source-dir … --async`,
    `dry-run true`, no org write): two custom rules in ONE container `matchingRules/Account.matchingRule-meta.xml`
    (Name + `CompanyName`, BillingCity + `City` with `blankValueBehavior MatchBlanks`; Website +
    `Exact` with `NullNotAllowed`) and TWO `duplicateRules/Account.*` files (`CUST497_MEASURE_A`
    sortOrder 1 → the name+city rule, `CUST497_MEASURE_B` sortOrder 2 → the website rule) →
    **5/5 components, 0 component errors in Test-Org** (job `0AfWU00000daFEz0AM`; its 13 test
    failures are local compilations of repo classes outside that source dir, not metadata).
  - One Duplicate Rule may not select two Account matching rules: the probe that listed
    `Standard_Account_Match_Rule_v1_0` plus a custom rule in ONE rule failed with the org's own
    message `Select an account matching rule only once.` (job `0AfWU00000daGUP0A2`, 3/4 components,
    1 error) → **one matching rule per Duplicate Rule**. The same probe split into two rules, and a
    single rule referencing `Standard_Account_Match_Rule_v1_0`, both validated clean in Test-Org
    (job `0AfWU00000daGB30AM`, 1/1 component, 0 errors) → Test-Org can carry the Prod rule.
  - A Prod-Org shape probe is impossible from this branch: the repo guard refuses any Prod-Org
    operation while `origin/master` ≠ the checkout (`Prod-Org deploy from …36f77ef, but origin/master
    is 1a1ed08`). Prod-side validation belongs to DevOps from a fresh `origin/master` worktree;
    note that Prod already uses `sortOrder 1` for its Account rule, so the new rules must not
    collide with it.
  - `DuplicateRule` is not an Apex-queryable sObject: `[SELECT Id, RuleName, IsActive FROM
    DuplicateRule]` and `[SELECT Id, Name, … ]` both fail to compile in both orgs; `sf sobject
    describe --sobject DuplicateRule --use-tooling-api` → "The requested resource does not exist".
    Enumeration is Tooling-API/SDR only (`sf project retrieve start --metadata "DuplicateRule:*"`).
  - Duplicate Record Set census (the user's proposed cleanup source), measured:
    `SELECT Id, Name, RecordCount FROM DuplicateRecordSet` → **0 records in Test-Org AND 0 records
    in Prod-Org** — Prod's Account rule is active yet holds no sets. `MasterRecord` and
    `DuplicateRuleName` are rejected columns. So a report over Duplicate Record Sets matches ZERO
    records in either org: UNTESTED, never a green row, and it cannot be the cleanup list today.
  - Decision (**superseded by ADR-13, see below**): the **alert layer becomes platform** — Test-Org and
    Prod-Org each carry the same two active Account Duplicate Rules (`actionOnInsert Allow`, `actionOnUpdate
    Allow`, `operationsOnInsert Alert + Report`, `operationsOnUpdate Report`,
    `securityOption EnforceSharingRules`, mirroring Prod's deployed `Standard_Account_Duplicate_Rule`
    shape verbatim). `Allow` is mandatory (AC4/AC5: nothing blocks a save or an import). The
    pre-save LWC/AppPage warning and the after-save FeedItem report are **deleted**: they warn a
    second time where the platform already warns, and the FeedItem fires after the save.
  - Measured Apex gaps that stay: the **cleanup list** (0 sets means the platform gives no list
    today) and the two matching semantics still to be measured — (a) umlaut equivalence
    Müller/Mueller: no `MatchingMethod` claims transliteration, falsifiable only by saving a
    fixture pair with identical `BillingCity` while the rule is active and reading the alert/set;
    (b) Rule C (identical name, both cities blank) — `blankValueBehavior MatchBlanks` is the only
    route and its effect must be measured the same way.
  - Governor limits: the platform matcher costs no SOQL on our side; the Apex cleanup scan keeps
    its measured bounds (2000 rows, 50 per bucket) and stays report-only (writes nothing, AC9).

## ADR-15 — One warning on our path, always ours (measured 2026-12-03, round 9; PO decision after 24229)

The PO's third round said: warning per rule, not per org — where the platform alerts stay silent, where it is
measured silent (website equality) our own warning has to appear and open the found customers; plus a falsifiable
negative (a customer nobody has → no warning at all); plus the owed number: does the colleague still end up with
the record for the name pair, since the standard rule refused that save.

**Decision: on the shipped entry point there is exactly one warning source, and it is ours. The org-based
suppression of ADR-14 is deleted.** The platform's own alert stays where it already works — the stock form — and
never competes on our path, because our path never lets its header block the save.

The API surface for that is verified by compile probe (`scripts/apex-probe.sh`, Test-Org, no data written):

| verified | probe answer |
|---|---|
| `Database.DMLOptions dml = new Database.DMLOptions();` | compiles |
| `dml.DuplicateRuleHeader.allowSave = true;` | compiles |
| `Database.insert(recs, dml);` | compiles |
| `dml.DuplicateRuleHeader.allowOverride` | `Variable does not exist: allowOverride` |
| `dml.DuplicateRuleHeader.informationalMessage` | `Variable does not exist: informationalMessage` |
| `dml.DuplicateRuleHeader.message` | `Variable does not exist: message` |

Consequence of the last three: the platform's alert text cannot be carried or re-styled from Apex, so the single
text on our path is the story's own alertText with the found customers linked. No org content is quoted in code.

**Build plan for the Developer (`AccountDuplicateController.createRecord` path only, order matters):**

```
rows = matcher(name, city, website)            // existing engine, no DML yet
if (rows not empty) {
    render warning(rows)                        // BEFORE any insert; each row a working link
    Database.DMLOptions dml = new Database.DMLOptions();
    dml.DuplicateRuleHeader.allowSave = true;   // verified above
    Database.insert(new List<SObject>{ rec }, dml);
} else {
    insert rec                                  // silent, unchanged
}
```

Falsifiable measurements this round must return, per org (Test-Org and Prod-Org, one insert each):

1. **website pair** (a new customer carrying the uos.com family's website): our warning lists the family members
   and each link opens; afterwards `SELECT COUNT() … Name = <created>` = 1. Prod baseline for the trio is real:
   13 Accounts, 12 with a website, 3 pairs by website equality (PO read-back 24227).
2. **name pair Mueller GmbH / Müller GmbH, one city**: exactly one warning text (ours), and the record IS saved —
   that is the PO's owed number; if `allowSave` does not actually save it, the criterion fails and the entry point
   must route the user to the existing record instead of creating one, which is a PO question, not a code fix.
3. **negative**: a customer whose website and name nobody has → zero warning rows, record saved. A round that
   warns on everything passes nothing.
4. **never-blocking on our path**: after each of 1–3, the colleague's record exists; nothing on our path ends in
   `DUPLICATES_DETECTED` reaching the user.

`platformAlerts` and the org list from ADR-14 are deleted from `lwc/customercreate/customercreate.js`: hand-keeping
a list of orgs was its only benefit and this design removes that cost. What remains org-independent is one fact
the platform itself enforces elsewhere: the stock form keeps its own alert, our path keeps ours, one per path.

## ADR-14 — Which layer carries the ONE warning in Prod (measured 2026-12-01, round 7; PO decision AC14)

The PO decided AC14: one warning per pair per path; where an active Duplicate Rule already alerts on the insert,
our release stays silent on that insert. In Prod that means the platform rule is the create-path warning and our
Apex warning is suppressed; in Test-Org our engine is the only source and must satisfy AC1a-prime.

**Suppression by detection is measured dead — Apex cannot read the platform rule.** Every route the compiler offers
was probed with `scripts/apex-probe.sh` against Test-Org; each names its own failure:

| attempted | compiler answer |
|---|---|
| `new DuplicateRuleOptions()` + `SaveOptions.setDuplicateRuleOptions` | `Invalid type: DuplicateRuleOptions` / `Invalid type: SaveOptions` |
| `new sObjectInsertOptions()`, `setNewRecord`, `setOverride` | compile failure (type invalid) |
| `Environment.name()`, `SaveOptions`, `Savepoint sp = new Savepoint()`, `Savepoint.setSavePoint(sp)` | `Variable does not exist: Environment`, `Type cannot be constructed: System.Savepoint`, `Method does not exist or incorrect signature: void setSavePoint(System.Savepoint)` |
| `$Tenant`, `$Setup` as Apex variables | `Variable does not exist: $Tenant`, `Variable does not exist: $Setup` |
| `[SELECT … FROM DuplicateRule]` | does not compile in either org (not an sObject) |
| `DmlException.getDuplicateRuleMatches()` | method does not exist in this org (round 6, `apex-probe.sh`) |

**Decision: the warning stays Apex-owned; the per-org suppression knob lives in the entry point's own JS, as
configuration, not as a platform read.** `lwc/customercreate/customercreate.js` derives `platformAlerts` from its
own `window.location.origin` against a named list of orgs that carry an active Account Duplicate Rule (Prod-Org,
read back: `isActive true`, `sortOrder 1`, `operationsOnInsert Alert` + `Report`) and passes it to
`AccountDuplicateController.precheck`. `platformAlerts == true` → the controller computes the pairs for the cleanup
report but emits **no** create-path text; the platform's „Use one of these records?" stays the single warning. In
Test-Org the flag is false, the flag-off path is what AC1a-prime must turn green.

Why not a setting record: a new field needs FLS — a new Permission Set — and this story's AC10a is 8 Users before
= 8 after with **no Permission Set created or deleted**; a per-org record would change that surface and add org
cleanup of a data row for one flag. The JS constant is metadata-free, cannot break FLS, and is falsifiable by the
same release measurement. Cost accepted: the list of orgs is hand-kept; if the standard rule is ever deactivated
in Prod the list must be updated with it. The release note names the file so the reader can find the switch.

**Falsifiable detector for the release (Tester/DevOps, Prod only, one insert):** create a customer carrying the
website of the uos.com family through our entry point and read back (a) the alert texts the user saw, (b)
`SELECT COUNT() … Name = <that name>`. Expected under this ADR: exactly one text — the platform's
„Use one of these records?" — and a row count that answers the AC5 question in Prod. The second pair (Mueller GmbH
vs Müller GmbH, same city) decides whether the standard rule covers the story's business definition at all;
without both numbers AC14 and the coverage row stay open.

**Predicted, not measured (Prod):** an Apex `insert` of a pair the standard rule matches throws
`DmlException … DUPLICATES_DETECTED` and the record is not saved — measured for our own rule in Test-Org
(`SCRUM497ControllerTest.platformRule_alertsBeforeSave_theApexInsertIsRejected`, round 6, survivor count 1), and
Prod's rule carries the same operation shape. If it holds at release, our entry point cannot create a
platform-matched record there, so the entry point must surface the platform's listing and never its own text.
**No probe-insert/rollback route is specified:** `System.Savepoint` exists in Apex but neither `save()` nor
`setSavePoint(sp)` compiles (`Type cannot be constructed: System.Savepoint`,
`Method does not exist or incorrect signature: void setSavePoint(System.Savepoint)`); anyone attempting that route
must first find a working signature with `scripts/apex-probe.sh`.



## ADR-13 — The platform duplicate rule cannot carry this story (measured 2026-12-01, round 6)

Everything below is a read-back of a command that ran; the decision reverses ADR-12's alert layer.

- **Carrying Prod's rule into Test-Org does not work.** Check-only validation of Prod-Org's own
  retrieved `Account.Standard_Account_Duplicate_Rule` (sortOrder 1) plus `Account.CUST497_WEBSITE`
  (sortOrder 3) and the matching-rule container against **Test-Org** —
  `sf project deploy validate --source-dir scratch/sr497-cand5 --target-org Test-Org --async`,
  job `0AfWU00000daLp30AE`, dry-run, **1/5 components, 4 component errors**, the org's own words:
  - `DuplicateRule Account.Standard_Account_Duplicate_Rule` → `Before you can activate this duplicate
    rule, all associated matching rules must be active and have their fields mapped.` AND
    `SortOrder must be in sequential order from 1.`
  - `MatchingRule Account.CUST497_WEBSITE` → `Before you change a matching rule, you must deactivate it.`
  - `DuplicateRule Account.CUST497_WEBSITE` → `This duplicate rule references a matching rule that
    doesn't exist. Update the referenced matching rule.`
  So `Standard_Account_Match_Rule_v1_0` is a **system rule with no source**: it cannot be activated in an
  org that never created it, and therefore no Duplicate Rule referencing it can be activated there.
  The @devops-agent rescue (retrieve the rule and its matching rule from Prod-Org, `--release-path`)
  is measured dead — the retrieval would land on the same two errors.
- **`SortOrder` is a per-object sequence that each org numbers separately.** Prod occupies sortOrder 1
  with its standard Account rule; Test-Org has no such rule (retrieve of
  `DuplicateRule:Account.Standard_Account_Duplicate_Rule` → "cannot be found", read back by the
  Developer). One branch file set therefore has no numbering that is sequential-from-1 in both orgs:
  the Prod drift gate named exactly `Account.CUST497_NAME_CITY: SortOrder must be in sequential order
  from 1.` (CI validation `0Afg500000HM9ndCAD`), and renumbering to 2 moves the same collision onto
  Test-Org. With the standard rule un-carriable (line above), the conflict has no solution → **the
  platform rules are out of the release, they cannot be aligned across both orgs.**
- **An Alert on insert is not non-blocking on the programmatic path.** Measured by the Developer's own
  test at head `b4fa423` (`SCRUM497ControllerTest.platformRule_alertsBeforeSave_theApexInsertIsRejected`):
  with the website rule active, an Apex insert of a match throws `DmlException … DUPLICATES_DETECTED —
  Wahrscheinliche Dublettes found for this customer. Use one of these records?` and the record is **not
  saved** (survivor count 1). AC4b/AC5 ("imports and saves are never blocked") therefore forbid using a
  platform Alert rule as this story's warning layer, independent of the ordering problem above.
- **Decision: the Apex layer stays the matcher and the warning; the branch carries no Duplicate Rule and
  no Matching Rule.** Concretely for @developer-agent: delete
  `force-app/main/default/duplicateRules/Account.CUST497_NAME_CITY.duplicateRule-meta.xml`,
  `…CUST497_WEBSITE.duplicateRule-meta.xml` and `force-app/main/default/matchingRules/Account.matchingRule-meta.xml`
  plus the manifests that deploy them (`scr497-phase7a/7b/-platform`), and drop
  `recordActionDeployments/Account_Duplicate_Actions.deployment-meta.xml` (round-5 decision: one placement,
  the layout's `customButtons`). Keep the Apex engine, the guard trigger, the cleanup report and ONE entry
  point (AppPage + layout link) — and restore the non-blocking pre-save warning surface the platform was
  supposed to replace, since the platform no longer warns anything.
- **Consequences for the acceptance criteria:** Prod-Org's pre-existing active `Standard_Account_Duplicate_Rule`
  stays untouched (it is Prod's own org state, not branch metadata) and is what already warns the user before
  a save there; our Apex warning adds the website/name pairs without blocking anything. `DuplicateRecordSet`
  stays 0 rows in both orgs (measured census) → the cleanup list stays Apex-computed, expected **3 business
  pairs** (the uos.com family, all `WEBSITE`), bounds printed (2000 rows / 50 per bucket), business rows and
  fixture rows counted separately. Coverage rows that read UNTESTED with the platform reason, never PASS:
  AC1a on `/lightning/o/Account/new`, and "the match list is readable in Apex" (`getDuplicateRuleMatches()`
  does not exist on `DmlException` in this org — a UI fact for the Tester).
- **AC10a stays measurable:** 8 Users before = 8 after; removing branch metadata grants nothing to anyone
  and takes nothing away — no Permission Set is created or deleted.
- **Corrected org read-backs (measured 2026-12-01 at head `708fb3f`; the earlier wording was wrong):**
  - `sf project retrieve start --metadata "DuplicateRule:*"` still returns standard rules WITHOUT branch source
    in both orgs — Test-Org: `Contact.Standard_Rule_for_Contacts_with_Duplicate_Leads`,
    `Lead.Standard_Rule_for_Leads_with_Duplicate_Contacts`; Prod-Org: its three incl. the standard Account rule.
    The release expectation is therefore **no `CUST497_*` Account Duplicate Rules in either org**, standard rules
    stay and must not be counted as missing.
  - Matching rules have no wildcard read-back: `--metadata "MatchingRule:*"` → `Nothing retrieved` (measured).
    The working enumeration is an **object-qualified named retrieve**: `--metadata "MatchingRule:Account.CUST497_CITY_NAME"`
    → `Created | Account | MatchingRules`. A rule that no longer exists answers
    `Entity of type 'MatchingRule' named '<name>' cannot be found` — that is the falsifiable "deleted" read-back
    the Tester/Developer must run per rule name, not a wildcard census.
  - `ruleStatus` in a **branch** file is only ever `Active` or `Inactive`. `ActivationFailed` is an org read-back
    state; the branch at `708fb3f` committed it twice, and the drift gate reddened with
    `Account.CUST497_CITY_NAME: The matching rule's status is invalid.`,
    `Account.CUST497_NAME_CITY: The matching rule's status is invalid.`,
    `Account.CUST497_NAME_CITY: SortOrder must be in sequential order from 1.` — never commit an org state back.
  - The committed `matchingRules/Account.matchingRule-meta.xml` holds **three** rules
    (`CUST497_CITY_NAME`, `CUST497_NAME_CITY` — both `ActivationFailed` — and `CUST497_WEBSITE` `Active`), so the
    fix is deleting the whole container file, not two entries; `CUST497_CITY_NAME` was the Developer's probe rule
    and it is in the branch, not only in the org.
- **Org-state cleanup precedes the test round** (Developer's action, Test-Org only): the WEBSITE rule is still
  `isActive true` with `Alert`+`Report`, so the Tester would measure a live platform rule that is not in the
  release — it warns AND blocks Apex inserts. Order, each step named by an org message: set the Duplicate Rule
  inactive first, deactivate the matching rules (`Before you change a matching rule, you must deactivate it.`),
  then delete both Duplicate Rules and the matching-rule container; read back `retrieve "DuplicateRule:*"` →
  only the two standard cross rules, and each named `MatchingRule:Account.<NAME>` retrieve → `cannot be found`.

## ADR-15 — The entry point's fill race: one check per event, a bounded retry inside the Apex chain (measured 2026-12-02, round 16)

Both halves of the round-16 fix are measured, not inferred:

- `import { LightningElement } from 'lwc'` was missing on this component only. House: `customerduplicates.js:4`, `betreungsuebergabe.js:1`, `scr428ContactForm.js:1` all carry it; `npm run lint` on the shipped file answered `35:49 error 'LightningElement' is not defined`. Without the import the compiled module evaluates `extends LightningElement` against an unbound name — that is the measured cmp symptom (definition delivered, 0 host elements). At head 915817c every one of the 5 `lwc/**/*.js` files carries the import (loop over `git ls-tree`).
- The framework does not write a typed value into `this.newName` when the onchange event fires, and `e.target.value` is still EMPTY at event time for the 2nd and 3rd input of a quick fill burst (timed probe at 3/6/9/12 s, page stayed `No probable duplicate found`). House for the event itself: `scr428ContactForm.js:26-29` (`handleName(e) { this.name = e.target.value; }`).

Decision: one handler per input takes the event value when it has one and fires one check; `runCheckPass(name, city, website, attempt)` re-runs on the *current* properties while they moved during the round trip — at most 2 retries — inside the promise chain, so the caller's promise resolves only after the final paint. `createRecord` still waits for the check (AC1a's ordering contract), and no `setTimeout` is needed (no LWC in the house uses one; `@lwc/lwc/no-async-operation` reddens it).

Alternative rejected — one pass reading the DOM: the race sits between the event and the write-back, so at event time neither the property nor the DOM holds the value yet (measured 0 rows for 12 s after three quick fills). A single pass cannot see it wherever it reads; a re-read after a round trip can.

Residual window, stated honestly: if the typed values move during the second retry, the painted list reflects that pass's values, not the last keystroke. Budget for the E2E fill pattern: 3 events × up to 3 passes = 9 precheck round trips ≈ 1 s (measured 134 ms and 110 ms per call), inside the spec's 9 s wait; per-page interaction, no governor limit at stake.

Open consequence for the next entry-point round: the handlers keep the previous value when the event carries an empty one — that is what the write-back race forces — so deliberately clearing a field leaves the list of the old value. No AC covers it and the retry cannot fix it (it compares against the previous pass). "Cleared means re-checked empty" needs the DOM value, and that is a PO decision first.

## Marker contract (production copy ↔ E2E — one contract, both sides)

The E2E asserts the *leading* literal, production prints it. Copy may extend a sentence, it must not rename its start — otherwise every copy change reddens the E2E. Shipped literals read from the file at head 915817c, spec assertions read from the spec at the same head:

| Literal | Printed by (component) | Asserted by the spec |
|---|---|---|
| `Nothing checked yet` | `checkState` before any fill | — |
| `Probable duplicates found` | `checkState` when the engine returned rows | `toContain('Probable duplicates found')` |
| `No probable duplicate found` | `checkState` when it returned none | `toContain('No probable duplicate found')` |
| `Saved: <name> — the probable-duplicate list above was shown BEFORE the save.` | `checkState` after a save | `toContain('Saved:')` |
| `Save customer anyway` | the save button's label | `getByRole('button', { name: 'Save customer anyway' })` |
| `Type a customer name first.` | `checkState` when no name is typed | — |
| `The duplicate check is not available for this reader — the save still works.` | FLS degradation (ADR-4) | — |
| `The customer could not be saved.` | save error | — |
| `This org runs its own duplicate alert at save time; this page adds no warning of its own.` | ADR-14's platformAlerts branch (Prod orgs only) | — (Prod-only surface) |
| `Customers that probably belong together` | cleanup page headline | `toContain('Customers that probably belong together')` |
| `United Oil & Gas` | the PO's business pair on the cleanup page | `toContain('United Oil & Gas')` |
| `2000` | the cap printed on the cleanup page | `toContain('2000')` |

## Governor-limit plan (documented risk + mitigation)

- Guard SOQL: **at most 2 queries per invocation** — one `WHERE BillingCity IN :cities` and one
  `WHERE Website IN :webs` (`List<String>` binds, chunks of ≤ 200 values → `2 × ceil(keys/200)`);
  skipped when the key list is empty. No SOQL inside a loop. Candidate sets stay small because they
  are pre-filtered by exact city/website equality; the fuzzy step runs client-side on candidates
  only (SCRUM-386 one-pass dbMap pattern).
- Import of N rows fires the trigger **once** with the whole list → SOQL cost stays O(distinct keys),
  never O(N) queries. Memory: keep only the batch's normalized keys + candidate rows; cap
  `MAX_CANDIDATES = 2000` and say so in the notification if the cap was hit.
- `overview()`: 1 query over the Account stock (324 today), O(n) bucketing by `normCity` +
  O(bucket²) inside a city bucket only, with `MAX_BUCKET = 50` guard; website pairs come from a
  Map, no quadratic pass. Today's whole-org scan is 324 rows — the cap keeps it linear-safe at 50 k.
- `System.enqueueJob` (queue) costs one job per save event, not per row.
- Test-Org runs **one broad Apex test run at a time** (memory 394/CI group `apex-test-org`): the
  Developer deploys with `--test-level RunSpecifiedTests --tests SCRUM497*`; the full suite belongs
  to CI.
- No Validation Rule is added → the "new ValidationRule on a standard object reddens every test class
  that can SAVE the record" trap (memory 442) does not apply; the guard must therefore be provably
  throw-free, and the test class that SAVES Accounts must keep working unchanged.

## Org steps (not source — DevOps/Tester read-back)

| Step | Where | Read-back that proves it |
|---|---|---|
| Component placed on the 4 Lightning Account record pages | FlexiPage lives in the Org, repo tracks Classic layouts only (house 432/468) | open an Account record in the UI as a Standard User; screenshot in the E2E spec |
| AppPages activated for the profiles that can read Account | Setup → App Pages | open both pages as that user; count stays = the users who can read Account |
| OWD `Account` unchanged | Setup → Permission Settings | screenshot + "users who can create Account" count before/after (must be equal, AC10) |

## Test scope (technical acceptance criteria the Architect adds)

- **Pairing unit test** (`SCRUM497DuplicatePairTest`, SOQL/DML-free): `Mueller GmbH` vs
  `Müller GmbH` in one city → 1 pair; `MUELLER GMBH`, `Mueller  GmbH` → same pair (AC2);
  different website `mueller.de` with different name+city → Rule B hit (AC3); clearly different
  name/city/website → **0 rows** (AC4, falsifiable: the assert must be able to fail).
- **Negative-access test** (`SCRUM497DuplicateFlsTest`): under `System.runAs` of a user that cannot
  open a specific existing customer, assert that the pair row for that customer is absent —
  and assert `SObject.describe(...).isAccessible()` state as the falsifiable half (memory 430/470:
  a probe that cannot fail proves nothing; keep only the SELECT inside the try).
- **Import criterion** (AC7): a bulk insert of N `TEST-SCRUM497-*` fixtures must save **all N** rows
  and produce exactly one summary with `N imported / X flagged`, `X > 0` measured.
- **Notification artefacts cannot be asserted in `@isTest`** — the house guards FeedItem posts with
  `if (!Test.isRunningTest())` (SCRUM-319). Evidence for AC1/AC6/AC7 is therefore an **org read-back**
  (`sf data query --query "SELECT Id, ParentId, Body FROM FeedItem"`, house route; note EmailMessage/Task
  hold 0 rows in Test-Org, memory 471) plus the Playwright E2E. A criterion backed only by a manual
  run is untested.
- **AC5/AC9 proof**: read the three attributes of the existing customers before and after the save
  (byte-equal) and assert the guard wrote nothing (`SELECT Account.Name, BillingCity, Website` diff).
- **E2E** `tests/e2e/SCRUM-497-customer-duplicates.spec.ts`: frontdoor.jsp session only (Tester skill
  `salesforce-playwright-session`), no `networkidle` on Lightning pages, probed locators only.

## Offene Punkte (do not block the implementation; owner named)

- [ ] @po-agent AC1's "before the new record is saved": confirm the wording means "the colleague is
  informed before committing to the record" — a trigger cannot paint a non-blocking message, so
  the in-app warning lands after the save while the pre-save AppPage covers the literal reading.
- [ ] @po-agent Rule A needs a non-blank city on both sides (PO definition). 313 of 324 customers
  carry no city, so the name rule is nearly inert in reality. Decide only if wanted: also treat
  "both cities blank" as a Rule A candidate (that widens hits; it is **not** in today's scope).
- [ ] @developer-agent If the org's AppPage activation turns out to need a profile-level Lightning
  permission for some reader, the fallback surface without any new rights is the `lightning__RecordPage`
  component on the Account layouts plus the FeedItem notification; state which one you shipped.
- [ ] @tester-agent AC8's measured pair count on live data is **3** (website rule) and **0** for the
  name rule — say so in the coverage table instead of marking a zero row PASS.
