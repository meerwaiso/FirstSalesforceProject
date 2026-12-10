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

## Später hinzu
- (Deploy-Ergebnisse, PS-Zuweisungen, Read-backs hier eintragen)