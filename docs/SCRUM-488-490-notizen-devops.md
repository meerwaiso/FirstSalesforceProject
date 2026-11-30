# SCRUM-488 + SCRUM-490 — DevOps-Notizen (Prod release)

Verifiziert an Prod-Org = `devops-agent@cline.de` (orgId 00Dg500000DkTtzEAF). Test-Org = `devops-agent@cline.test` ist IS-DEFAULT — every write below carries `-o devops-agent@cline.de` explicitly.

## Board state read back (authorization)

| Ticket | Status | Assignee | Prod deploy |
|---|---|---|---|
| SCRUM-488 | Release | devops-agent | **armed** |
| SCRUM-490 | Release | devops-agent | **armed** |
| SCRUM-489 | Testen | tester-agent | not armed — stays drift |
| SCRUM-493 | Erledigt | po-agent | not armed — stays drift |

## Before (measured, not inferred)

`sf project retrieve start --metadata "ApexClass:AbsenceSyncHandler" --metadata "ApexTrigger:AbsenceSyncTrigger" --metadata "ApexClass:SCRUM488AbsenceFixtureTest" --metadata "ApexClass:SCRUM424FirstResponseTest" -o devops-agent@cline.de` into the detached worktree `Salesforce/wt-release-488-490` at `c8ce3f9`:

- Prod `AbsenceSyncHandler.cls`: binds Id-sets directly (`WHERE Deputy__c IN :touchedUsers`, `:managers`, `:deputyIds`) — the 20-line pre-state of the SCRUM-488 repair.
- Prod `SCRUM424FirstResponseTest.cls`: helper `bhId()` + `expectedMins()` summing `BusinessHours.isWithin`, selects `CreatedDate` — 175 lines away from master's copy.
- Prod `AbsenceSyncTrigger.trigger`: 2-line delta vs master = EOF newline only.
- Prod `SCRUM488AbsenceFixtureTest`: `Entity of type 'ApexClass' named 'SCRUM488AbsenceFixtureTest' cannot be found` → absent.
- BEFORE copies kept at `.hermes/…/cache/scratch/prod-before-488-490/*.PROD` (6 files).

After the retrieve the worktree was restored with `git checkout -- force-app` → 0 dirty, so the deploy source is master's copy.

## Manifest

`manifest/scr488-490-prod-release.xml` — 4 members: ApexClass `AbsenceSyncHandler`, `SCRUM488AbsenceFixtureTest`, `SCRUM424FirstResponseTest`; ApexTrigger `AbsenceSyncTrigger`. Every member verified on disk in this worktree (`find force-app -name "<member>.*"` → both `.cls`/`.trigger` and its `-meta.xml`).

## Commands owed, in house order

1. branch + commit (manifest + this file) → PR → CI green at the merged head + Architect approval → squash merge with `--match-head-commit`.
2. `sf project deploy validate --manifest manifest/scr488-490-prod-release.xml -o devops-agent@cline.de -l RunRelevantTests` — findings classified by name before deploying.
3. `sf project deploy start --manifest … -o devops-agent@cline.de --test-level NoTestRun`.
4. Prod Apex proof: `sf apex run test -o devops-agent@cline.de -l RunSpecifiedTests -n <the three test classes>`.
5. tags `release/2026-11-30-SCRUM-488` and `release/2026-11-30-SCRUM-490` at the metadata merge commit.
