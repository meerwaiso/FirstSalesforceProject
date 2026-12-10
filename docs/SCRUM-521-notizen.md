# SCRUM-521 — Developer-Notizen

## Org-Fakten (verifiziert 2026-12-10, Test-Org)
- **Multi-Currency: AUS.** Route 1: `SELECT Id FROM DatedConversionRate` → INVALID_TYPE "sObject type not supported" (Objekt existiert nur bei Multi-Currency). Route 2: Describe Opportunity + Organization → kein einziges Currency-Feld. → PO-Entscheid erfüllt: Design steht wie gehabt, kein Architect-Return nötig.
- Opportunity.Amount: currency, **precision 18, scale 2** (Describe). IsWon/IsClosed/CloseDate/StageName/AccountId = Standard, vorhanden.
- **Account-Hierarchie-Feld heißt in diesem Org `ParentId`, NICHT `ParentAccountId`** (Design sagt ParentAccountId — ABWEICHUNG). Route 1: Describe Account → nur `ParentId`, kein `ParentAccountId`. Route 2: `SELECT Id, ParentAccountId` → "No such column"; `SELECT Id, ParentId` → erfolgreich. Alle SOQL/Trigger/Formeln müssen `ParentId` verwenden; `Is_Group_Root__c`-Formel = `ISBLANK(ParentId)`. Im Handoff benennen.
- `Is_Key_Account__c` existiert (SCRUM-471) ✓ — neues `Is_Key_Account_Group__c` koexistiert beabsichtigt.
- `AccountLockGuard.trigger` existiert (before update, leert nur Lock_Reason__c) ✓ — `GroupRollupTrigger` wird zweiter before-update-Account-Trigger (Design-Befund 2 bestätigt).

## Haus-Muster (gelesen)
- `LeadScoreConfigTrigger` (SCRUM-516): ein `executeBatch` pro Trigger-Aufruf, try/catch — Rebuild-Fehler darf Config-Save nie sterben; Config-Klasse mit invalidate()-Cache.
- `CommissionStatementLineRollupHandler` (SCRUM-507): eine Aggregat-SOQL pro Aufruf, Update nur bei echter Wertänderung (`setScale(2)`-Vergleich), `without sharing`.
- Haus-Currency-Feld `New_Amount__c`: precision 16, scale 2.

## Arbeitsstand
- Worktree: `../FirstSalesforceProject-SCRUM-521` auf `feature/SCRUM-521-group-revenue-rollup` (Basis 5ca517a).
- Shared Checkout bleibt unangetastet (fremde Dateien dort!).
- **Phase 1 DEPLOYED + verifiziert** (Job 0AfWU00000dpDeH0AU, 11/11 Komponenten, Succeeded). Read-back: `sf project retrieve start` holte Own_Won_Revenue_12M__c + Key_Account_Threshold__c aus dem Org; Tooling-FieldDefinition listet Group_Won/Own_Won. **Achtung: `sf sobject describe -s Account` zeigte direkt nach dem Deploy STALE (103 Felder, keine neuen) — Read-back immer ueber Retrieve/FieldDefinition, nicht ueber Describe.**
- Validate-Fix: Is_Key_Account_Group__c hatte kein <label> (Write ohne Label-Zeile) — Dry-run rot, gefixt, erneut gruen.
- **Phase 3 geschrieben** (noch nicht deployed): 6 Klassen (GroupThresholdConfig, GroupRollupService, GroupRollupJob, GroupRollupEnqueuer, GroupRollupCycleGuard, GroupThresholdReevalBatch) + 3 Trigger (GroupRollupTrigger Account, OpportunityGroupRollupTrigger, KeyAccountThresholdConfigTrigger) + 3 PS + 3 Testklassen + manifest/scrum521-phase3-apex-ps.xml.
- Test-Form (haus): Setup-DML first (User+PSA), Business-DML in runAs(admin()) (house 516-Fixture-Savepoint), Service-Call in runAs(Read-PS-User), ONE start/stop pair per Method. fls-gate.py ist CLASS-LEVEL: "System.runAs(" als Substring genuegt.
- PS3-Abweichung zum Design: allowDelete=false (Design sagt "Object-CRUD"; Hausmuster SCRUM-516.Config-PS schliesst Delete explizit aus — Loeschen wuerde Markierung einfrieren). Im Handoff benennen.
- Deploy-Plan Phase 3: validate NoTestRun -> deploy NoTestRun -> `sf apex run test --tests <Klasse>` (JE KLASSE ein eigenes --tests, Memory CLI 2.150.6).

## Später hinzu
- (Test-Ergebnisse, PS-Zuweisungen, Read-backs hier eintragen)