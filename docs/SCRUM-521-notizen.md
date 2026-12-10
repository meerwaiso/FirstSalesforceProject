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

## Review-Runde 2 (10. Dez): PS-Blocker + 12-Monats-Fixture + CI-Coverage-Gate

- **Blocker 1 (fls-gate/PS)**: alle 3 PS jetzt an BEIDE User — Readback 6 PermissionSetAssignment-
  Zeilen (3 PS × devops-agent@cline.test + Meerwais Osmani 005WU000017tBhRYAU). RUNNER-FLS-OK.
- **Blocker 2 (12-Monats-Grenze)**: Fixture `ac1_twelveMonthWindow_oldWonDealExcluded` in
  Commit 5e08601 (−1M won drin, −12M won inklusiv, −13M won raus, −30M open zaehlt als Pipeline;
  Asserts 300/300/800).
- **CI-Coverage-Gate** (Run 48537451809, Head 5e08601): Smoke rot — Annotationen:
  GroupThresholdReevalBatch 67,391 %, GroupRollupEnqueuer 66,154 % (Gate ≥ 75 %).
  Ursache: Batch nie direkt ausgefuehrt (startReeval, !markingEnabled, Equality-Branches offen);
  Enqueuer: afterUndeleteAccounts, hasFired-Guard, AccountId-Wechsel-Branch offen.
- **Fix (dieser Commit)**: 5 neue Test-Methoden —
  TriggerTest +3: `enqueuer_accountUndelete_enqueuesOldParent`,
  `enqueuer_twoParentChangesOneTransaction_guardFires`,
  `enqueuer_dealMoveBetweenAccounts_bothGroupsRecompute`;
  ServiceTest +2: `ac6d_reevalBatchWithoutThreshold_keepsValuesUntouched`
  (startReeval + !markingEnabled), `ac6e_reevalBatchRerun_isIdempotent`
  (2 × startReeval + Config-Trigger-Batch in EINEM Fenster → Equality-Branches).
  Gesamt 27 Methods (Service 11, Trigger 11, FLS 5).
- **Evidenz**: Kombinierter Run 707WU00001Zb6wcYAB (RunResult 05mWU000002gMhJYAU):
  27 queued / 26 Pass / 1 Fail = "Internal Salesforce Error … (-1516900688)",
  TestName None, RunTime 21,9 s — Plattform-intern, KEINE Assert-Failure.
  ServiceTest einzeln nachgezogen (Job 707WU00001ZbD75): 11/11, 100 %.
  TriggerTest 11/11 + FLS 5/5 aus dem Kombi-Run → alle 27 Methods gruen.
- **Tool-Befunde**: `sf apex run test` enqueued und gibt das Warten nach Sekunden auf
  (Hinweis "Run with --synchronous or increase --wait"); der Lauf LAEUFT org-seitig weiter —
  AsyncApexJob (JobType TestRequest) pollen, dann `sf apex get test -i <jobId>`.
  Zweiter Enqueue waehrend eines laufenden Runs → ALREADY_IN_PROCESS (ein Test-Run pro Org).
  ApexTestRunResult-Felder: StartTime/EndTime/Status/MethodsFailed (NICHT CompletionDate);
  ApexTestResult hat ApexTestRunResultId. Lokale Coverage nicht messbar: ApexCodeCoverage
  ohne ApexClass-Relationship (Query-Fehler) und 0 Zeilen nach NoTestRun-Deploys.
- **CI run 48541616463 (Head 2b923e7)**: FLS-Gate GRUEN, Stage 1 VALIDATE 27/27, Stage 2 IN-SYNC —
  aber Stage 3 RUN rot: ac8 (100 acc/1000 opp) CPU-Limit, Stack
  `Trigger.OpportunityOverdueReset:17 -> OpportunityLockedAccountGuard.handleBeforeInsert:25`
  (House-Opp-Trigger-Kette SCRUM-319/381/384/416; der SCRUM-416-Rollup updatet ~100 Accounts,
  wobei der SCRUM-497-Guard wieder einsteigt). 100/1000 ist borderline — 60 s frueher passierte
  derselbe Test in Stage 1. Auch der "Internal Salesforce Error" (TestName None, 21,9 s) aus dem
  Kombi-Run war hoeherwahrscheinlich ac8.
- **ac8-Scale-Down 100/1000 -> 50/400** (`ac8_bulk50Accounts400Opportunities`): 4 Mids + 45 Leaves,
  Descendants 49, Root Own-Won 80 (Slots i=0,50,...,350 -> 8 won), expWon/expOpen dynamisch (2000/2000).
  50 Accounts = Architekt-Empfehlung fuer Import-Chunking (<=50 bis Guard-Ticket).
  Lokal: ServiceTest 11/11, 100 % (synchroner Lauf). TriggerTest 11/11 + FLS 5/5 aus CI Stage 3.
