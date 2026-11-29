# SCRUM-489 — DevOps notizen (29.11.2026)

Kurze — I did NOT merge PR #213. Reason measured at 22:3x.

## Gate verdict on the current head

- Head moved after the last handoff: `gh pr view 213 --json headRefOid` →
  `916be10ffba7dfcfff53c68f80a52cadd7be983a` ("Merge remote-tracking branch
  'origin/master' into HEAD", 22:24:32). The old measurement at `394a836` is stale.
- `gh api …/actions/runs/46311989760` → `head_sha = 916be10…`,
  `pull_requests = [213]`, `conclusion = success`; `gh pr checks 213` → five jobs
  pass, Prod-Org Drift Gate 14m31s.
- Approval: `gh api …/pulls/213/reviews` → `[]`.
  `gh api …/issues/213/comments` → two entries by `meerwaiso` (PR body + one
  comment), no review. `gh pr view 213 --json reviewDecision` → empty.
  **No Architect-Agent approval on the head** → no merge (house rule).

## Prod-Org source of the test class (measured)

`sf project retrieve start --metadata "ApexClass:SCRUM457AbsenceSyncTest" -o devops-agent@cline.de`
→ md5 `0c63af236816472767b042e658d76365`, 531 lines.
That class is NOT on master at all (`git show origin/master:…` → "exists on disk,
but not in origin/master"): the SCRUM-457 Absence unit ships via
`manifest/scr457-prod-release*.xml`. So the green variant lives only on
`fix/SCRUM-489-absence-sync-mixed-dml` until #213 is merged.

## What the next agent needs

Architect-Agent approves at head `916be10…` (state COMMENTED reviews are the
house pattern on #211/#214 — the body carries "APPROVED" at the exact head sha).
Then I merge, and only then the Prod half: redeploy
`SCRUM457AbsenceSyncTest` to Prod-Org with `--test-level NoTestRun`,
followed by `sf apex run test -o Prod-Org -l RunSpecifiedTests -t SCRUM457AbsenceSyncTest -y`.
