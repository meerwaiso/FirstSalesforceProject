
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

## STAND 2026-12-12 (nach Fix#1-Commit db80a59, gepusht)

### Fix #1 — DONE + VERIFIED + COMMITTED (db80a59) + GEPUSHT
- ForecastRecalcService.recompute(): Aggregations-SOQL bind-frei + SYSTEM_MODE
  (House-Pattern ForecastFreezeBatch). Dates via String.valueOf(date) (NICHT
  Date.toString() — das haengt ' 00:00:00' an -> SOQL 'unexpected token: 00';
  gemessen Anonymous-Probe). NICHT Date.format('yyyy-MM-dd') — Date hat kein
  format(String) (nur DateTime); Compile-Fehler bestaetigt.
- Test-Org: CoverageTest 8/8 GREEN (Run 707WU00001ZzkY9), inkl.
  trigger_lineDeleteBlockedWithoutBypass (vorher tmpVar1). SYSTEM_MODE in
  Test-/Trigger-Kontext OK (nur ANONYMOUS verbietet es SYSTEM_MODE).
- Deploy 0Af... (ForecastRecalcService) Succeeded.

### Fix #2 — NOT STARTED (Plan)
Failing in Prod: 'fields being inaccessible on Sobject Opportunity/Forecast_Snapshot__c'
= DML auf SCRUM527-Felder (Is_Committed__c) ohne FLS (Prod-Test-Runner hat PS nicht).
Betroffen: RecomputeTest ac1Ac2/ac3Ac4/ac5/ac6/techAC5, FreezeTest ac13.
URSACHEN-MUSTER: mkOpp() setzt Is_Committed__c; Tests inserten Opportunities im
MAIN-Context (z.B. ac1Ac2 L117) — in Test-Org OK (SysAdmin), in Prod rot.
FIX (User-Vorgabe, wie SCRUM-521): Deals/Snapshots inside System.runAs eines
Users mit SCRUM527-PS. MIXED_DML-Haus-Regel: PSA muss in @TestSetup (eigene
Transaktion), weil Geschaefts-DML im Method-Body sonst still scheitert
(RecomputeTest-Header L11-19). SCRUM521_Muster: mkUser->insert (setup DML
first), lookupPs, assign (setup DML), dann runAs.
-> Plan: PS-haltenden Fixture-User pro Testklasse in @TestSetup anlegen+PSA;
   Method-Body laedt User per Alias, runAs(user){ insert Deals/Snapshots }.
   Deal-Owner kann repA bleiben; runAs-User braucht Edit auf Is_Committed__c
   (_Read-PS granted Read+Edit).重 Test-Org muss weiter gruen bleiben.

### Fix #3 — NOT STARTED (Plan, Architect-freigegeben)
Teil (a) Apex-Sharing-Reason statt RowCause 'Manual':
- Docs bestaetigt: 'Apex managed sharing must use an Apex sharing reason'
  (custom RowCause). Custom Object: sharingReason via Metadata-API
  <sharingReasons> im CustomObject-File ODER Classic-UI 'Apex Sharing Reasons'.
  Referenz in Apex: Schema.Forecast_Line__Share.RowCause.<Reason__c>.
  Vorteil (Architect-Rationale 'robuster, unabhaengig vom Owner'): Apex-managed
  Shares ueberleben Owner-Wechsel/Deaktivierung (Manual-Shares werden geloescht).
  Insert braucht Database.insert(shares,false,AccessLevel.SYSTEM_MODE)
  (nur 'Modify All Data' darf Apex-managed sharing anlegen/aendern).
- ORTE: ForecastRecalcService L272 (Query-Filter RowCause='Manual') + L297
  (Insert RowCause='Manual'); ForecastFreezeBatch L133/L156;
  ForecastCorrectionService L138.
- METADATA: <sharingReasons> in Forecast_Line__c.object-meta.xml (aktuell 13
  Zeilen, sharingModel=Private, KEINE sharingReasons). package.xml-Member
  'Forecast_Line__c.<Reason>' Typ SharingReason (blog) — GENAU pruefen via
  context7/Metadata-Docs VOR dem Schreiben (nicht raten!).