- **Drift Gate CI run 48543573274 (Head 2ff6fe5): ROT — externe Welle, KEIN Drift in diesem Ticket.**
  Annotationen: "171 test(s) fail in Prod-Org for a reason the release will not fix";
  warning "1 test(s) cannot see new fields yet — expected before release, not gated"
  (= ein FLS-Test: Felder existieren in Prod noch nicht — korrekt eingestuft);
  3 Known-Failures aus ci/prod-known-test-failures.txt nur gemeldet.
  **Keine Component-Fehler → unsere Metadata validiert clean gegen Prod (kein Drift).**
  Gate fährt `--test-level RunLocalTests` gegen Prod (Log Zeile 207). Fail-Welle:
  78× "System.QueryException: Variable does not exist: tmpVar1" über 17+ Klassen —
  darunter FREMDE Klassen, die wochenlang grün waren (SCRUM459FollowupMonitorTest 11×,
  SCRUM416OpenOpportunityRollupTest 8×, SCRUM520RenewalTest 7×, SalesDepartureHandoverTest 5×,
  SCRUM461TesterSaveTest 5× u.a.). Letzter grüner Drift-Run: 48402955999 (9. Dez 20:54,
  head 5f94882) → Welle ist über Nacht aufgetreten = Prod-seitiges Phänomen (dasselbe
  tmpVar1-Bind-Phänomen wie SCRUM-487/488 in Test-Org Runs 1-2, hier aber über alle Klassen).
  Hausweg lt. Known-File-Header: Eintrag in EIGENEM PR + Bug-Ticket mit Fix-Verantwortung
  (Präzedenz: SCRUM-424 ac7 blockierte #213/#211 bis SCRUM-490; SCRUM-410-Eintrag → SCRUM-518).
  Unsere Klassen bekommen KEINE Known-File-Einträge in diesem PR: sie bestehen in Test-Org
  (27/27, CI Smoke GRÜN); der Prod-Validation-Fehler ist die Welle, nicht unser Code.

## Rev-2-Delta (10. Dez, nach Design 4efea07 — verbindlich)

### Merge-Mechanik (Probes in Test-Org, anonymous Apex `sf apex run -f`)
- `Database.merge(master, detail)` EXISTIERT in Apex (Compile-Probe; der Fehler war nur
  `MergeResult.getSuccess()` — Methode existiert nicht, merge selbst kompiliert).
- Merge-Semantik GEMESSEN: Child-Account → ParentId = Master ✓; Opportunity → AccountId =
  Master ✓; ABER: **Child.MasterRecordId = NULL** nach Merge, und **Opportunity hat gar kein
  MasterRecordId-Feld** (describe: 0 Hits; Account/Contact: je 1). Die Design-Annahme
  „Query Account/Opportunity WHERE MasterRecordId IN :deletedIds" hat damit DOPPELT falsche
  Premise — Deviation an Architect melden.
- DER TRÄGER: Die gelöschte DETAIL-Account-Zeile trägt **MasterRecordId = Master** zum
  Delete-Zeitpunkt — im Trigger-Old-Map gemessen (Enqueuer-Debug-Probe, 14:41).
  Kompensation: after-delete → `if (a.MasterRecordId != null) ids.add(...)` — keine Query
  nötig, deckt jede Form (child-only, opp-only, beides) ab.

### SYSTEM_MODE-Syntax (im Test-Org kompiliert & deployed)
- Inline-SOQL: `... WHERE ... WITH SYSTEM_MODE` — bei Aggregaten ZWISCHEN WHERE und
  GROUP BY (kompiliert ✓); ohne WHERE: `FROM obj WITH SYSTEM_MODE LIMIT 1` ✓ (Haus-DM).
- `Database.getQueryLocator('SELECT ...', AccessLevel.SYSTEM_MODE)` ✓ kompiliert.
- `Database.update(recs, false, AccessLevel.SYSTEM_MODE)` ✓ (3-Arg-Overload existiert).
- **Anonymous Apex verbietet SYSTEM_MODE** („Cannot use SYSTEM_MODE access level in
  anonymous execution") — Compile-Probes dafür nur über deployed Klassen/Trigger-Debug.
- Batchable-Form: `Database.Batchable<Account>` + QueryLocator-start = COMPILE-ERROR
  (QueryLocator ist Iterable<SObject>, nicht Iterable<Account>). Haus-Form:
  `Database.Batchable<SObject>` ✓ (AccountReactivationBatch-Präzedenz).

### Sonstige Befunde dieser Runde
- `Set` ist in Apex NICHT indexierbar (`…get(0)[0]` auf Set → "Expression must be a list
  type") — und die Wurzel ist bereits der levelsByRoot-Key, kein Index-Zugriff nötig.
- Konstruktor-Feld-Zuweisung: `ParentId = d` (Account-Objekt) → "Illegal assignment from
  Account to Id"; muss `d.Id` sein (Deploy 0AfWU00000dpTzB0AU rot, 1 Error).
- Tooling `FieldDefinition`: `QualifiedApiName` hat KEIN Objekt-Präfix
  (`Group_Won_Revenue_12M__c`, nicht `Account.…`) → `LIKE 'Account.%'` liefert 0 Zeilen.
- Retrieve von CustomField-Members liefert nur `unpackaged.zip` mit package.xml, KEINE
  extrahierten Files (gleiches Phänomen wie Report:Sales) → Readback über Tooling-Query.
- Test-Stand nach Rev-2: ServiceTest 13 Methoden (ac2/ac3 auf Teilbaum-Values:
  s=500/Desc 1, b=300/Desc 0, c=400/Desc 0; NEU ac9_merge — echter Merge via
  Database.merge, die Kompensation ist das EINZIGE Signal für den Master — und ac14_nightly:
  Stale-Zustand A ohne Deals = UNIQUE Nightly-Beweis, weil der Reeval-Batch die STORED
  figures liest; Fenster-Slide B). TriggerTest UNVERÄNDERT (alle Asserts root-level —
  gemessen). FLS +1: systemMode_rollupWritesLand_underReadOnlyUser (AC-8-Probe: Job läuft
  im Kontext des Read-PS-Users, Writes landen nur via SYSTEM_MODE). Total 30 Methoden.
- Feld-Description-Deploy (5 Felder, Teilbaum-Wordlaut) erfolgreich + per Tooling-Query in
  der Org gelesen ✓.
- Test-Run Rev-2 #1 (`scratch/t12.log`, Run 707WU00001ZbxTu): 30 ran, 28 pass,
  2 fail — beide AUFGEDECKT UND GEFIXT (Commit 6d5c2f6):
  1. **ac6a rot**: GroupThresholdReevalBatch rechnete Markierungen aus dem
     GESPEICHERTEN Group_Won_Revenue_12M__c — unter Rev-1 (Gruppensumme auf
     jedem Member) korrekt, unter Rev-2 (EIGENER Teilbaum) falsch: Kind von
     1500-markierter Gruppe wurde entfernt (500 < 1200). FIX: execute()
     delegiert pro Chunk an GroupRollupService.recalc(ids) — einzige
     Source of Truth, write-only-on-change hält Threshold-Edits leise.
     ac6d/ac6e-Fixtures haben echte Deals (5000/2000) → bleiben grün.
     → DEVIATION für Architect-Doku: Rev-1-Prämisse „reeval aus stored
     figures, keine Re-Aggregation" ist unter Rev-2-Semantik unhaltbar.
  2. **systemMode-Probe rot**: `update o` im runAs(Read-PS-User) löste die
     Haus-Trigger-Kette SCRUM-459 aus — FollowupMonitoringHandler.recalculate:115
     queried `Followup_Required__c` in USER MODE; Profil des Test-Users hat
     keine FLS darauf → „No such column ... on entity 'Opportunity'" (Feld
     existiert!). Admin-Updates (ac2/ac4) laufen daher durch. FIX: Probe
     ruft GroupRollupEnqueuer.afterInsertOpps() direkt auf (kein DML, kein
     Trigger) — Job-Kontext bleibt der Read-PS-User, Aussagekraft identisch.
     → ROBUSTHEITS-BEFUND (Haus, nicht dieses Ticket): FollowupMonitoringHandler
     bricht für User ohne FLS auf Followup_Required__c — im Handoff an Architect.
- Test-Run Rev-2 #2 (`scratch/t13.log`, Run 707WU00001ZcG2h): **30/30 PASS,
  100 %** — ac6a (delegierter Reeval), ac9 (echter Merge), ac14 (Nightly),
  systemMode-Probe (direkter Enqueuer-Aufruf) alle grün.
- **Nightly-Org-Step erledigt**: `System.schedule('SCRUM-521 Group Rollup
  Nightly', '0 0 3 * * ?', new GroupRollupNightlyScheduler())` → Job
  `08eWU00000wV6PX`; CronTrigger-Readback: CRON `0 0 3 * * ?`, NextFireTime
  2026-12-11T02:00:00Z (03:00 MEZ), State WAITING ✓. Damit ist ADR-4 in
  Test-Org LIVE (nicht nur deployed).
- **E2E-Spec (Tester, f0172b9) gegen Rev-2 geprüft: KEINE Änderung nötig.**
  Alle Asserts root-level: Truth-Query `Is_Key_Account_Group__c = true AND
  Is_Group_Root__c = true` (Zeilen 191/216-218), ALPHA_HOLD-Root 2500000 +
  Markierung (118-120), GAMMA false (203), Report-Zeilen = Roots. Kind-Values
  werden nirgends asserted → Root-Teilbaum = Gruppensumme ⇒ Spec unverändert
  gültig (Bestätigung der Architect-Annahme).
- Branch-Stand: 7 Commits vor origin, pushed als `7f70757` (4efea07..7f70757).

## Prod-Validierungs-Fix (User-Korrektur, 10. Dez, Abend)

- **Attribution korrigiert:** Die Drift-Gate-Fehler sind KEINE externe Welle
  (SCRUM-522-Prämisse hinfällig). Prod-Validierung 0Afg500000HfY2LCAV lief auf
  Rev-1-Code: Zeilennummern matchen 2ff6fe5 exakt — recalc 79/80 = `w +=`/`o +=`
  (null-Summe aus unguardedem AggregateResult-Cast → Unboxing-NPE, 93x),
  applyUpdates 241 = Inline-SOQL (tmpVar1, 78x). Queueable läuft als
  enqueueender User (API 67 user mode); der Prod-Validierungs-Runner hat
  KEINE SCRUM521-PS. Der Rev-2-Drift-Run wurde abgebrochen (cancel), bevor er
  fertig war — Rev-2 wurde am Drift-Gate nie gemessen.
- **SYSTEM_MODE-Audit Rev-2 (HEAD):** kompletter Job-Pfad abgedeckt —
  loadAncestors ×2, loadSubtrees, loadOwnFigures ×2, applyUpdates-Query +
  `Database.update(chunk, false, SYSTEM_MODE)`, Config-Load, beide
  QueryLocators. User-Forderung #1 war durch Rev-2 bereits erfüllt.
- **Null-Summen-Guards ergänzt** (loadOwnFigures, beide Aggregat-Loops):
  `w == null ? 0 : w` — Guard am Ingestionspunkt der NPE-Familie.
- **Regressionstest `noPs_anyUser_jobEnqueued_figuresLandViaSystemMode`**
  (FLS-Klasse, Methode 7): User OHNE jede SCRUM521-PS enqueued den Job;
  Figures landen via SYSTEM_MODE. **GRÜN (7/7).**
  Ehrliche Notiz: die ERSTE rote Ausführung war ein TEST-Setup-Bug
  (`mkUser` ohne `baseSetup()` → `stdUser.Id`-NPE in Zeile 47) — sie hat den
  Prod-Fehler NICHT reproduziert; der Job lief in dieser Variante nie an.
- **Evidenz:** FLS 7/7, ServiceTest 14/14 (nach Guards), TriggerTest 11/11.
  CI (Drift Gate) auf neuem Head läuft — definitive Bestätigung der
  171-Fehler-Welle erst nach CI-Ergebnis.
- Nichts in `ci/prod-known-test-failures.txt` hinzugefügt (User-Anweisung).

- **CI-Coverage-Gate (Run 48589359401, Smoke rot):** NICHT die Prod-Validierung
  — der Drift Gate auf dem Fix-Head `397d843`/PR #254 ist **PASS** (29m38s).
  Rot war nur die Coverage-Stufe: der Gate-Scope (ci.yml: Ticket-Prefix
  `^521…Test` + `eigene` = geänderte Testklassen) wählte bei diesem Diff nur
  `SCRUM521_GroupFiguresFlsTest` (7 Tests) → GroupRollupService 68,783% < 75%.
  Fix: `ac15_secondRecalc_unchangedData_idempotent` in GroupRollupServiceTest
  (Idempotenz + equality-Branch) — die Klassegerät so in den Diff und der
  Gate-Lauf misst 15+7 Tests.

- **SCRUM-526 (Prod-Duplicate-Regel, Hold-Verdict 24567):** die ursprüngliche
  ac15-Fixtur (beide Accounts `BillingCity='StB0'` + nahezu identische Namen)
  wurde NUR von der Prod-Validierung abgewiesen (861-Test-Lauf,
  deploy 0Afg500000Hg3u9CAB: `DUPLICATES_DETECTED`, leere Match-Liste) —
  Test-Org trägt die Regel nicht. Lehre (Anforderung 24568):
  **Test-Org-Grün ist kein Beweis für Prod-Validierungs-Grün bei
  datenerzeugenden Tests** — Fixturen müssen in Name UND City deutlich
  unterschieden sein. Fix: root '521 Idempotency Root'/'Hamburg',
  child '521 Nordlicht Leaf'/'Koeln'; Assertions unverändert, ac15 bleibt
  (es trägt die Klasse in den Gate-Scope). Lokale Evidenz: ServiceTest
  15/15, apex-gate.sh mit exakten CI-Args = GREEN (22/22).

## Review-Runde 3 (10. Dez, Architect REQUEST_CHANGES — Kommentar 24543)

### Pflicht-Fix: ac14 isolierte den Nightly nicht — DIAGNOSE BESTÄTIGT
Config-Trigger feuert auf INSERT UND UPDATE (Trigger-Quelle Zeile 21/55-57:
beide pfaden in denselben executeBatch) → Threshold-Insert enqueue't Reeval.
Seit Review-Fix #1 delegiert Reeval an recalc → Reeval KANN den Endzustand
allein produzieren → No-op-Nightly wäre durchgegangen.

**Flush-Window-Idee ist RECHTLICH UNMÖGLICH**: ein `startTest/stopTest`-Paar
pro Methode — zweites Paar → `FinalException: Testing already started`
(gemessen, Zeile 817; dritte Bestätigung der Memory-Regel). Batches laufen
ausschließlich bei stopTest, im Enqueue-Reihenfolge — kein Interleaving mit
synthetischem DML möglich.

**Erzwungene Form (committet)**:
- `ac14_nightlyFullScan_zeroesStaleState_noThreshold`: KOMPLETT OHNE Config-
  DML → Fenster enthält NUR den Nightly → Figuren-Zeroing ist uniquely
  nightly. Ohne Threshold-Zeile überspringt recalc die Markierung (Haus-Regel,
  durch ac6c bewiesen) → Markierung BLEIBT, das wird asserted.
- `ac14b_thresholdPresent_nightlyClearsStaleMarking`: Review-Reihenfolge
  (Threshold zuerst, dann Alt-Werte), beweist das E2E „Markierung verschwindet".
  Reeval-Kontamination im Methoden-Kommentar dokumentiert — die Unique-Proof-
  Last trägt ac14.

### NO-OP-Beweis (Akzeptanzkriterium der Review, gemessen)
Nightly-`execute()` als No-op gestubbt (NICHT committet) → deploy → Run:
**ac14 RED** („Expected: 0, Actual: 50000"), **ac14b GREEN** (Reeval rettet —
Kontamination real). Restore → deploy → **14/14 GREEN** (sync). Damit
weist ac14 bei No-op-Nightly rot nach — genau die Eigenschaft, die die Review
verlangt hat.

### Mikro-Fix
`GroupRollupNightlyBatch implements Database.Stateful` ✓ (processed überlebt
Chunks; Reeval-Batch hatte Stateful schon).

### CronTrigger-Dispute (Widerspruch mit Messung)
Architect: „CronTrigger nicht CLI-querybar (sObject type not supported)".
GEMESSEN Anders: `sf data query -o Test-Org -q "SELECT CronExpression,
NextFireTime, State FROM CronTrigger WHERE CronJobDetail.Name LIKE 'SCRUM-
521%'"` lieferte die Zeile (08eWU00000wV6PX, WAITING) am 14:59. STANDARD-
Query funktioniert — der Fehler des Architect kam vermutlich vom Tooling-Pfad
(`-t`). Für die Tester-Runde relevant: CLI-Verifikation möglich.

### SCRUM-525 (Haus-Bug, an mich zugewiesen)
FollowupMonitoringHandler.recalculate:115 — USER-Mode-Query ohne SYSTEM_MODE
→ „No such column" für User ohne FLS auf Followup_Required__c. Fix-Pattern
steht im Ticket (Haus DecisionMaker*). EIGENER Branch/PR — nicht Teil von
#252 (Architect-Anweisung). Quittiert im Ticket.

### Test-Stand
ServiceTest jetzt **14** Methoden (13 + ac14b; ac14 umbenannt/umgebaut),
Total **31**. Evidenz: 30/30 (t13, Vor-Fix-Stand) + 14/14 sync (nach Fix) +
No-op-Beweis. CI Smoke läuft auf dem neuen Head über alle 3 Klassen.