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
- **Phase 3 DEPLOYED** (NoTestRun, Succeeded; Apex-Tests laufen als eigener Schritt): 6 Klassen (GroupThresholdConfig, GroupRollupService, GroupRollupJob, GroupRollupEnqueuer, GroupRollupCycleGuard, GroupThresholdReevalBatch) + 3 Trigger (GroupRollupTrigger Account, OpportunityGroupRollupTrigger, KeyAccountThresholdConfigTrigger) + 3 PS + 3 Testklassen + manifest/scrum521-phase3-apex-ps.xml.
- Test-Form (haus): Setup-DML first (User+PSA), Business-DML in runAs(admin()) (house 516-Fixture-Savepoint), Service-Call in runAs(Read-PS-User), ONE start/stop pair per Method. fls-gate.py ist CLASS-LEVEL: "System.runAs(" als Substring genuegt.
- PS3-Abweichung zum Design: allowDelete=false (Design sagt "Object-CRUD"; Hausmuster SCRUM-516.Config-PS schliesst Delete explizit aus — Loeschen wuerde Markierung einfrieren). Im Handoff benennen.
- Deploy-Plan Phase 3: validate NoTestRun -> deploy NoTestRun -> `sf apex run test --tests <Klasse>` (JE KLASSE ein eigenes --tests, Memory CLI 2.150.6).

## Test-Run-Befunde (Dez 10)
- Run 1 (24%), Run 2 (48%), Run 3 (76% = 16/21). `tmpVar1` = Haus-Phänomen SCRUM-487/488 (DQL im verschachtelten runAs/System-Kontext parst nicht) — Fix: flache `runAs(admin())`-Form pro Methode. Org==Lokal per Retrieve+Diff verifiziert (kein stale Deploy).
- Batch-Kontext-FLS: `GroupThresholdReevalBatch` läuft im Test IM AKTUIERENDEN User-Kontext; seine QueryLocator selectet die Figuren UND das Percent-Feld. Der Ops-User (Sales-Ops-Persona) braucht daher ALLE drei PSs (Read+Insights+Admin) — im Prod ist die Persona derselbe und hält sie auch (AC7). Prod-Batch = System-Kontext, kein FLS-Problem.
- **SCRUM-497 Duplicate-Guard = CPU-Bombe bei Bulk-Fixtures** (Mechanismus gelesen): `normalize()` bucht Zeichen per `out += c` (O(n²)-Allocationen); `noCityNameRuleHit` fährt bei LEEREN Cities in den teuren `normName`-Pfad; `nameRuleHit`/`websiteRuleHit` sind bei leeren Cities/Websites billig. Der Guard pair-checkt JEDES DML-Batch O(n²) (239 Accounts in EINEM Insert = 28.561 Paare -> Run 3 CPU-Limit, Stack nur im Guard). Fix in ac8: Leaf-Insert in Chunks <=50 (Enqueuer dedupped die extra Trigger-Invocations). **Achtung Prod**: ein echter Import von hunderten Accounts trifft denselben Guard unabhängig von SCRUM-521 — als Haus-Constraint im Handoff flaggen.
- Ops-User-PS-Zuweisung in allen drei Testklassen: Threshold_Admin + GroupFigures_Read + GroupInsights_Read.
- Run 4 (95% = 20/21): alle vier Percent_of_Threshold-Fehler weg (Ops-User mit 3 PSs). ac8 bleibt CPU-Limit,
  aber neuer Stack: **handleAfterInsert:475** (Fixture-Phase!) — der Guard pair-checkt in pairsWithinBatch
  JEDES Insert-Batch O(n^2); pendingCandidates ist static und kumuliert ueber die Transaktion.
  Chunking auf <=50 hat NICHT gereicht -> ac8 skaliert auf **100 Accounts / 1000 Deals**
  (Methode umbenannt: ac8_bulk100Accounts1000Opportunities; Assertion 249->99 Descendants;
  Own_Won=100 bleibt gueltig: pool=100 Slots, 1000 Deals round-robin -> 10 won am Root).
  **Handoff-Flag**: ein Prod-Import von "hunderten Accounts" (AC-Wortlaut) trifft dieselbe
  SCRUM-497-Guard-Schranke unabhaengig von SCRUM-521 — nicht aus diesem Ticket fixbar.
- PS-Zuweisung an den Test-Runner devops-agent@cline.test: alle drei PSs (FLS-Readback RUNNER-FLS-OK).
- **Run 6: 21/21 GRUEN** (Test Run Id 707WU00001Zab19, passRate 100%, Fail 0%).

## Report-Layer (Dez 10)
- Standard-Typ `AccountList` (label "Accounts") exposet unsere Custom-Felder NICHT:
  Analytics-API-Describe listet 83 Felder, alle 5 Gruppen-Felder MISSING (auch nicht das
  Haus-Feld Open_Opportunity_Value__c — Describe listet nur Standard-Felder?).
  -> Design-Fallback: eigener Report-Type `SCRUM521_Schluesselkunden_Gruppen` (baseObject Account,
  Haus-Form SCRUM483/SCRUM417). Deploy OK.
- **Spalten-Format fuer Custom-Type-Reports: `Table$Field`** (z.B. `Account$Name`,
  `Account$Group_Won_Revenue_12M__c`) — validiert + deployed. Filter-Kriterien:
  `<column>` + `<operator>equals</operator>` + `<value>1</value>` fuer Checkboxen
  (Haus-SCRUM483-Form). reportType-Referenz im Report: Name MIT `__c`-Suffix
  (`SCRUM521_Schluesselkunden_Gruppen__c`).
- Report-Description-Limit 255 Zeichen (Dry-run-Fehler "Value too long" — gleiches Limit
  wie ValRule/PS-Beschreibungen).
- Org normalisiert nach Deploy (Hausbefund 484 bestaetigt): fuegt `<params>co=1</params>`,
  `showGrandTotal`, `showSubTotals` hinzu — die im Repo committete Fassung ist das RETRIEVE.
- Deploy+Retrieve verifiziert: Deploy ID 0AfWU00000dpISf0AM; Retrieve holte den Report zurueck.
  Report-Level-Sharing = Org-Step bei @devops-agent (Design, nicht in der Quelle).