Teil (b) Manager-Kette pro Line persistieren:
- Jetzt: Sharing via ForecastGuard.ancestorsOf(Subject__c) = LIVE aus
  User.ManagerId. Manager-Wechsel -> recompute() uebersreibt ALLE Scope-Quartale
  -> vergaenessche Quartale werden mit neuer Kette neu geshared (rewrite history).
- FIX: pro Forecast_Line__c die Manager-Kette zum Berechnungszeitpunkt speichern
  (z.B. Text-Feld Manager_Chain__c, kommagetrennte Ids oder aehnlich), Sharing
  daraus ableiten. -> NEUES FELD + FLS/PS-Eintrag + Logik + Tests.

### CRITICAL CONTEXT
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/worktrees/SCRUM-527
- Branch feature/SCRUM-527-forecast, HEAD db80a59 (gepusht), base origin/master 1645664.
- Commit-Identitaet: git -c user.name='developer-agent' -c user.email='developer-agent@cline.de'
- PR #256. Drift-Gate-Lauf auf db80a59 wurde durch Push getriggert (~28 min, NICHT blocken).
- Test-Org Alias Test-Org (devops-agent@cline.test, Admin/SysAdmin). Prod-Org NICHT anfassen.
- Jira SCRUM-527 id 15070; transitions: 21=In Bearbeitung, 31=In Überprüfung (Review).
  Aktuell: developer-agent / In Bearbeitung.
- Handoff an @architect-agent: Comment + reassign + Column 'Review' (transition 31) + Ping.
- deny rule: KEIN --post-destructive-changes (Probe-Klassen-Loeschung blockiert, User/DevOps-Entscheid).

## FIX#3 KONKRET-PLAN (2026-12-12, nach Code-Lektuere)

### DRIFT-GATE STATUS (db80a59, Push ~10:43):
- Apex-independent pass, Lint pass, Smoke pass, README pass.
- Prod-Org Drift Gate: PENDING (läuft, ~28min). NICHT blocken — finaler Push
  nach Fix#2/#3 triggert neuen Lauf.

### DRIFT-GATE-URSPRUNG KLARGESTELLT:
- GATED (rot, 7 Tests) = tmpVar1-Set (CoverageTest.trigger_lineDelete,
  FreezeTest.ac12, OverrideTest x3, RecomputeTest.ac8, SharingFlsTest.ac7).
  -> Fix#1 behebt das.
- WARNING (nicht gated, 7) = 'cannot see new fields yet — expected before
  release'. Die 'fields being inaccessible' (6: RecomputeTest ac1Ac2/ac3Ac4/
  ac5/ac6/techAC5, FreezeTest.ac13) sind DmlException — probable zur
  Pre-Release-Warning-Klasse (nicht gated). => Fix#1 sollte Drift-Gate GRUEN
  machen. Fix#2 macht Prod-Tests robust (wenn PS deployed), ist aber kein
  Gate-Blocker. (Drift-Gate-Resultat auf db80a59 bestaetigt/relativiert.)

### FIX#3(a) APEX-SHARING-REASON — 3 OBJEKTE, 3 SHARE-TYPEN:
RowCause='Manual' Vorkommen:
1. Forecast_Line__Share  (ForecastRecalcService L272 Query-Filter + L297 Insert)
   -> Shares an Manager-Ancestors; Access Edit(Rep)/Read(Manager).
2. Forecast_Snapshot__Share (ForecastFreezeBatch L133 Query + L156 Insert)
   -> Shares an SalesOps(Edit) + Ancestors(Read). Insert L162 Database.insert(...,false).
3. Forecast_Correction__Share (ForecastCorrectionService L138 Insert)
   -> Trail-Read-Shares an SalesOps. Insert L143 Database.insert(...,false).

METADATA (bestaetigt via Metadata-API-Docs): <sharingReasons> ist gueltiges
Child von CustomObject. Format:
  <sharingReasons><fullName><Name>__c</fullName><label>...</label></sharingReasons>
- __c-Suffix wird angehaengt; reserved (Manual/Team/SharingRule/RecordCollection)
  verboten; max 10/Object; Label max 40.
- APEX-Referenz: Schema.Forecast_Line__Share.RowCause.<Name__c> (etc.).
- INSERT BRAUCHT 'Modify All Data' -> Database.insert(shares,false,
  AccessLevel.SYSTEM_MODE). AKTUELL steht dort Database.insert(...,false) OHNE
  SYSTEM_MODE -> MUSS auf SYSTEM_MODE.
