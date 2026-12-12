# SCRUM-527 — Notizen (Developer)

Arbeitsnotizen, damit Kompression keine Befunddetails frisst. Spec: `docs/SCRUM-527-design.md` (autoritativ).

## Setup
- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/worktrees/SCRUM-527`, Branch `feature/SCRUM-527-forecast` (von origin/master @ 1645664, Architect-Commit a2b0fe7).
- Commit-Identität: `git -c user.name='developer-agent' -c user.email='developer-agent@cline.de' commit ...` (Repo-Config = devops-agent).
- Test-Org = devops-agent@cline.test (Connected), Prod-Org existiert — nie anfassen.
- API-Version 67.0 (sfdx-project.json). Trigger-Metas im Repo: 62.0/63.0 gemischt — ich nehme 67.0.

## Design-Entscheidungen mit Abweichung (im Handoff-Kommentar melden)
1. **Unique_Key__c = `Subject|Type|Quarter`** (Design sagt `Subject|Quarter`): ein User kann Rep UND
   Manager sein → Key-Kollision. Type im Key löst das, Snapshot bleibt `Subject|Type|Quarter|SNAP`.
2. **Manager-Zeile = eigener Subtree-INKLUSIVE eigener Deals** (Formel: Zeile(u) = Σ über subtree(u)
   der adjustsBase(v); adjusted = Override wenn Leaf-Rep mit Override, sonst eigene Basis).
   Subject_Type = 'Manager' wenn User Kinder hat, sonst 'Rep'. Eine Zeile je User×Quartal (kein
   Rep+Manager-Doppeltsein → keine Key-Kollision, Override-Logik bleibt 'nur auf Rep-Zeilen').
3. **Recompute = alle 8 Scope-Quartale je betroffener User** (nicht nur das betroffene Quartal):
   Trigger sammelt Owner-Paare, Service rechnet alle Quartale des Users neu → CloseDate-Verschiebung
   (altes+neues Quartal) und Owner-Wechsel fallen automatisch richtig aus, kein Pair-Vergessen möglich.
   Eine GROUP-BY-SOQL pro Chunk wie im Design gefordert.
4. **Batchable<User>** (echter Database.Batchable wie im Design), Payload = Map<UserId, Set<QuarterKey>>
   im Konstruktor; QueryLocator über betroffene User-Ids, 200er-Chunks.

## Org-Fakten (vom Architect vermessen, übernommen)
- Kalenderquartal (FiscalYearSettings Standard), ForecastCategory ohne Commit-Wert → Is_Committed__c.
- StageName: offen = Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision
  Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review; geschlossen = Closed Won, Closed Lost.
- 0/8 User mit ManagerId (Tester legt Hierarchie-Daten an).
- PS-Zuweisung nach Deploy: `sf org assign permset -n <PS> -o Test-Org -b <user>` an BOTH
  (devops-agent CLI-User + Meerwais Osmani) — fls-gate prüft BEIDE Namen.

## House-Patterns (verifiziert im Repo)
- PS: fieldPermissions + objectPermissions (neue Objekte brauchen objectPermissions Read!),
  kein `<includedPS>` in PermissionSet-Meta (das ist PermissionSetGroup — gibt es im Repo NICHT)
  → Manager-PS selbstgenugend (Read-Grants dupliziert + Override-Edit).
- Test: @TestSetup Account (eigene Transaktion), User+PSA-Inserts im Methodenkopf,
  fachliches DML INNERHALB System.runAs, Read-back in System-Kontext danach (SCRUM449OpportunityRiskFlsTest).
- fls-gate C: JEDE Testklasse, die ein neues Feld nennt, braucht System.runAs im Code.
- test-hygiene-gate: kein SeeAllData=true, keine feste User-Adresse in User-SOQL.
- Rebuilder-Button: WebLink displayType=button, linkType=javascript, openType=onClickJavaScript,
  sforce.apex.execute('<Klasse>','<Methode>',[]).
- Manifeste: manifest/scr527-phase{1,2,3}.xml, Member `Obj.Field` / `Obj` / `Obj.validationRule`?
  (ValidationRule-Member-Form noch zu verifizieren — House-Muster aus Stage_Stall_Limit suchen.)

## Deploy-Reihenfolge (Memory-Regeln)
- Phase 1: CustomObject + CustomField + ValidationRule (felderzuerst, dann PS).
- Phase 2: PermissionSet + ApexClass + ApexTrigger + LWC + ReportType + WebLink.
- Phase 3: Testklassen — Deploy mit RunSpecifiedTests ODER NoTestRun + separater Test-Run.
- Validate IMMER zuerst: `sf project deploy validate --manifest <f> --target-org Test-Org`
  (Phase 1: --test-level NoTestRun, da keine Apex; Phase 2/3: RunSpecifiedTests).
- `--tests` pro Klasse wiederholen (CLI 2.150.6: komma-Liste = EIN Name).

## Offene Prüfpunkte
- [ ] Share-Insert `Forecast_Line__Share` RowCause=Manual im ersten Test beweisen (Design) — Test geschrieben (RecomputeTest-Methode 4), Beweis steht erst nach grünem Test-Run aus.
- [ ] ReportType-Spalten nach Deploy via Analytics-API verifizieren.
- [x] ValidationRule-Member-Form im Manifest: `Obj.RuleName` (z. B. `Forecast_Line__c.Forecast_Override_Reason_Pflicht`) — validiert im Phase-1-Deploy.

## Phase-1-Deploy-Befunde (2026-12-11, Session proc_4cc2017dcf51)
- User-Lookups (`Subject__c`): Plattform verbietet `required` UND `deleteConstraint` bei User-Lookups
  ("Cannot add a lookup relationship child with cascade or restrict options to User") → Felder in
  Metadaten OPTIONAL, Pflicht-Semantik via Trigger-addError (ForecastSnapshotTrigger before-insert)
  + Service-Guards. OwnerId=Subject wird systemseitig gesetzt.
- ValRule-Description >255 Zeichen = Deploy-Fehler → gekürzt.
- ValRule-NAME mit `__c`-Suffix abgelehnt → umbenannt auf `Forecast_Override_Reason_Pflicht`
  (House-Muster: `Limit_Days_Positive` ohne Suffix).
- Run mit Fixes: GRÜN — 3 Objekte, 25 Felder, ValRule in Test-Org.

## Implementierungs-Befunde Phase 2/3
- `sforce.apex.execute` erfordert **global** → ForecastRebuilder `global` (House LeadScoreRebuilder ist
  `public` — hat latent denselben Defekt; nicht übernommen).
- PermissionSetAssignment-SOQL braucht "View Setup and Configuration" (Summer '20+) →
  ForecastGuard.hasPermissionSet fängt QueryException defensiv ab (→ false); _Manager/_SalesOps tragen
  ViewSetupAndConfiguration-UserPermission selbst.
- Design-Lücke geschlossen: ForecastLineTrigger re-queued ForecastRecalcBatch bei Override-Änderung —
  sonst bleibt der Manager-Rollup bis zum nächsten Opportunity-Event alt (AC7 "roll up like everything else").
- Trigger heißt OpportunityForecastTrigger (Design nannte OpportunityTrigger — Kollisionssicherheit).
- Freeze-Test: Kalender-Unabhängigkeit via manuell congeltem Snapshot (Frozen_On = gestern) —
  house SCRUM-424 ac7-Lehre (date-dependent assertions).
- Test-Hygiene: User-Handles als Return-Werte statt `WHERE Alias =`-SOQL; genau EIN startTest-Paar
  pro Methode; DuplicateRuleHeader.allowSave (SCRUM-526-Lehre); PSA-Inserts vor Business-DML.
- LWC ohne @track/@api-Decotators — House-Bundles nutzen reine Klassen-Eigenschaften.

## Deploy-Plan ab hier (Reihenfolge)
1. Phase 2 (Apex 8+4 Test, Trigger 3, LWC, ReportType, WebLink): validate --test-level NoTestRun →
   start NoTestRun. (Memory: PS-name-assertende Tests machen Deploy-mit-Tests rot → NoTestRun.)
2. Phase 3 (3 PS + ReportType): validate NoTestRun → start NoTestRun.
3. PS-Zuweisung an BEIDE: `sf org assign permset -n <PS> -o Test-Org -b <user>` (CLI-User +
   Meerwais Osmani) + Read-Back (fls-check.sh / PSA-SOQL).
4. Test-Run: `sf apex run test` — JEWEILS eigener `--tests`-Flag (CLI 2.150.6: Komma-Liste = EIN Name).
   Oder apex-gate.sh Stufe 3 (das ist das Haus-Gate für tech-AC3).
5. Gates: fls-gate.py + test-hygiene-gate.py gegen den Diff.
6. Drift-Gate: CI prod-drift = RunLocalTests auf Prod; Validierung staged PR-Metadaten → PS-Lookups
   in meinen Tests sollten dort laufen; Fallback = ci/prod-known-test-failures.txt (dokumentierter Weg).

## Compile-Befunde Phase-2-Validate (2026-12-11, Run daf5e49)
- **`PermissionSet.DeveloperName` ist in SOQL NICHT abfragbar** ("No such column 'DeveloperName' on
  entity 'PermissionSet'") → `PermissionSet.Name = '<devName>'` (für nicht-genamste PS identisch).
  Betraf 3 Stellen: Guard.hasPermissionSet, CorrectionService, FreezeBatch. Ein Root-Error →
  Kaskaden: "Variable does not exist: ForecastGuard" (Trigger), "Dependent class is invalid"
  (Tests), "Unable to find Apex action class" (LWC).
- **`*/` in Zeile 7 eines Blockkommentars** (`Quarter_*/`) schloss den Kommentar vorzeitig →
  "Invalid identifier '—'" auf Folgezeile. Scan: `awk '/\*\// ...'` über alle Apex-Dateien.
- **Jede Apex-Klasse braucht .cls-meta.xml** — fehlendes Meta (Controller) ließ die Klasse aus dem
  Compile-Set fallen → "Variable does not exist" in allen Consumern.
- `sf project deploy validate` akzeptiert KEIN `--test-level NoTestRun` (nur RunAllTestsInOrg |
  RunLocalTests | RunSpecifiedTests | RunRelevantTests). `deploy start` nimmt NoTestRun an.
- Registry-Typ heißt **LightningComponentBundle** (nicht LightComponentBundle — RegistryError nannte
  den Vorschlag).
- `Database.Batchable<User>` + `start(): QueryLocator` inkompatibel (QueryLocator ist
  Iterable<SObject>, kein Iterable<User>) → House-Muster: `Batchable<SObject>` + Cast in execute().
- `[SELECT SUM(x) s FROM Obj].s` kompiliert nicht (Rückgabe ist List<AggregateResult>) →
  `AggregateResult ar = [SELECT SUM(x) total FROM Obj]; ar.get('total')`.
- SUM/Aggregate ohne GROUP BY liefert immer genau eine Zeile (bei 0 Datensätzen: Werte = null)
  → Single-Record-Zuweisung + null-Check.

## tmpVar1-Vorfall in der Phase-2-Validate (2026-12-11, Run proc_9ea4170192a0)
- RunRelevantTests zog ALLE bestehenden Opp-berührenden Tests heran (mein Trigger ändert Opp-Verhalten)
  — ~20 Klassen failten mit `System.QueryException: Variable does not exist: tmpVar1`.
- **Diagnose (entscheidend):** SCRUM476CompanySizeTest ALLEIN gegen die Org (ohne mein deployter Code)
  = 13/13 Pass → Org-Baseline grün → die Fehler kamen aus MEINEM gestageten Code:
  deren Opp-DML → mein Trigger → inline Batch → `IN :Set`-Bind → tmpVar1 (SCRUM-488-Muster).
- Zwischenstep (Commit 636ccc6, NICHT der Fix): List-Konvertierung aller 5 `IN :Set`-Stellen —
  brachte AENDERUNGSLOS (zwei identische Failure-Listen, gemessen). SCRUM-488-Doku sagt dasselbe:
  "still threw tmpVar1 after the List conversion — the user-context switch is the other half".
- (Erst-Hypothese "Collection-Bind" — FALSCH, disproved: siehe Root Cause unten.
  Die Binds waren von Anfang an nicht die Ursache.)
- Zwischenfixe 91ded1d (bind-freier QueryLocator + SYSTEM_MODE) und cd37ceb (keine
  Collection-Binds mehr, voller Scan + Memory-Filter) — beide AENDERUNGSLOS.
- **ROOT CAUSE (bewiesen — fls-check + Anonymous-Experimente + Stack-Trace):**
  1. `fls-check.sh Opportunity Is_Committed__c`: Feld existiert, aber **KEINE FLS an
     jemanden — auch nicht an Sys-Admin** (Auto-Grant unzuverlaessig; PS kommt erst
     in Phase 3).
  2. Anonymous-Experiment (CLI-User): exakte Query-Form = **"Invalid field:
     'Is_Committed__c'" schon beim Compile** — der SOQL-Compiler verweigert Felder,
     die der User nicht sehen darf.
  3. Validate-Stack-Trace (`recompute: line 88` -> nach Edit `line 90` — bewegt sich
     mit dem Code, also laeuft der staged Code) + "Variable does not exist: tmpVar1":
     die Runtime-Manifestation derselben Mauer — die Query kompiliert im Deploy-
     Kontext (FLS aus), faultet aber zur Laufzeit im User-Kontext, wenn das Custom-
     Feld fuer den User unsichtbar ist.
  Kette im Haus-Test: deren Opp-DML -> mein Trigger (feuert auf JEDE Opp-DML) ->
  inline Batch (erbt den User-Kontext) -> recompute-Query auf Is_Committed__c ->
  Mauer -> deren Test fault. In-Test-Angelegte User bekommen mein PS nie — auch
  keine Org-weite Zuweisung heilt die runAs-Faelle.
- **Fix (dieser Commit): FLS-Gate im Trigger** — `Opportunity.Is_Committed__c
  .getDescribe().isAccessible()` sonst return (kein Enqueue, keine Feld-Accesses).
  User ohne FLS: Trigger no-op, ihre Transaction bleibt gruen. Konvergenz:
  Rebuilder-WebLink (Sales Ops) oder naechste DML eines PS-Users — es gibt
  KEENEN Nightly-Job (nicht im Design; Luecke im Handoff vermerkt). User mit
  _Read-PS: volluer Pfad. Meine Testklassen: gruen nach Phase-3-Deploy +
  PS-Zuweisung an den CLI-User.
- Lehrregel: **Ein Trigger, der auf fremde DML feuert und Custom-Felder liest oder
  schreibt, braucht ein Describe-Gate — sonst bricht er die Transaction jedes Users,
  der das Feld nicht sehen darf. "tmpVar1" ist eine Maskerade dieser Mauer.**
- **Discriminator-Validate (proc_ec076abbf900, 3 Haus-Klassen, RunSpecifiedTests):
  tmpVar1-Weg WEITER WEG — das Gate wirkt.** Validate "failed" nur noch auf der
  75%-Coverage-Anforderung fuer meinen Code — reines Artifact der Testauswahl
  (nur Haus-Tests liefen; die decken natuerlich meinen Code nicht). Deploy-Erlaubnis
  via NoTestRun: Compile + Haus-Test-Pfad sind damit validiert.

## Org-Fakten + offene Punkte (gemessen 2026-12-11)
- devops-agent@cline.test UND meerwais.osmani@resourceful-bear-6f1u4j.com: **beide System
  Administrator** (Profile.Name per SOQL abgefragt). PS-Zuweisung bleibt house-pflicht
  (fls-gate), ist aber keine FLS-Voraussetzung fuer den CLI-User.
- OFFEN: Meine Testklassen failten in der Validate mit "fields being inaccessible on Sobject
  Opportunity" (Is_Committed__c-Inserts in System-Kontext) — obgleich der CLI-User Admin ist.
  Der Validate-Test-Kontext ist also NICHT identisch mit direktiem `sf apex run test`.
  Nach Phase-2/3-Deploy + PS-Zuweisung: meine 4 Klassen DIREKT laufen lassen. Besteht der
  Fehler dort weiter -> Tests auf runAs(PS-User) umstellen (house SCRUM-442-Muster:
  Business-DML inside runAs, Setup-DML strikt davor).
- Meine 4 Testklassen failten in der Validate erwartet: psId() findet die PS nicht (Phase 3
  deployt sie erst) — dafuer gibt es den NoTestRun-Deploy-Plan.
- CI-Status PR #256 (Run 48839360876, 17:43 UTC, auf Commit 8422656): Smoke + Drift Gate RED —
  das war die damalige Compile-Fehler-Lage (8422656), nicht die Org-Baseline. Nach Push von
  636ccc6 läuft CI neu.
- Org-Test-Queue: fremde TestRequest (707WU00001ZqsX6YAJ) blockierte kurzzeitig — abgewartet,
  nicht übersprungen (ALREADY_IN_PROCESS ist ein Queue-Signal, kein Fehler).

## 2026-12-11 (Phase-3-Deploy): Required-Felder haben KEINE PS-FLS-Eintraege

- Plattform-Regel (belegt: Deploy-Fehler + Salesforce-Help-Artikel +
  fls-gate.py:217): Felder mit <required>true</required> (nillable=false)
  duerfen KEINE fieldPermissions-Eintraege in Permission Sets/Profilen
  haben — der Deploy scheitert mit "You cannot deploy to a required field:
  <Obj>.<Field>". Offizieller Workaround: Eintraege entfernen; required-
  Felder sind ohne FLS-Eintrag automatisch zugreifbar. fls-gate.py
  ueberspringt required=true-Felder ("FLS nicht steuerbar") — das
  Acceptance-Kriterium "jedes neue Feld nennt ein PS" bleibt erfuellbar.
- Betroffen: 8 Felder, 18 Eintraege entfernt (Read 5, Manager 5,
  SalesOps 8): Line.Subject_Type__c, Line.Quarter_Key__c,
  Snapshot.Subject_Type__c, Snapshot.Quarter_Key__c, Snapshot.Frozen_On__c,
  Correction.Field_Name__c, Correction.Reason__c, Correction.Snapshot__c.
- Edit-Unterscheidungen bleiben intakt: Override_Committed_Amount__c und
  die drei Snapshot-Betraege sind nillable=true -> ihre FLS-Eintraege
  deployen. Nebeneffekt (dokumentiert): Object-Edit (Manager auf Line,
  SalesOps auf Snapshot) erlaubt Edit an required-Feldern — per FLS nicht
  einschraenkbar; beide Rollen sind per Design vertrauenswuerdig.
- Vorher im selben Zug: userPermissions-Block "ViewSetupAndConfiguration"
  aus Manager-/SalesOps-PS entfernt — die Org wies den Namen zurueck
  ("Unknown user permission"); erraten, kein Haus-Precedent. PS-Checks
  laufen jetzt ueber FLS-Describe (ForecastGuard.canOverride /
  canCorrectFrozen), keine PSA-Query mehr.


## 2026-12-11 (Testlauf 1 — 14 ran, 2 pass): Diagnose + Fix-Plan

TESTLAUF 707WU00001ZrSgC: 14 tests, 2 PASS (techAC3, ac9_managerPS — beide
rein describe-basiert, PS+FLS-Mechanik bewiesen), 12 FAIL in 4 Gruppen.
tmpVar1 WEG, FLS-Wand WEG (PS deployed + zugewiesen + Describe-Proxy greift).

**Root Causes (alle TEST-CODE; Produktions-Recompute-Logik ist KORREKT):**

1. **qKey-Formel-Bug** (Recompute/Override/Freeze): Test-Helfer nutzen
   `Math.mod(month-1,3)+1` (Dez->Q3, Apr->Q1 — FALSCH) statt Haus-Formel
   `(month-1)/3+1` (Dez->Q4, Apr->Q2). Service schreibt KORREKTE Keys
   (SOQL CALENDAR_QUARTER + ForecastGuard.quarterNumber) -> Tests fragen
   FALSCHE Quartale ab -> 0.00. BELEGT: ac5 "Expected 5000 Actual 0.00",
   ac6 "Expected 10000 Actual 0.00". FIX: qKey -> ForecastGuard.quarterKey(d).
   Freeze quarterEnd (L60-69) hat denselben Bug -> ForecastGuard.quarterEnd.

2. **Loss-Reason** (ac1Ac2, ac3Ac4): Haus-ValRule LossReason_PflichtBeiClosedLost
   verlangt Loss_Reason__c bei StageName='Closed Lost' (seit SCRUM-381,
   belegt durch Haus-Test SCRUM319:64). mkOpp setzt es nicht.
   Picklist-Werte: ZuTeuer/Wettbewerber/KeinBudget/ZeitpunktNichtPasst/
   KeinBedarfMehr/KontaktAbgebrochen/Sonstiges. FIX: mkOpp setzt
   Loss_Reason__c='Sonstiges' wenn stage=='Closed Lost'.

3. **MIXED_DML** (7 Methoden: ac8, ac7_hierarchy, ac9Ac10, ac7_peer, ac10,
   ac12, ac13): PermissionSetAssignment (setup) + Geschaefts-DML (Opportunity/
   Snapshot) in MAIN-Context gleicher Transaktion = Verstoß.
   Haus-Muster (SCRUM449 L16-19, L130-137, GRÜN in CI): PSA bleibt outside
   runAs; Geschaefts-DML UNTER System.runAs(user). Gemessene Regel:
   non-setup DML im MAIN-Context nach PSA = Verstoß; unter runAs = ok.
   ABER: Opportunity-Insert unter runAs(repA) -> Trigger feuert im repA-Context
   -> Inline-Batch laeuft als repA -> Recompute-Upsert scheitert (repA hat nur
   _Read, kein Edit-FLS auf gerechnete Felder) -> keine Zeilen.
   FIX: Geschaefts-DML unter runAs + **ForecastRecalcService.recompute(Set)
   DIREKT im Main-Context (CLI-User=SysAdmin, omnipotent)** aufrufen — das ist
   das Haus-Muster aus SCRUM367 (Logik direkt/synchron antreiben, nicht
   Database.executeBatch verlassen). recompute ist public static.

4. **executeBatch-Timing/Limit** (techAC5): Haus SCRUM367 L25-44 (empirisch,
   Run 707WU00001GGEk7): Test-Context dieser Org laesst executeBatch NUR als
   Einzel-Chunk durch; Multi-Chunk-QueryLocator -> "No more than one
   executeBatch". Timing: im startTest-Fenster enqueued -> Batch laeuft ERST
   bei stopTest (belegt: techAC5 countBefore=0 innen, countAfter=88 nach).
   Meine Batches sind Single-Chunk (11 User < 200) -> executeBatch selbst ok,
   ABER Timing vaellig. FIX techAC5: ForecastRebuilder-Instanz manuell
   driveBatchen (execute(null, actives)+finish(null)) ZWEIMAL, count/won
   davor/danach vergleichen (echte Idempotenz), kein startRebuild/executeBatch.
   countAfter==8-Assert war FALSCH (Rebuilder = ALLE aktiven User x 8 = 88).

**NICHT AENDERN:** techAC3 + ac9_managerPS (PASS, describe-only).
**recompute-Publicitaet/beide Helper: verifiziert** (ForecastGuard.quarterKey/
quarterNumber/quarterEnd public; recompute public static; freeze public static).
**test-hygiene-gate:** verbietet nur `WHERE Username/Email='...@...'` in SOQL —
meine User werden dynamisch angelegt, nie per UsernameQP gequeryt -> Fix ok.

---

## KORREKTUR 2026-12-11 (Probe-bewiesen — ersetzt die runAs-Analyse oben)

**Die obige "PSA outside runAs + recompute im Main-Context"-Annahme (Z.232-241)
ist FALSCH.** Probe-Reihe (SCRUM527ProbeRecomputeTest / ProbeAc8Test /
ProbeOverrideFlowTest, alle auf Test-Org gelaufen) beweist:

1. **MIXED_DML ist pro User.** PSA(Insert, setup) von CLI-User + jede
   non-setup DML (Opportunity/Forecast_Line__c) vom SELBEN User in derselben
   Transaktion = `MIXED_DML_OPERATION`. Exakt: "Opportunity, original object:
   PermissionSetAssignment". Unter `runAs(andererUser)` entfaellt der Konflikt
   (anderer User hat das PSA nicht-getaetigt) — ABER dann scheitert der
   Recompute-Upsert an FLS (der runAs-User hat nur Read, kein Edit auf die
   gerechneten Felder). Also: runAs umgeht MIXED_DML nicht fuer uns.
2. **`Database.upsert(toUpsert, false)` mit allOrNone=false SCHLUCKT den
   MIXED_DML-Fehler als SaveResult** -> 0 Zeilen, KEINE Exception. Darum
   "List has no rows" statt sichtbarem Fehler. (ForecastRecalcService L205-212
   hat keinen catch — wirft nichts, upsert gibt 0 erfolgreiche Zeilen zurueck.)
3. **DER EINZIGE FIX = `@TestSetup`.** User + PermissionSetAssignment in
   `@TestSetup` (eigene Transaktion, wird vor jeder Test-Methode committet).
   Die Test-Methode enthaelt dann KEINE setup DML mehr -> recompute im
   Main-Context (CLI=SysAdmin, volle FLS) laeuft ohne MIXED_DML.
   Probe-bewiesen: probe_testSetupDirectRecompute PASS,
   probe_testSetupRunAsOppThenRecompute PASS (100 %).
   **Achtung Haus-Lesson SCRUM449:** @TestSetup-Statiken sind NICHT ueber
   Methoden sichtbar -> Fixture-User in der Methode per ALIAS nachladen
   (`WHERE Alias='...'` — test-hygiene-gate erlaubt Alias, nur Username/Email
   sind verboten).
4. **ZWEI PRODUKTIONS-BUGS gefunden + gefixt (Commit 624a6ac):**
   a) `ForecastQuarterlyController.saveOverride`: `update line` (line aus der
      Check-Query mit Subject__c/Subject_Type__c gecacht) schrieb die
      gecachten Felder zurueck; _Manager hat auf Subject__c nur Read ->
      "fields being inaccessible"-FLS-Wall. FIX: `update new
      Forecast_Line__c(Id=..., 4 Override-Felder)` — frisches sObject.
   b) `ForecastRecalcService.recompute` L181: Override wurde auf DIE EIGENE
      Zeile angewandt (v==x, leaf Rep mit Override) -> repA.Committed
      ueberschrieben mit 3000 statt roh 5000. Design (AC9-Test L144): Original
      bleibt sichtbar, Override wirkt nur in Vorfahren-Rollups.
      FIX: `if (v != x && ... TYPE_REP)` — Override nur fuer FREMDE
      Subtree-Mitglieder.
5. **Override-Flow komplett probe-verifiziert** (ProbeOverrideFlowTest PASS):
   saveOverride unter runAs(mgrX) -> repA.Committed=5000 (roh), Override=3000;
   mgrX/dirY Rollup=3000 (effective). @TestSetup + beide Fixes zusammen.

**RESTRUKTUR-PLAN (naechster Schritt):** 4 Testklassen -> User+PSA in
@testSetup, Methoden laden Fixture per Alias. Recompute direkt in der Methode
(CLI). NICHT anfassen: techAC3, ac9_managerPS (describe-only, PASS).
techAC5: EIN startTest/stopTest-Paar (zweites -> "Testing already started").

---

## FINALSTAND 2026-12-11 (Handoff an Architect-Agent)

**apex-gate GRUEN** (validate 21/21, in sync, run 0 % Fail-Rate). Die drei
Delta-Klassen, die unter 75 % lagen, sind jetzt ueber der Schwelle:

- `ForecastFreezeScheduler` (0 %): `execute()` delegiert an `@TestVisible
  freezeIfDue(Date)` — Laufzeit-Verhalten unveraendert (`Date.today()`), aber
  Tests koennen das Referenzdatum injizieren. Neue Klasse
  `SCRUM527ForecastCoverageTest` (7 Methoden, alle PASS).
- `ForecastQuarterlyController` (68,5 %): `getOwnForecast` (OK + NO_ACCESS)
  und `saveOverride` canOverride-Fehlerpfad abgedeckt.
- `ForecastLineTrigger` (71,7 %): Loesch-Guard-Test (kein Bypass -> addError).

**ReportType `SCRUM527_Forecast_Vs_Actual`: deployed + verifiziert.** Ground
Truth dafuer ist NUR das Retrieve INS Projektverzeichnis:
- Analytics-REST `/analytics/reportTypes/<Name>` liefert ein FEHLER-ARRAY
  ("is not a report type") — nicht als Existenz-Nachweis tauglich.
- `retrieve --output-dir <extern>` -> `OutputDirOutsideProjectError`;
  `--output-dir /tmp` -> "Nothing retrieved" (FALSCH-NEGATIV).
- Retrieve OHNE `--output-dir` (in Projektordner) holt den ReportType; git
  markiert `M`, Diff gegen Backup = nur Trailing-Newline. Deploy "Unchanged"
  war also korrekt.
- Report-INSTANZ + Level-Sharing (Public Groups based) sind ORG-Schritte
  (@devops-agent), kein Quellcode.

**Probe-Klassen in Test-Org** (`SCRUM527Probe{Ac8,OverrideFlow,Recompute,
TestSetup}Test`): Debug-Artefakte, liegen in Test-Org aber NICHT im Branch.
5/11 Methoden FAIL (ProbeAc8: MIXED_DML by design; ProbeRecompute: "0 lines"
Diagnose).
- LOESCHEN BLOCKIERT: Deny-Rule `*--post-destructive-changes*` ("Do NOT retry
  or rephrase") — User-/DevOps-Entscheidungsbedarf.
- KEIN CI-Risiko: ci.yml:197-217 erkennt die `*Test.cls`-Aenderungen im
  Branch -> laeuft mit `RunSpecifiedTests` nur ueber die geaenderten
  Testklassen, NICHT `RunAllTestsInOrg`. Die Probes werden von CI nie
  ausgefuehrt; das Drift-Gate laeuft gegen Prod-Org (dort existieren sie nie).

**Gates gesamt:** fls-gate GRUEN, test-hygiene-gate GRUEN, apex-gate GRUEN.
**Test-Status:** 21/21 (5 Klassen), Pass Rate 100 %.
**PS-Read-Back:** 3 PS (`SCRUM527_Forecast_Read`/`_Manager`/`SCRUM527_SalesOps`)
je an devops-agent UND Meerwais Osmani zugewiesen (6 Zuweisungen).
