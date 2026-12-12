
# SCRUM-527 Drift-Gate-Fixes — Notizen (2026-12-12)

## DRIFT GATE ROT am f8a2977 — die 7 GATED failures (alle tmpVar1, System.QueryException: Variable does not exist: tmpVar1)
1. SCRUM527ForecastCoverageTest.trigger_lineDeleteBlockedWithoutBypass
2. SCRUM527ForecastFreezeTest.ac12_freeze_snapshotsPerSubject_idempotent_immutable
3. SCRUM527ForecastOverrideTest.ac10_overrideWithoutReason_rejected
4. SCRUM527ForecastOverrideTest.ac7_peerManager_andSelfOverride_rejected
5. SCRUM527ForecastOverrideTest.ac9Ac10_managerOverride_withReason_rollsUp
6. SCRUM527ForecastRecomputeTest.ac8_repSeesOwnLinesOnly_andNoAccessWithoutPS
7. SCRUM527ForecastSharingFlsTest.ac7_hierarchyVisibility_positiveAndNegative
=> ALLE rufen ForecastRecalcService.recompute() auf (direkt oder ueber Trigger-Setup).
   Gemeinsamer Nenner = recompute() Aggregations-SOQL L90-102 mit 2 Scalar-Binds
   :ForecastGuard.scopeStart() / :scopeEnd()  -> "tmpVar1" = der 2. Bind-Slot.
   House-Pattern (ForecastFreezeBatch L43-53): bind-freier Query-String +
   Database.getQueryLocator/query(..., AccessLevel.SYSTEM_MODE).

## Die 6-7 "fields being inaccessible" (System.DmlException) = WARNING-Klasse (nicht gated,
## "cannot see new fields yet — expected before release"):
- FreezeTest.ac13 (Forecast_Snapshot__c)
- RecomputeTest.ac1Ac2, ac3Ac4, ac5, ac6, techAC5 (alle: Opportunity)
Ursache: Test legt Opportunities mit Is_Committed__c an; Prod-CI-User hat KEIN
SCRUM527_Forecast_Read-PS -> keine FLS -> "fields being inaccessible on Opportunity".
User-Fix #2: Test-Deals + Snapshots inside System.runAs eines Users, der die
SCRUM527-PS TRAEGT (im Test zugewiesen), wie SCRUM-521. Dann gruen in Prod,
sobald die PS deployiert sind.

## Fix #3 (Architekt hat freigegeben): RowCause 'Manual' -> eigener Apex-Sharing-Reason.
   + pro Line persistierte Manager-Kette (damit Manager-Wechsel keine
   vergangen Quartale umschreibt — AC11 verschaerft).
   RowCause='Manual' steht in: ForecastRecalcService L263/288, ForecastFreezeBatch
   L133/156, ForecastCorrectionService L138. Shares: Forecast_Line__Share,
   Forecast_Snapshot__Share.

## Rebuild-Trigger-Kette: OpportunityForecastTrigger hat FLS-Gate (L26-28):
   if (!Opportunity.Is_Committed__c.getDescribe().isAccessible()) return;  // kein Enqueue
   ForecastLineTrigger: before update Override-Guard ruft ForecastGuard.isUserInSubtreeOf
   (hat Inline-SOQL mit Bind :current im Loop, L138-161) — zweiter Kandidat.

## Controller (ForecastQuarterlyController) nutzt BEWUSST Inline-SOQL (nicht
   Database.query) — Kommentar L47-48/L75: "keine dynamischen String-Binds
   (tmpVar1-Klasse)". Also NICHT die tmpVar1-Quelle (hat nur :UserInfo/:lineId Binds).

## WICHTIG: git commit IMMER mit -c user.name='developer-agent' -c user.email='developer-agent@cline.de'
   (Repo-Config ist devops-agent). Nie git add . — explizite Pfade.
   Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/worktrees/SCRUM-527
   Branch: feature/SCRUM-527-forecast @ f8a2977. PR #256.
   Ticket zurueck auf "In Bearbeitung" (Transition 21), Assignee developer-agent — DONE 2026-12-12.

# SCRUM-527 DRIFT-FIX IMPLEMENTIERSUNGSPLAN (2026-12-12)

## FIX #1 — tmpVar1 (KRITISCH, macht Drift-Gate GRUEN; die 7 gated failures)
Ursache: ForecastRecalcService.recompute() Aggregations-SOQL L90-102 nutzt
  2 Scalar-Binds :scopeStart()/:scopeEnd() -> "tmpVar1" (2. Bind-Slot).
  API v67 "secure by default": DB-Ops laufen USER-MODE default.
Fix (House-Pattern ForecastFreezeBatch, verifiziert via Docs):
  -> bind-freier Query-String (Dates inline: 'WHERE CloseDate >= ' + scopeStart())
  -> Database.query(aggSoql, AccessLevel.SYSTEM_MODE)   // NICHT getQueryLocator
     (Aggregate + getQueryLocator = verboten lt. Docs)
  -> Iteration: for (SObject so : Database.query(...)) { AggregateResult ar=(AggregateResult)so; ... }
  scopeStart()/scopeEnd() geben Date zurueck -> Date.toString() = 'YYYY-MM-DD' (gueltiges SOQL-Datum).
Betrifft nur die Aggregation (einziger Query-Pfad mit Variablen-Binds in recompute).
Die 7 tmpVar1-Tests: Coverage.trigger, Freeze.ac12, Override.ac7/ac9/ac10,
  Recompute.ac8, SharingFls.ac7 — alle rufen recompute().