- Query-Filter (bestehende Shares) muessen vom neuen RowCause filtern
  (RowCause='<Name>__c'), NICHT mehr 'Manual'.
- Object-meta-Files existieren: Forecast_Line__c, Forecast_Snapshot__c,
  Forecast_Correction__c (je object-meta.xml).
NAME-ENTSCHEIDUNG: ein Reason pro Objekt (semantisch):
  Forecast_Line__c:        Forecast_Hierarchy__c  'Forecast Hierarchy'
  Forecast_Snapshot__c:    Forecast_Hierarchy__c  'Forecast Hierarchy'
  Forecast_Correction__c:  Correction_Trail__c    'Correction Trail'
(Aehnlichkeit Snapshot/Line ok — beides Hierarchy-Shares; Correction ist Trail.)

### FIX#3(b) MANAGER-KETTE PRO LINE:
- Forecast_Line__c braucht neues Feld, z.B. Manager_Chain__c (Text, laengs,
  nullable) — speichert die zum Berechnungszeitpunkt gueltige Manager-Kette
  (kommapgetrennte User-Ids, oberster zuerst ODER umgekehrt — konsistent waehlen).
- Recompute: beim Anlegen/Aktualisieren einer Rep-Zeile die Kette aus
  ForecastGuard.ancestorsOf(Subject) persistieren; Sharing-Dauerleitung nutzt
  die PERSISTIERTE Kette (nicht live), damit Manager-Wechsel vergaengene
  Quartale nicht umbaut.
  ACHTUNG: recompute laeuft ueber ALLE 8 Scope-Quartale -> wenn es die Kette
  JEWAELS live neu holte,Rewrite. Mit persistiertem Chain: nur frische Zeilen
  neu, alte behalten Chain.
- FLS: neues Feld in PS-Eintrag (mindestens _Read Read? bzw. das PS, das die
  Zeilen liest). fls-gate.py verlangt PS-Eintrag fuer jedes neue Feld.
- Tests: AC11 (Manager-Wechsel umbaut vergaengene Quartale nicht) — neuen/
  angepassten Test.

### FIX#2 — TEST-REFACTOR (Prod-FLS):
Failing: RecomputeTest ac1Ac2/ac3Ac4/ac5/ac6/techAC5, FreezeTest ac13.
Muster: mkOpp setzt Is_Committed__c; Insert im Main-Context (Prod: kein FLS).
FIX: runAs(User mit SCRUM527_Forecast_Read) fuer Deal-/Snapshot-DML.
MIXED_DML: PSA in @TestSetup. Problem: Reps werden im Method-Body erstellt
(f527ra etc.), @TestSetup kann PSA nicht an Body-User haengen.
LOESUNG: pro Testklasse einen 'deal-creator'-Fixture-User mit _Read-PS in
@TestSetup anlegen; Method-Body laedt ihn (Alias), runAs(creator){ insert
Deals owner=repA }. PRUEFEN: darf creator OwnerId=repA setzen? (Standard User
mit Create auf Opportunity + PS Edit auf Is_Committed__c). Falls OwnerId-Setzen
probleme -> alternieren: repA selbst in @TestSetup mit PS anlegen.
Test-Org muss weiter gruen (runAs-User hat PS -> FLS ok; SysAdmin-Verhalten
unveraendert).

