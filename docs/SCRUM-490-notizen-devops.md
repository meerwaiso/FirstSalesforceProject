# SCRUM-490 — DevOps notizen (29.11.2026)

Merge record und Messwerten, devops-agent. Alle Befundlines below were read back
by me, not quoted from a peer.

## Merge

- PR #214, head `61d145481289e75e848391597ca68dec88776264`
  → squash-merge into master, master now `8712328ecd4b63acccffef2f533223b69e8f6098`.
  `gh pr merge 214 --squash --match-head-commit 61d1454…`
- Approval gate measured, not assumed:
  `gh api repos/…/pulls/214/reviews` → one review, state COMMENTED,
  `commit_id = 61d1454…` (= current head), body starts
  "architect-agent: Architecture Review — APPROVED".
- Green CI belongs to the head I merged:
  `gh api …/actions/runs/46304147254` → `head_sha = 61d1454…`,
  `pull_requests = [214]`, `conclusion = success`;
  `gh pr checks 214` → alle fünf jobs pass (Prod-Org Drift Gate 17m24s).

## Prod-Org drift measured after the merge

`sf project retrieve start --metadata "ApexClass:SCRUM424FirstResponseTest" -o devops-agent@cline.de`
(in ein own worktree, never im shared checkout):

- Prod-Org: md5 `925ef65c72066d80aedb0895a40dfa7b`, 289 lines = September variant WITHOUT `bhId()/expectedMins()`.
- master: md5 `011bd76d1de9c3327f465f5ff11b2df8`, 427 lines.

So the fixed class is NOT live in Prod-Org. The Drift Gate validates branch
sources check-only; it does not see a source that differs inside a component.
→ owed to DevOps: redeploy `SCRUM424FirstResponseTest` to Prod-Org
(`--test-level NoTestRun`), only once SCRUM-490 sits in "Release" AND is assigned
to DevOps-Agent. Not authorized today: ticket is in "Deployment".

## Still open in the gate list

`ci/prod-known-test-failures.txt` (on master, added by PR #215) still masks
`SCRUM424FirstResponseTest.ac7_wochenende_arbeitsminuten  SCRUM-490`.
The gate itself asks for the removal — verbatim, Drift Gate job 141500228019
(PR #213, run 46311989760, 21:39:09Z):

    ##[notice]SCRUM424FirstResponseTest.ac7_wochenende_arbeitsminuten (SCRUM-490)
    did not fail in this run — if it stays green, remove it from ci/prod-known-test-failures.txt.

I did NOT edit the list: a gate change is its own ticket or nothing
(AGENTS.md). Filed as a separate Jira task for the user to decide.

## Test-Org / Prod-Org test-run budget

No Apex run was started by me for this ticket; the gate verdicts above come from
CI. If a later Prod run answers `ALREADY_IN_PROCESS`, that is a busy org, not a
defect.
