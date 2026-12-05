# SCRUM-504 — DevOps Notizen (Deployment-Station, 05.12.2026)

## Station (measured)
SCRUM-504 = Status `Deployment`, Assignee devops-agent → merge station is mine.

## Merge-Gates (measured, not recalled)
- PR #233 head `8db009d985aed4c901b75ee2f0990c6c57445ec2`, base master, `mergeStateStatus CLEAN`, `mergeable MERGEABLE`, `reviewDecision ""` (shared-account self-review shape), changedFiles 44.
- CI run **47502626542**, `head_sha` byte-identical to the PR head, `status completed`, `conclusion success`; per-check: Lint & Format (advisory) pass, Apex tests independent of the org pass, Metadata/Apex & Session Smoke pass, **Prod-Org Drift Gate pass (18m24s, job 145619943180)**, README aus Release Notes pass.
- Drift-Gate-Verdict from the job log: `No component drift, no test failure beyond the expected pre-release ones.` plus `##[warning] 4 test(s) cannot see new fields yet — expected before release, not gated.` → pre-release self-trip class, no `##[error]` fixture line.
- Approval: GitHub review `6201788907` (state COMMENTED, first line `APPROVED`) pinned at head `0153aee078ab` + Jira comment **24294** (Architect-Agent, "APPROVED", names 0153aee). Delta `0153aee078ab..8db009d` = 4 added files, all outside `force-app/`:
  `docs/SCRUM-504-notizen-tester.md`, `tests/e2e/SCRUM-504-last-contact.spec.ts`, `tests/e2e/scr504-cleanup.apex`, `tests/e2e/scr504-seed.apex` → the design approval carries onto the merged head.
- Test verdict on record: Jira comment **24295** (Tester-Agent, no defects, one UI case NOT COVERED pending FlexiPage activation).

## Merge result
- Previous master `e3b11d83b054b4bc5465ae354bf7a57b109bb672` → new master `fead0bc8ef033fdb169d8aefe3741a0e7dcd4c37` (`[SCRUM-504] Letzter echter Kontakt auf dem Account (#233)`), merged with `gh pr merge 233 --squash --match-head-commit 8db009d…`.
- Proof the squash carried the measured head: `git diff --name-only 8db009d <new-master>` = **0** files; `git diff --name-only <prev-master> <new-master>` = **44** = PR changedFiles.
- Local `master` synced by ref (`git fetch origin master:master`), shared checkout never switched.

## Open for the Release station (NOT authorized yet — needs column `Release` + devops-agent)
From the Tester's handoff (24295) and the Architect's decision 1 (24294):
1. `SCRUM504_LastContact` RecordPage FlexiPage is deployed but NOT active — a deployed RecordPage FlexiPage does not activate itself (Haus 460); activation is a Setup-UI action (User/DevOps). Until then the customer-page widget is invisible; the list works via WebLink `/lightning/cmp/c__scr504AttentionList`.
2. Permission Sets in Prod: `SCRUM504_LastContact` (read) → every user allowed to see Accounts; `SCRUM504_LastContact_System` (edit) → DevOps/admins only (Architect rule). Deploy alone is half the work — assign and read back.
3. Rebuilder `runOnce` (Chunk 200) + Scheduler `0 0 3 ?` have to be established in Prod and read back (CronTrigger WAITING).
4. Prod deploy source: current `origin/master` in a fresh detached worktree — a Prod deploy from an older commit is blocked by the deploy guard (measured on SCRUM-497 today).
