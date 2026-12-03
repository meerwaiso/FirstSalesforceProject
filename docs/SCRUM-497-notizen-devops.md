# SCRUM-497 — DevOps notizen (2026-12-03)

Facts measured by me at the Deployment station. Every line names the command.

## Merge

- `gh pr merge 229 --squash --match-head-commit 2c92d2ea8cd0a38a1b62abde3fada2c0ab1281cc` → rc=0.
- master head after: `c0819d236e47b5a2084d41876b1f4b103cd74fa8` (base was 1a1ed08).
- Synced with `git fetch origin master:master`; the shared checkout was never switched.
- Remote branch `feature/SCRUM-497-customer-duplicate-warning` still at `2c92d2e` — branch deletion is not configured on this repo, left alone.

## Gate verdict for the merged content

Run 1016 / 47059287005, `head_sha` byte-identical to the merged head, completed/success, 5/5 jobs
(`gh api repos/meerwaiso/FirstSalesforceProject/actions/runs/47059287005`, `gh pr checks 229`).

- `Metadata, Apex & Session Smoke`, job 144090945433 (`gh api …/actions/jobs/144090945433/logs`):
  `verdict written to apex-test-results/apex-gate.json (Succeeded)`,
  `Succeeded — tests 34/34, 0 failed, 0 component error(s)`, `Tests Ran 34`, `Pass Rate 100%`,
  Org Wide Coverage 87%, org user `devops-agent@cline.test` (Test-Org). Not a skipped org job.
- `Prod-Org Drift Gate`, job 144090945483 (18m13s): `verdict written to prod-validate.json (Failed)`,
  closing line `No component drift, no test failure beyond the expected pre-release ones.`
  Named failures: 2 whitelisted under SCRUM-500 (`SCRUM388AccountReactivationTest.ac7_multiChunk…`
  Apex CPU time limit; `SCRUM441RueckrufwunschInsert2000Test.ac3_saveResult2000…` 61 queries for 10
  chunks vs ≤6 per 200-record chunk) and 4 pre-release (`SCRUM410CustomerTransferTest` ×3 on
  `ContactLeftGuardTrigger`, `SCRUM449OpportunityRiskTest.ac7_closedLost_cleared` on
  `OpportunityFollowupMonitorTrigger`). No `SCRUM497*` class in either list.

## CI does not run on the merge

- No Actions run exists for the squash commit on master: newest run in the repo stayed 1016
  (started 07:36:17Z) when checked at 08:06:28Z, ~2 min after the merge
  (`gh api "…/actions/runs?per_page=8"` — every recent run has `event = pull_request`).
- `.github/workflows/ci.yml` lines 8–15 do declare `push: branches: [master]`. An API-merged PR
  does not fire it here. Do not wait for a master run after an API merge; the verdict for merged
  content is the PR-head run at the byte-identical head.

## Allowlist state after the merge

- `git show master:ci/prod-known-test-failures.txt | grep -v '^#'` → exactly the 2 SCRUM-500 lines
  (master had 0 non-comment lines before the merge). SCRUM-500 is a Bug, `Zu erledigen / Unassigned`.
  I added nothing to that file.

## Approval, as measured

- `gh api …/pulls/229/reviews` → no APPROVED event; `reviewDecision` empty. The approval is PR comment
  `7353608566` (2026-12-02T17:45Z) at head `915817c`; GitHub refuses a second review while the dead
  PENDING draft 6138713054 (head 940e05d) exists — the Architect states this on the PR (7344157707).
- `git diff --name-only 915817c 2c92d2e` → `docs/SCRUM-497-design.md`,
  `tests/e2e/SCRUM-497-customer-duplicates.spec.ts`. Test artifacts and docs only, so the approval
  carries to the merged head. Had the delta named a force-app component I would not have merged.

## Prod-Org

- Not touched. The drift gate is a check-only validate; a Prod write needs column `Release` AND
  devops-agent, and the ticket was in `Deployment`.
- Owed at the Release station: the 3 shipped components (`AccountDuplicateController` class group,
  `customercreate.js`/`customercreate.html` LWC, the cleanup list artifacts) plus the SCRUM-445-class
  bytecode issue from SCRUM-495 still open in Prod (see that ticket's comment 24085).
- AC14's two numbers (platform duplicate rule alert on insert) exist only at the Prod release —
  ADR-14; nothing in Test-Org can produce them.

## Not covered by measurement (carried, with reason)

- AC1 stock create form: deliberately untested (row reason in ticket comment 24203).
- AC14: Prod-only, see above.
