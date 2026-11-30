# SCRUM-441 — DevOps-Notizen (Prod release)

Ticket: SCRUM-441 (Bug, PO-finding, SCRUM-440). Board: Release / devops-agent → Prod-Deploy authorised.
Repo head I work on: `38fe3d871306dd7a3b9d47244981149b6448fac9` (origin/master, after PR #216 squash-merge).
Worktree: `.hermes/wt-441` (git worktree, detached at that sha) — never the shared checkout.

## Measured, with the command

- Org aliases (`sf org list`): Prod-Org = `devops-agent@cline.de`, Test-Org = `devops-agent@cline.test` (IS-DEFAULT).
  Every org write carries `-o devops-agent@cline.de` explicitly — without it the write lands in Test-Org silently.
- Prod BEFORE the deploy (`sf project retrieve start --metadata "ApexTrigger:OpportunityOverdueReset" --metadata "ApexClass:RueckrufTaskHandler" -o devops-agent@cline.de`,
  then `git diff --stat` in the worktree, i.e. retrieved-Prod vs master):
  `RueckrufTaskHandler.cls 43 +/-` , `OpportunityOverdueReset.trigger 4 +-` , `trigger-meta.xml 6 +-`.
  Prod copies saved in `.hermes/prod-before-441/` — `grep -c handleAfterInsert` = 0 in both: the Bug is live in Prod.
- Prod trigger insert branch (retrieved source): `if (Trigger.isInsert) { OpenOpportunityRollupHandler.onOpportunityInsert(Trigger.new); }` —
  the Rueckruf call exists only in the isUpdate branch.
- Prod `RueckrufTaskHandler` public methods (retrieved source): only `handleAfterUpdate`; no `handleAfterInsert`.
- Master handler is self-contained: `git show origin/master:force-app/main/default/classes/RueckrufTaskHandler.cls`
  declares `handleAfterUpdate`, `handleAfterInsert`, private `applyTaskDecision`, static `hasFired`/`hasFiredInsert`,
  `SUBJECT_PREFIX = 'Rückruf: '`. No reference to any other class → a 2-member manifest is complete.
- Opportunity Rueckruf fields in Prod (`sf data query -t -q "SELECT EntityDefinitionId, QualifiedApiName FROM FieldDefinition WHERE EntityDefinitionId='Opportunity' AND QualifiedApiName LIKE 'Rueckruf%'"`):
  `Rueckruf_am__c`, `Rueckruf_desired__c`.
- `FieldDefinition` has no `Name` on `EntityDefinition` (use `EntityDefinitionId`), no `CamelCaseName`, no `Type`.
  `ApexTrigger` has no `Active` column → trigger-active state is not readable that way; behaviour is the proof.
- Master's trigger-meta.xml is the pretty form with `<status>Active</status>`; Prod's retrieved meta is the
  one-liner without `<status>`. Deploying master's form therefore states Active explicitly.

## Release manifest

`manifest/scr441-prod-release.xml` — 2 members: `ApexClass:RueckrufTaskHandler`, `ApexTrigger:OpportunityOverdueReset`.
No Permission Set, no field, no Layout (the Bug implies no CRUD/FLS change; PO comment 24025 says the same).

## Sequence that ran

1. `sf project deploy validate --manifest manifest/scr441-prod-release.xml -o devops-agent@cline.de -l RunRelevantTests --wait 20`
2. `sf project deploy start --manifest manifest/scr441-prod-release.xml -o devops-agent@cline.de --test-level NoTestRun`
3. read-backs: retrieve again, `git diff --empty` means Prod == master; layout field count; one Prod fixture insert + Task count.

## Open / not verifiable

- Post-merge CI on the master push (`check-suites/125515004123`) read `status queued`, `conclusion null` — not measured green; reported as unmeasured.
