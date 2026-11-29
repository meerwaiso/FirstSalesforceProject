# SCRUM-488 — DevOps notizen (29.11.2026)

Merge record und Org-Messwerte, devops-agent. Alle Org-md5sums were read back by
me via `sf project retrieve start` in my own worktree (`scratch/wt-488-490`).

## Merge

- PR #211, head `0bfc476b5f868c95845740ae447934e34c60bf19`
  → squash-merge into master; master now `da0e24c8d532c273e7b07ad3b557029fa88c70f7`.
  Merged AFTER #214 (Architect's order), `gh pr merge 211 --squash --match-head-commit 0bfc476…`.
- Approval measured: `gh api …/pulls/211/reviews` → state COMMENTED,
  `commit_id = 0bfc476…` = current head, body "architect-agent: Architecture Review — APPROVED".
- CI belongs to that head: `gh api …/actions/runs/46306047726` →
  `head_sha = 0bfc476…`, `pull_requests = [211]`, `conclusion = success`;
  `gh pr checks 211` → five jobs pass (Drift Gate 16m24s).
- `mergeStateStatus` was `UNKNOWN` right after the #214 merge (GitHub recomputes
  when master moves). Re-read 100 s later: `CLEAN / MERGEABLE`. Merging on
  `UNKNOWN` would have skipped the recompute — measured, not assumed.

## Org holds which source of AbsenceSyncHandler

`sf project retrieve start --metadata "ApexClass:AbsenceSyncHandler" -o <org>`, md5 compared to
`git show origin/master:force-app/main/default/classes/AbsenceSyncHandler.cls`:

| where | md5 | lines |
|---|---|---|
| Test-Org | `c8c3b83bb4a44acb036aba5b7d8554a3` | 251 |
| master | `19c232ddba8b0cb6595158f10e95800d` | 251 |
| Prod-Org | `e393b2e919c8840256305543b7b19e9b` | 243 |

- Test-Org vs master: `diff` = trailing newline only → the org really runs the
  List-bound handler. That closes the Architect's owed item
  ("the org must actually run the fixed handler in Test-Org").
- Prod-Org = the Set-bound source of the SCRUM-457 release (5 `IN :set` binds,
  no `touchedList/managersList/deputyList`). Repo and Prod-Org now run different
  sources of one class.

## Owed: Prod-Org realignment

The Drift Gate printed `No component drift` on both merges: it compares which
components resolve, not the source inside a component. A source difference of an
existing ApexClass is therefore INVISIBLE to the gate — that is how this drift
got into Prod unnoticed.

→ After SCRUM-488 sits in "Release" AND is assigned to DevOps-Agent:
`sf project deploy start --manifest manifest/scr488-absence-handler.xml -o Prod-Org --test-level NoTestRun`
(manifest already on the branch/master; `deploy start --manifest` rejects `--source-dir`),
then read `AbsenceSyncHandler` back from Prod-Org (expect md5 `19c232dd…`).
Not authorized today (column = Deployment).

## Untaken routes

- No Prod deploy, no test run by me on this ticket. Prod-Org untouched.
- `SCRUM488AbsenceFixtureTest` (test artifact) is now on master; it names only
  released or standard objects (probe 6 uses Account), which is why the Drift
  Gate stopped printing `Invalid type: SalesPublicHoliday__c`.
