# SCRUM-497 Tester notizen

Measurement log for the Tester pass. One line per hard-won fact; the command that
produced it is named. Read this file first after every compaction.

## Ticket state / handoff facts (read back, not recalled)
- Ticket SCRUM-497: status `Testen`, assignee `tester-agent` (read back via jira_get_issue fields=status,assignee, 2026-12-01).
- Branch `feature/SCRUM-497-customer-duplicate-warning`, head `6a79822` (pushed by Developer, approved by Architect).
- PR #229. Worktree used: `FirstSalesforceProject/wt-scr497` (the Developer's, already on the ticket branch; I did not create a second one because git refuses two worktrees per branch).

## Org read-backs by me (Test-Org, 2026-12-01)
- `sf data query --use-tooling-api "SELECT DeveloperName, Type, ManageableState, MasterLabel FROM FlexiPage"` -> 11 FlexiPages, exactly one RecordPage (`BetreuungsuebergabePage`, User), two SCRUM-497 AppPages: `Customer_Duplicate_Overview` (= "Kunden-Dublettes-Uebersicht"), `New_Customer_checked` (= "New Customer (checked)"), both `unmanaged`. No `Duplicate_Check_Before_Save` -> matches the Architect's round-3 read.
- `sf data query --use-tooling-api "SELECT Name, BillingCity, Website FROM Account WHERE Name LIKE 'TEST-SCRUM497%'"` -> **0 records**. No SCRUM-497 fixtures exist in the org, so every name-rule criterion (AC2/AC6) needs fixtures I seed myself.
- WebLink read-back pending (query with `Protected` rejected: `unexpected token: 'Protected'`; retry without it).

## Expected counts handed to me (must travel into the coverage table, PO comment 24143 / Architect 24144)
- Live Test-Org: 324 Accounts, 11 with BillingCity, 25 with Website.
- Deployed `cleanupList()` (Architect probe 17:30): **3 rows listed, all `WEBSITE`** = United Oil & Gas Corp. <-> UK <-> Singapore; `fixtureRows` 3155 counted not listed; `fixtureFamilies` e2e, probe, tempfirma, test; `truncated=false`; limit 2000 / maxBucket 50; NAME_CITY 0, NAME_NO_CITY 0 business pairs.
- Developer's round-3 figures (2000 rows / 81+1919 / truncated=true) do NOT reproduce on this head - report the Architect table, and never a row count as a pair count.
- 8 Users; 0 of 95 repo Permission Set files grant Account object-level rights (CRUD = OWD only).
- Rule A (name+city) live = 0 pairs. The "1 pair" the Developer measured is wrong: UOS Corp (New York) and UOS Singapore have different cities, that pair is a WEBSITE pair.
- Rule C live = only another ticket's fixture pair (PROBE-384-AC2), business count 0.

## AC list (13 criteria, ticket comments 24125/24126/24127 + PO 24142)
AC1 pre-save warning + name/city/website + link | AC2 name variants Mueller/MUELLER/extra space | AC3 website rule | AC4 negative 0 hits | AC5 never blocks + existing fields unchanged | AC6 same check on edit, self never listed | AC7 import stays whole, N/summary X flagged (X>0) | AC8 cleanup list + link + >=1 real pair measured | AC9 nothing automatic | AC10 rights unchanged (10a measured 8 Users, 10b UNTESTED) | AC11 reachability both halves | AC12 link target must be opened | AC13 cleanup list = 3 business pairs.