### REIHENFOLGE (commits kohaerent halten):
1. Fix#2 (test-only, self-contained) -> Commit.
2. Fix#3(a)+(b) (Metadata+Prod+Feld+Logic+Tests) -> Commit.
   (Fix#3 aendert RowCause -> Test-Assertion.ac6/SharingFls/Freeze mitanfassen.)
3. Test-Org-Regression (5 Klassen) -> gruen?
4. Push -> Drift-Gate.
5. Handoff @architect-agent (Comment+Reassign+Transition 31+Ping).

## STATUS 2026-12-12 (nach Fix#1-Commit db80a59, vor Fix#2/#3):
- **Fix#1 (tmpVar1): DONE.** Verified: CoverageTest 8/8 (run 707WU00001ZzkY9).
  Committed db80a59, pushed. Drift Gate auf db80a59 = PENDING (run 48964684328).
  Analyse: tmpVar1 war die GATED failure; die 6 "fields being inaccessible" sind
  Pre-Release-WARNINGS -> Fix#1 sollte das Gate gruendrehen.
- **Fix#3(a) Apex-Sharing-Reason: BLOCKED.** SFDX-Source-Format-Conversion fuer
  SharingReason schlaegt fehl: "ConversionError: Invalid XML tags or unable to find
  matching parent xml file for SharingReason". 3 Varianten probiert (fullName+Datei
  mit __c / fullName ohne __c / beides ohne __c) — alle gleicher Fehler.
  metadataRegistry.json bestaetigt: Layout ist RICHTIG (sharingreason = CustomObject-
  Child, directoryName 'sharingReasons', suffix 'sharingReason', name 'SharingReason').
  => strukturelles/converterseitiges Problem in CLI 2.150.6, nicht Naming.
  Experimentelle Dateien zuruecgerollt (Tree clean, nur Fix#1 committed).
  NEXT-OPTIONEN: (a) <sharingReasons> inline in object-meta.xml, (b) mdapi-Format-
  deploy, (c) CLI-Update 2.150.6->2.160.6 (User-Action), (d) Classic/Tooling anlegen.
- **Fix#3(b) Manager-Chain + Fix#2 (Prod-FLS runAs): NOT STARTED** (Plan oben).

## UPDATE 2026-12-12 — Fix#3a-Format GELÖST (Metadata deployt):
- **URSACHE** des ConversionError: XML-KOMMENTAR vor dem Root-Element in der
  `.sharingReason-meta.xml`. SDR-2.150.6-Konverter lehnt SharingReason-Dateien
  mit Kommentar ab ("Invalid XML tags or unable to find matching parent xml file").
  NICHT das Naming, NICHT das Verzeichnis-Layout (SCRUM-508-Notiz bestätigt:
  sharingReasons ist gueltiges CustomObject-Child-Verzeichnis).
- **LOESUNG (verifiziert via Retrieve aus der Org):** Canonical Decomposed-Format
  OHNE Kommentar: `objects/<Obj>/sharingReasons/<Name>__c.sharingReason-meta.xml`,
  Root `<SharingReason xmlns="http://soap.sforce.com/2006/04/metadata">`,
  `<fullName>` MIT `__c`, `<label>`. Keine Kommentare in dieser Datei-Typ-Datei.
- **Status Test-Org:** alle 3 Reasons deployt + Succeeded (0 Errors):
  Forecast_Line__c.Forecast_Hierarchy__c, Forecast_Snapshot__c.Forecast_Hierarchy__c,
  Forecast_Correction__c.Correction_Trail__c. Schema-Enum kompiliert:
  `Schema.Forecast_Line__Share.RowCause.Forecast_Hierarchy__c` -> DEBUG ok.
- **NOCH AUSSTEHEND fuer Fix#3a:** Production-Code — RowCause-Umstellung in
  ForecastRecalcService (L272/297), ForecastFreezeBatch (L133/156),
  ForecastCorrectionService (L138) auf die neuen Reasons + `Database.insert(...,
  AccessLevel.SYSTEM_MODE)` (Apex-Sharing braucht Modify-All-Data) + Query-Filter
  `WHERE RowCause='Manual'` -> neue Reason + 4 Test-Assertion-Stellen
  (RecomputeTest L292/299, FreezeTest L190/284-289).

## DRIFT GATE GRÜN (db80a59, bestätigt 2026-12-12 11:10:29Z):
- Prod-Org Drift Gate auf db80a59 (Fix#1) = **SUCCESS** (26m55s, job 150601658586,
  conclusion=success, run 48964684328). Der rote Gate auf f8a2977 ist GRÜN.
- => Fix#1 (bind-freie Aggregations-SOQL + SYSTEM_MODE) war die richtige UND
  hinreichende Korrektur FUER DAS GATE: tmpVar1 war die einzige GATED failure;
  die 6 "fields being inaccessible" (Opportunity/Forecast_Snapshot) sind
  Pre-Release-WARNINGS ("cannot see new fields yet — expected before release"),
  NICHT gated. Fix#2 (runAs-Refactor) bleibt fuer Prod-Robustheit sinnvoll,
  ist aber nicht mehr gate-blockierend.
- LOCAL COMMITS (nicht gepusht, um den gruenen db80a59-Run nicht zu kapern):
  f76d1fb (Notizen) + b0bbb56 (Fix#3a-Metadata). Push erst mit komletter
  Fix#3a-Einheit (Metadata + Production + Tests) oder beim Handoff.

## FIX#2 + FIX#3 FERTIG — 27/27 GRÜN — 9a04589 GEPUSHT (2026-12-12)

### Fix#3 Produktionscode (Apex-Sharing-Reason + persistierte Kette) — FERTIG
- RowCause 'Manual' -> Apex-Sharing-Reasons: Forecast_Hierarchy__c (Forecast_Line__c
  + Forecast_Snapshot__c), Correction_Trail__c (Forecast_Correction__c). Insert via
  Schema.<Obj>.RowCause.<Reason> + Database.insert(..., SYSTEM_MODE). (Metadata: b0bbb56.)
- Forecast_Line__c.Manager_Chain__c (Text(255), ';' separiert, nearest-first): bei
  Create eingefroren (serializeChain(ancestorsOf)), bei Bestandszeilen BEWAHRT.
  Shares folgen der PERSISTIERTEN Kette (parseChain), nicht dem live ManagerId —
  ein Managerwechsel schreibt Vergangenheits-Sichtbarkeit nicht um (AC11). Leere
  Chain (Altdaten) -> Fallback ancestorsOf(live). In allen 3 SCRUM527-PS gelegt
  (readable true / editable false), kein Profil-Edit.

### Fix#2 runAs — DER FUND: der SCRUM-459-Trigger braucht DREI PS bei repVa
Deal-Close unter runAs feuert OpportunityFollowupMonitorTrigger (SCRUM-459, after
update). Dessen recalculate() erzwingt bei repVa drei zusätzliche Zuweisungen:
  1. SCRUM381_LeadFollowUp                             -> Opportunity.Loss_Reason__c
     (Default-FLS des Felds = 'kein Zugriff'; einziger Zugriffsweg).
  2. SCRUM459_FollowupMonitoring_Write -> Edit auf die 6 Monitoring-Felder
     (recalculate schreibt sie in USER-MODE; ein Read-PS mit editable=false lässt
     jeden Trigger-Write scheitern — House-Kommentar Handler L34).
  3. SCRUM459_FollowupMonitoring_Read  -> Read auf Followup_Obligation__c
     (recalculate Q2: 'WHERE Opportunity__c IN :ids').
**tmpVar1-Wurzel (ac3Ac4): NICHT das Scalar-Bind-Problem aus Fix#1.** Ohne Object-Read
auf Followup_Obligation__c wird das Objekt unter API-67-User-Mode im gebundenen Query
gestrippt -> 'Variable does not exist: tmpVar1' (irreführende Meldung). House-Beleg:
SCRUM-459 eigener runAs-Test readBackUnderSalesRepPermissions weist dem runAs-User
Rep+Read zu. Diagnose verlief in drei FLS-Stufen: Loss_Reason__c (-> ac1Ac2 grün)
-> 'No such column Followup_Required__c' (-> _Write) -> tmpVar1 (-> _Read).

### RUNTIME + GATES + PUSH
- 5-Klassen-Suite: 27/27 PASS, 100 % (testres4, run 707WU00001a01rV, TEST_EXIT 0).
- fls-gate.py GRÜN (exit 0). test-hygiene-gate.py GRÜN (13 Klassen, org-unabhängig).
- Coverage der von 9a04589 geänderten Klassen alle ≥ 75 %: ForecastRecalcService 95,
  ForecastFreezeBatch 91, ForecastCorrectionService 86, ForecastGuard 79.
  (ForecastQuarterlyController 31 / ForecastLineTrigger 67 / ForecastFreezeScheduler 61
  stehen im Delta vs origin/master, men sind in 9a04589 UNVERÄNDERT; apex-gate war
  beim ed7576b-Run GRÜN — 'Metadata, Apex & Session Smoke: success'.)
- 9a04589 gepusht (ed7576b..9a04589, fast-forward). CI run 48973557863 läuft
  (Drift Gate + Metadata/Smoke pending beim Notieren).