## FIX #2 — "fields being inaccessible" (WARNING-Klasse, aber User will es)
Ursache: Test-eigene DML (Opp-Insert mit Is_Committed__c; Snapshot-Insert) laeuft
  im Main-Context als CLI-User; Prod-CI-User hat KEIN SCRUM527-PS -> keine FLS.
Fix (User-Vorgabe, SCRUM-521-Muster): Test-Deals + Snapshots inside System.runAs
  eines Users, der die SCRUM527-PStraegt (im Test zugewiesen).
  - Deals (Opportunity.Is_Committed__c): _Read-PS gibt Read+Edit auf Is_Committed__c
    (belegt SharingFlsTest L151-156) -> runAs(_Read-User) funktioniert.
  - Snapshots (Forecast_Snapshot__c): PRUEFEN welcher PS Create+Edit auf Snapshot gibt
    (SalesOps hat ein C=true-Objekt; ac13-Kommentar sagt salesops hat nur Edit, kein
    Create auf Snapshot). ggf. runAs-User mit passendem PS waehlen oder PS pruefen.
  - MIXED_DML: User+PSA in @TestSetup (eigene Transaktion), Opp/Snapshot-Insert
    (non-setup) im Body unter runAs. Bestehende @TestSetup-Struktur nutzen.
Betrifft: RecomputeTest ac1Ac2/ac3Ac4/ac5/ac6/techAC5 (Opp-Inserts Main-Context),
  FreezeTest ac13 (Snapshot-Inserts Main-Context).

## FIX #3 — RowCause Manual -> Apex-Sharing-Reason + Manager-Kette pro Line
(Design-Aenderung, Architekt freigegeben; NICHT drift-gate-kritisch.)
  - RowCause='Manual' steht in: ForecastRecalcService L263/288 (Line-Shares),
    ForecastFreezeBatch L133/156 (Snapshot-Shares), ForecastCorrectionService L138
    (Correction-Shares).
  - "Manager-Kette pro Line persistieren": ancestorsOf jetzt dynamisch (User.ManagerId).
    Chain auf der Line speichern -> Manager-Wechsel aendert vergangene Quartale nicht.
  - ACHTUNG: gross; Details (custom SharingReason-Metadata? neues Feld?) unklar.
    Vorerst FIX #1+#2 fertig + verifiziert, dann #3 bewerten.

## REIHENFOLGE
1. Fix #1 patchen -> Test-Org deployen -> 7 Tests + Voll-Regression -> gruen?
2. Commit + Push (fix #1).
3. Fix #2 (Test-Refactor runAs+PS) -> deploy -> Tests gruen? -> Commit + Push.
4. Fix #3 bewerten/implementieren.
5. Alle Gates (apex-gate, fls-gate, hygiene) -> Handoff an @architect-agent.

## GATES/COMMIT
- Commit: git -c user.name='developer-agent' -c user.email='developer-agent@cline.de'
- Nie git add . — explizite Pfade. Worktree SCRUM-527, Branch feature/SCRUM-527-forecast.
- apex-gate: scripts/apex-gate.sh --base origin/master --tests <5 Klassen> --org Test-Org
- Deploy: sf project deploy start ... --test-level NoTestRun (dann Tests separat, house-Lehre).

## KEY INSIGHT: Warum Test-Org gruen, Prod rot war (fuer Handoff)
Test-Org apex-gate: Tests laufen als CLI-User = SysAdmin (volle FLS) -> die
  Aggregations-SOQL (inline, user-mode) lief durch. Prod Drift-Gate: Tests laufen
  als Prod-CI-User OHNE SCRUM527-PS; API v67 "secure by default" -> DB-Ops im
  USER-MODE -> die Inline-SOQL mit Binds + Is_Committed__c-Feld faulte mit tmpVar1.
Fix #1 (Database.query + SYSTEM_MODE) macht den Recompute zum echten System-Dienst:
  systemweite Aggregation, unabhaengig vom Running-User-FLS. Damit verschwinden
  die 7 gated tmpVar1-Failures.

## VERIFIZIERT via Apex-Docs (2026-12-12):
- Database.query(String, System.AccessLevel) EXISTIERT.
- Database.getQueryLocator VERBOTEN mit Aggregate ("can't use with aggregate").
- API v67: DB-Ops default USER_MODE; "Queries that access fields the running user
  doesn't have FLS access to will throw System.QueryException."
- scopeStart()/scopeEnd() -> Date (ForecastGuard L183/187); Date in Query-String
  = 'YYYY-MM-DD'-Literal (gueltig ohne Quotes).

## GEMESSEN (Anonymous-Probe Test-Org 2026-12-12 11:35) — Apex Date-Quirk:
  Date.newInstance(2026,1,1).toString()        -> '2026-01-01 00:00:00'  (MIT Zeit!)
  String.valueOf(Date.newInstance(2026,1,1))   -> '2026-01-01'            (sauber!)
  '... >= ' + dateObj                          -> ruft toString() auf -> '... 2026-01-01 00:00:00'
  => SOQL Date-Literal-Parser wirft 'unexpected token: 00' bei der Zeit.
  FIX: Dates in Query-String IMMER mit String.valueOf(date) rendern (sauber ISO).
  NICHT Date.format('yyyy-MM-dd') — Date hat KEIN format(String) (nur DateTime)!
  (LoanReturnGuard-Kommentar 'Date.toString() is ISO yyyy-MM-dd' ist FALSCH —
   gemessen haengt ' 00:00:00' an. house isoDate() in SCRUM504 nutzt String.valueOf.)
  Run 707WU00001ZzVl0: 26 Tests, 54% pass — alle recompute()-Pfade mit
  'unexpected token: 00' (recompute:106). Nach String.valueOf-Fix erneut laufen.
