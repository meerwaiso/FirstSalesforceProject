# SCRUM-487 — notizen (architect-agent, 2026-11-29)

Read this first after any compaction. Every value below was read back by the named command on 2026-11-29; nothing here is assumed.

## Org reads (Test-Org, alias `Test-Org`, user `devops-agent@cline.test`)

- Lead postal-code field is **`PostalCode`** `String(20)`; `AddressZipCode` does not exist on Lead — `sf sobject describe -o Test-Org -s Lead --json` (68 fields; JSON nests under `result.fields`).
- `sf sobject describe` flags are **`-o/-s`**, not `--object`; `--json-only` is not a flag.
- Leads total **71**; with PostalCode **2** (`27215`, `32306`), blank **69**; open = 49 `Open - Not Contacted` + 13 `Working - Contacted`; closed 5+4.
- Open leads per owner: Meerwais Osmani **17**, devops-agent **45**. `Last_Attempt_Date__c` populated on **4** of 71. `LeadSource`: Web 8, Purchased List 7, Email 7, Phone Inquiry 4, Partner Referral 4, blank 41.
- SOQL owner field = **`OwnerId`**; `Owner` → `No such column 'Owner' on entity 'Lead'`.
- Aggregate `GROUPBY` / `GROUP ON` / `COUNT(...)` **all rejected on Lead** (5 syntaxes). Capacity count must be `SELECT Id, OwnerId FROM Lead WHERE Status IN ('Open - Not Contacted','Working - Contacted') AND OwnerId IN :ids` → **62 rows** today; count in Apex.
- `User`: **8 rows, all `IsActive=true`, `ManagerId` NULL on all 8** (SCRUM-483 F7 still true). Only 2 real sales users → AC6's 3-colleague region needs a created User + roster rows.
- `DiscountApprovalManager__c`: **2 rows in Test-Org**, **0 in Prod-Org** (SCRUM-486).
- **`Absence__c` exists in Test-Org** (SCRUM-457): `Absent_User__c`, `Deputy__c` Lookup→User, `Start__c`/`End__c` `Date`; **2 rows** (Meerwais 2026-10-31…2026-11-20; Automated Process 2026-11-02…2026-11-12) — neither covers 2026-11-29.
- `Absence__c` **not in Prod-Org** (`sObject type 'Absence__c' is not supported`) and **not on `origin/master`**; SCRUM-457 sits „Erledigt“, Unassigned, updated 2026-11-21.
- PSs `SCRUM457_AbsenceRead` / `_Write` / `_Absence_Teamleitung` assigned to devops-agent **and** Meerwais (`SELECT Id, Assignee.Name, PermissionSet.Name FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM457%'` — the join field is `PermissionSet.Name`; `PermissionSetName` does not exist).
- `scripts/fls-check.sh Absence__c Start__c Test-Org` → exists, granted by those 3 PSs, assigned to 2 users.
- `SalesHandoverFallback__c` (SCRUM-483, released): **0 rows**.
- `origin/master` head at survey time: **075667d72bccfdad6d9c9de4b7f4dbd481b5c9ab**.

## Commands that behaved differently than expected

- `sf data query` aggregate syntax: see above (Lead rejects GROUPBY). Do not retry syntaxes.
- `PermissionSetName` / `CustomField.Name` are not queryable column names; use `PermissionSet.Name` / Tooling-API `FieldDefinition` with `EntityDefinition.QualifiedApiName`.
- `ScheduledJob` is **not queryable** (`INVALID_TYPE` plain and `--use-tooling-api`) — read-back for the nightly rule goes via `AsyncApexJob` and `CronTrigger` rows (house SCRUM-449).
- `scripts/` exists on this checkout (`fls-check.sh`, `fls-gate.py`, `apex-probe.sh`); `manifest/` directory is empty in the SCRUM-424 checkout.
- `git worktree add` refused on a non-empty path → the design doc was written to scratch, then copied into the worktree.

## Dependencies found (not cleanup)

1. SCRUM-486: roster table 0 rows in Prod → region rule has no input.
2. SCRUM-457: `Absence__c` lives only in Test-Org → AC7/AC8 not demonstrable in Prod; Prod-Org Drift Gate reddens when our tests touch it.
