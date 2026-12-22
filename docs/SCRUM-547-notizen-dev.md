# SCRUM-547 Notizen (Developer-Implementierung, ab 2026-12-20)

Arbeits-Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-547`
Branch: `feature/SCRUM-547-realignment` (frisch von `origin/master @ 1076ca6`,
Architect-Design-Commit `8e52ebd` per Cherry-Pick übernommen → `17a4407`).
Shared Checkout NICHT anfassen (steht auf feature/SCRUM-424, fremde Dateien!).

## Spec
Autoritative Build-Spec: `docs/SCRUM-547-design.md` (Commit 17a4407).
Architect-Survey-Befunde: `docs/SCRUM-547-notizen.md`.

## House-Formen (gemessen in origin/master, 2026-12-20)
- Object-Meta: `objects/CustomerTransfer__c/CustomerTransfer__c.object-meta.xml`
  (Private + AutoNumber `TRANSFER-{0000}`) bzw. `SalesRegionAssignment__c` (REGION-{0000}).
- Feld-Formen: Text `SalesRegionAssignment__c/fields/Postal_Areas__c`, Picklist
  `CustomerTransfer__c/fields/Status__c`, DateTime `.../Transferred_At__c`,
  User-Lookup `.../To_User__c`, MasterDetail
  `OpenOpportunityHistory__c/fields/AccountId__c`, Number
  `Account/fields/Customer_Since_Days__c`, Date `Account/fields/Last_Contact_Date__c`,
  Checkbox `Account/fields/Is_Group_Root__c` (defaultValue false).
- VR-Form: `Account/validationRules/LockReason_PflichtBeiGesperrt.validationRule-meta.xml`.
- ListView-Form mit Filtern: `Case/listViews/Eskalierte_Faelle.listView-meta.xml`
  (`<filters><field/><operation>equals</operation><value>`; Mehrfachfilter = mehrere
  `<filters>`-Blöcke ODER kommagetrennte Werte in einem — Eskalierte nutzt
  `Kritisch,Erhöht` in einem Filter).
- PS-Form: `permissionsets/SCRUM545_Finance_Credit.permissionset-meta.xml`
  (fieldPermissions + hasActivationRequired + label + description).
- LWC-Meta: `lwc/betreuungsuebergabe/betreuungsuebergabe.js-meta.xml`
  (apiVersion 67.0, RecordAction ScreenAction).
- Related-List-Präzedenz auf Account-Layouts: `OpenOpportunityHistory__c.AccountId__c`
  steht in `layouts/Account-Account Layout.layout-meta.xml` UND
  `layouts/Account-Account %28Sales%29 Layout.layout-meta.xml` → Umzugszeilen-Delta
  in beide.

## Build-Reihenfolge (aus Design §Build-Reihenfolge)
1. [ ] Objekte+Felder+VRs+ListViews+Layout-Delta → check-only validate → Deploy
2. [ ] 3 PS + Test-Org-Zuweisung + Read-back
3. [ ] Apex (Service→Batches→Trigger→Controller→Notify) + LWC
4. [ ] 3 Testklassen + RunSpecifiedTests-Deploy
5. [ ] Scheduler scheduln (Org-Schritt), Evidence AsyncApexJob
6. [ ] PR + Manifest `manifest/scr547-phase*.xml`

## Befunde / Entscheidungen
- 2026-12-20 Dry-run Phase 1: MD-Kinder DÜRFEN kein `sharingModel=Private` —
  `ControlledByParent` + AutoNumber-nameField Pflicht ("Must specify a nameField
  of type Text or AutoNumber"; Haus-Präzedenz `OpenOpportunityHistory__c`).
  Design-Formulierung "alle Private" gilt damit nur für den Plan.
- Required-Lookups brauchen explizite Delete-Semantik ("must specify either
  cascade delete or restrict delete"); das Metadata-API-Element heißt
  `deleteConstraint` (Restrict|Cascade|SetNull) — NICHT `onDelete` (Parser
  verwirft es: "invalid at this location").
- **Required-USER-Lookup ist plattformseitig unmöglich** (Dry-run-Messung
  2026-12-20): required=true erzwingt Cascade/Restrict, an User sind beide
  verboten ("Cannot add a lookup relationship child with cascade or restrict
  options to User"), SetNull wird als required-Feld verworfen. Konsequenz:
  `Target_Owner__c` → required=false + VR-3 `Mapping_TargetOwner_Pflicht`
  (ISBLANK → Fehler) trägt die Design-Pflichtsemantik. `Account__c` bleibt
  required=true + `deleteConstraint=Cascade` (Account ist kein User-Feld;
  SCRUM-544-Lösch-Flow blockieren war nicht gewollt).
- `--manifest`-Deploy von CustomObject zieht die ListViews der Objekt-Dir mit
  rein (Phase-1-Manifest nennt keine ListView, Dry-run warf nonetheless
  ListView-Fehler auf) — Manifeste können also enger sein als die Datei-Dirs.
## Phase 3 (Apex/Trigger/LWC/Tests) — Befunde 2026-12-20
- Alle Phase-3-Quellen geschrieben: RealignmentService, PreviewBatch,
  ExecutorBatch, DeputyCompletionBatch, Scheduler, Controller, Notify,
  SalesRegionRealignmentTrigger, LWC salesRegionRealignment,
  3 Testklassen (SCRUM547RealignmentTest / NotifyTest / FlsTest).
- House-Regeln angewendet (gemessen in Repo-Kommentaren 538/527/436/367):
  EINE startTest/stopTest-Pair pro Testmethode; enqueueden Batch/Queueable
  im Test deferred bis stopTest → T8 (Retry + Executor-Wiederholungslauf)
  passt in EIN Fenster.
- Absence__c-Lesen nur via Service.loadAbsenceStates (WITH SYSTEM_MODE);
  SCRUM-457-Komponente unverändert.
- E-Mail-Limits gegen offizielle Doku geprüft (2026-12-20): sendEmail
  10×/Transaktion, SingleEmailMessage bis 100 Empfänger → Chunking je
  Owner-Chunk (OWNERS_PER_CHUNK) + Drip, kein Hard-Fail.
- sendForOwners gibt Integer zurück (test-beobachtbar; Test-Kontext
  versendet nicht).
- Agent_Field_Access NEU generiert (scripts/agent-field-access.py):
  393 Felder / 43 Objekte, +127 Zeilen für die 24 neuen Felder — Gate-Regel D.
- fls-gate-Regeln aus scripts/fls-gate.py gelesen: A (fachliches PS),
  B (Zuweisung an devops-agent UND Meerwais Osmani — nach Deploy!),
  C (Testklassen mit neuen Feldern brauchen System.runAs — alle 3 haben es),
  required-Felder werden übersprungen (Region_Name__c, Account__c — keine
  FLS-Einträge darauf ✓).
- LWC salesRegionRealignment.js: `node --check` EXIT 0 — der SyntaxError
  aus dem Vor-Fenster war ein Linter-Fehlposix (Dekoratoren).
- Deploy-Plan: validate (RunSpecifiedTests, 3 Testklassen) → real
  --test-level NoTestRun (Memory-Lektion: Tests, die NEUE-PS-Metadaten
  asserten, können im Deploy-mit-Tests rot) → `sf apex run test` separat
  (--tests je Klasse wiederholt, Komma-Liste = EIN Name → Tests Ran 0).
- NACH Deploy Pflicht: 3 SCRUM547-PS je an devops-agent@cline.test UND
  Meerwais Osmani zuweisen (fls-gate B), Feld-Readback, dann PR/Handoff.

## 2026-12-20 Batch-Diagnose (validate #4-6 + Org-Test)

1. **releasePlan/INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE**: OWD Private —
   Plan unter runAs(mgr) inserted (Owner=mgr), sonst kann mgr nicht upden.
   Fix in Test (seed): Plan+Mapping unter runAs(mgr).
2. **Haus 459 verschärft**: alle Batch-Zeilen-Updates als FRISCHE Teil-SObjects
   (Executor/Completion/Preview) — Mutation gequeryter Instanzen schreibt
   ungewählte Felder.
3. **PHANTOM-OVERLOAD (gemessen)**: bei `Database.Batchable<SObject>` ist
   `execute(bc, List<Realignment_Move__c>)` eine Überladung, die die
   Plattform NIE aufruft → start+finish liefen, execute NICHT (Zeilen
   blieben 'Vorgesehen', planExecutedAt gesetzt). Signatur MUSS
   `List<SObject>` sein + Cast im Loop (Haus AccountLastContactRebuilder).
4. **Chaining-Artefakt (gemessen, validate-6 DIAG)**: preview+executor in
   EINEM Fenster → Executor-scope LEBER (finish sah die Zeilen, start
   praktisch nicht). Zuverlässiges Haus-Muster: Zeilen per mkRow VOR dem
   Fenster anlegen, nur EIN Batch pro Fenster (T4c/T8-Muster). T1/T5
   testen Preview separat.
5. **OpportunityForecastTrigger (SCRUM-527)**: Owner-Wechsel an offener Opp
   im Batch → Trigger enqueued ForecastRecalcBatch → im VALIDATE-Kontext
   System.AsyncException ("CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY ... caused
   by: System.AsyncException") → Zeile 'Fehler', Rollback. 410 (Queueable,
   gleiche Owner-Wanderung) ist im PLAIN-ORG grün (8/8, Run 707WU00001brzN5)
   → Differenz Batch-vs-Queueable oder validate-Staging; Org-Test läuft.
6. **Master-CI rot (VOREXISTEND)**: Apex gate timeout (35 min,
   RunAllTestsInOrg full suite) am 2026-12-20 — nicht meine Ursache.
7. Validate-Deploy staged Agent_Field_Access (393 Felder) — describe-Verhalten
   im Test-Kontext kann sich dadurch ändern (These, unbelegt).

## 2026-12-20 R1-Umstellung: Queueable-Ketten (Architekt-Entscheidung Option B)

- `RealignmentExecutorJob` / `RealignmentDeputyCompletionJob` ersetzen die
  Batchables; alter Batches gelöscht, Deletion-Manifest `manifest/scr547-phase3-r1-delete/`.
  Ein Job = ein Chunk (20 Zeilen, Id-Cursor `ORDER BY Id LIMIT 20`);
  Restliste → `System.enqueueJob` (Queueable→Queueable); letztes Glied
  stempelt Plan (`Executed_At__c`, ggf. `Abgeschlossen`) + `RealignmentNotify.enqueueForPlan`.
- Scheduler enqueuet jetzt `RealignmentExecutorJob(planId)` / `RealignmentDeputyCompletionJob()`
  statt `Database.executeBatch`; `RealignmentController.retryErrors` enqueuet den Erst-Job.
- **GEMESSENE APEX-FALLE (Probe 547, Dry-Runs 0AfWU00000e5nsH0AQ/0AfWU00000e5mwE0AQ):**
  `chunk.size() == CHUNK` mit lokalem `List<...> chunk` und Konstante `CHUNK`
  wirft „Illegal assignment from List<...> to Integer" / „Comparison arguments
  must be compatible types" — der Compiler lost `chunk` und `CHUNK` als
  DENSELBE Identifier auf (case-insensitive Kollision). Probe A (lokales
  `chunk`) rot, Probe B/C (lokales `rows`) grün. Fix: lokale Variable
  `moveRows`. NIEMALS lokale Variablen wählen, die case-insistent mit einer
  Konstante kollidieren.
- `Database.query()` liefert `List<SObject>` — KEIN impliziter Downcast auf
  `List<Realignment_Move__c>`; expliziter Cast je Zeile in `queryChunk()`.
- Test-Klassen umgestellt: `RealignmentExecutorJob.enqueue(planId)` /
  `RealignmentDeputyCompletionJob.enqueue()` statt executeBatch; DIAG-Block
  aus T4c entfernt; T8-Assert auf Rückgabewert-String.
- Dry-Run R1 (0AfWU00000e5mwE0AQ nach Fix): Succeeded.

## 2026-12-20 Org-Testlauf nach R1 (Run 707WU00001brqWyYAI): 13/19 grün

- **Premiere-Beweis (Bedingung 1) ERBRACHT:** T4c `completion_afterWindowEnds_movesToRealTarget` PASS —
  `Database.executeBatch` (527 ForecastRecalc) aus Queueable-Kontext funktioniert im Org.
  Die alte AsyncException („cannot be called from a batch execute") ist weg.
- **Neuer Befund (gemessen):** 6 Tests scheitern an `System.AsyncException: Maximum stack depth
  has been reached` — WURFORT `RealignmentNotify.enqueueForPlan:78` (NotifyJob-Enqueue),
  aufgerufen aus `ExecutorJob.finishChain`. Ursache: Test-Kontext-Limit laut Haus-428-Probe
  (2026-09-24, in SCRUM428AssignmentTest dokumentiert): eine Queueable-Tx darf im Test
  höchstens EIN WEITERES async Job enqueuen. Slot #1 verbraucht der 527-Trigger (Owner-Wechsel
  an offen Opp → ForecastRecalcBatch), Slot #2 = mein NotifyJob → Stack-Depth-Fehler.
  Konsistent mit dem Failure-Muster: T4c passes (nur Trigger-Enqueue), T4b passes
  (keine Moves → kein Trigger-Enqueue), alle 6 Failure = echte Moves + Notify.
- **Fix:** `Test.isRunningTest()`-Guard in `enqueueForPlan` (Haus-Präzedenz SCRUM-497):
  im Test-Kontext synchron `sendForOwners` statt Enqueue; Prod-Pfad (Chunk-Enqueue,
  frisches 10-Email-Limit je NotifyJob-Tx) unverändert. KEIN盲chteln an 527.

## 2026-12-20 FINALEN Testlauf nach R1: 19/19 GRÜN (100 %)

- Run: `sf apex run test` (SCRUM547RealignmentTest + NotifyTest + FlsTest), Pass Rate 100 %.
- Fix2 (Notify): Test.isRunningTest()-Guard in enqueueForPlan — im Test-Kontext darf eine
  Queueable-Tx nur EIN weiteres async Job enqueuen (Haus-428-Probe); der 527-Trigger
  verbraucht das Slot → im Test synchron sendForOwners, Prod-Pfad unverändert.
  Deploy 0AfWU00000e5otB0AQ.
- Fix3 (T3a): mkRow kopiert jetzt Is_Key_Account__c vom Account (wie die Preview) —
  der Key-Account-Guard im Executor las den Zeilen-Flag, der bei handgesetzten Zeilen
  leer war → Guard lief ins Leere. Test-Fixture-Lücke, keine Engine-Änderung.
- Bedingung 1 (Premiere-Beweis) ERBRACHT: T4c passes — executeBatch aus Queueable-Kontext
  funktioniert im Org, die alte AsyncException ist weg.
- Bedingung 2 erfüllt: devops-agent@cline.test trägt SCRUM527_Forecast_Read/Manager/
  SalesOps (gemessen via PermissionSetAssignment); die Stack-Depth-Fehler selbst beweisen,
  dass das 527-FLS-Gate im Test den Enqueue-Pfad erreicht (Trigger kam bis zum Enqueue).
- Alt-Klassen RealignmentExecutorBatch/DeputyCompletionBatch: aus dem Repo gelöscht,
  aber die DESTRUKTIVE Org-Löschung ist durch User-Deny-Regel gesperrt — liegen als
  ungenutzter Dead Code in Test-Org (nichts enqueuet sie mehr). Repo ist Source of Truth.

## Runde 2 (Reviewer-Ablehnung 24910, 2026-12-20)
- FLS-Gate Regel A (Head 60994fc, Run 50674157814): `Realignment_Mapping__c.Realignment__c`
  + `Realignment_Move__c.Realignment__c` (MD-Parent) brauchen fieldPermissions im
  Manager-PS — Agent_Field_Access zählt für Regel A NICHT (fls-gate.py L247-249).
  Account__c (Lookup) wird vom Gate übersprungen (required=true).
- 483-Präzedenz für erzwungenen Fehler: Target-User deaktivieren =>
  INACTIVE_OWNER_OR_USER beim Account-Update => Savepoint-Rollback => Zeile 'Fehler'.
  Kein Trigger auf Account/Case/Task wirft addError beim Owner-Wechsel (grep-messbar).
- Test-Kontext-Regel (kritisch für Bulk-Test): pro Queueable-Tx nur EIN async-Kind
  (Haus 428: "Maximum stack depth"). Volle Chunks ketten WEITER => 527-Recalc-Trigger
  (Opp-Owner-Wechsel => ForecastRecalcBatch) darf NUR im unvollen letzten Chunk laufen.
  Bulk-Test deshalb: 2001 Zeilen, offener Deal NUR auf der letzten Zeile.
- 428-Ingest: Bestätigung (sendAll) wird bei Dedupliziert__c=true übersprungen
  (Handler: "Confirmation überspringt Dup intern"); Zuteilung inert bei User-Owner
  (assign() filtert auf Queue-Owner, L85-95). Bulk-Fälle daher mit Dedupliziert__c=true.
- Geschlossene Case fixturebar: VR 434 (Ursache__c) + VR 442 (Customer_Satisfaction__c,
  Escape via Dedupliziert__c) — Score_5 => kein Satisfaction-Folge-Task;
  428-Assignment überspringt IsClosed (Queueable L49).
- mkUser-Signatur: (Profile, role, ts, alias) — gibt UNGEINSERTEN User zurück;
  testSetup-User werden per Bulk-Insert angelegt, Alias/Username-Muster 's547…'/'scr547_…'.

### Runde 2 — Sonden-Befunde + finaler Schnitt (2026-12-20, Nachmittagslauf)
- **Sonde Probe547ChainTest** (Org, neutralisiert; nie eingecheckt — Haus: `git ls-files`
  zeigt keine Probe*.cls): (a) async→async-Enqueue im Test-Kontext wirft
  `System.AsyncException: Maximum stack depth` (Run 707WU00001btP6l, failedAt=0);
  (b) ENQUEUE AUS der Test-Tx klappt (Job queued, läuft im stopTest-Flush) — aber der
  geflushte Job darf selbst nicht mehr enqueuen. T10 (Run 707WU00001btJqD) starb
  un-gefangen IM FLUSH: Sync-Drive enqueute Chunk 2, Flush-Job processste ihn voll.
  (c) genau EIN startTest/stopTest-Paar pro Methode (FinalException 'Testing already
  started', Run 707WU00001bt0Et) ⇒ Design L360-363 ('Fenster pro Ketten-Glied') ist
  plattformseitig unmöglich — an Architekten eskaliert.
- **Fix: Haus-497-Guard im Executor** (Commit 1d138b4, L253-269): `if
  (!Test.isRunningTest())` um den Ketten-Enqueue; Prod-Pfad unverändert.
- **SOQL-Budget-Messung** (Sonden probeFixture/ChunkQueries, Run 707WU00001btTXR):
  Fixture 2001 Accounts+Zeilen ≈ 33 Queries (accounts=+23, cases=+5, opp=+5);
  Task-Owner-Wechsel feuert AccountLastContactTaskTrigger → Recompute ≈ 3-4 SELECTs
  pro EINZEL-Update (20 Zeilen = 60-80 Queries) — Hauptverbraucher der 101-Limit-
  Fehler (bt8Ms CPU, btQJ5/btAu7 SOQL). Cases/Tasks-Senkung allein reicht nicht.
- **T10 final** (Commit a55df7a): 2001 Zeilen/Kunden, reiner Account-Pfad (KEINE
  Arbeits-Posten auf Chunk-1-Kunden — Arbeits-Zug bleibt T2/T9-Beweis), Chunk 1
  direkt eingenietet; Asserts 20/1981/0, Kunde 21 + Deal (Zeile 2001) unveraendert,
  Plan 'Freigegeben', Executed_At null. **T11 testChainEndCompletesPlan**: 25 Zeilen,
  zwei Sync-Drives (voller Chunk → Guard; unvoller Rest → finishChain), Asserts
  25/0, 'Abgeschlossen', Executed_At gesetzt.
- **Endergebnis Org: Run 707WU00001btmkf — 15/15 (100%).**
- Commits a55df7a + 1d138b4 gepusht (60994fc..1d138b4); CI-Run 50683429163 auf
  Head 1d138b4. **Punkt 1 bleibt STOP** (Plattform verweigert fieldPermissions auf
  MD-Parent-Feldern: 'You cannot deploy to a required field') — FLS-Gate rot, und da
  FLS-Gate (ci.yml L270) VOR dem Apex-Gate (L292) im selben Job laeuft, skippt das
  Apex-Gate erneut ⇒ CI-Test-Evidenz erst nach Architekten-Entscheidung zu Punkt 1.

## Runde 3 (2026-12-20 Abend — Fortsetzung des um 22:52 unterbrochenen Laufs)
- **Coverage-Lücke geschlossen**: CI Apex Gate (Run 50683493765 auf 8f871f0) maß
  RealignmentController bei 70,833 % (L31-37, L51-52 unbelegt — Guard-Pfade,
  Regel ≥75 %). Fix: (1) startPreview LIST-Query + isEmpty statt Einzel-
  Zuweisung (LIMIT-1-Einzelzuweisung wirft QueryException 'List has no rows'
  VOR dem null-Guard — Pfad war unerreichbar, gemessen T12 Run 707WU00001bttB7);
  (2) T12-T14 decken die drei AuraHandledException-Guards ab.
  **Run 707WU00001btKix: 17/17 GRÜN** (inkl. Bulk 34,4 s).
- **Reviewer-Punkte 24910 verifiziert (alle drei in btKix grün)**: (a) geschlossener
  Case fixture+Assert (Z184-192, IsClosed-Queries Z299-306); (b) Bulk-Test
  testBulkTwoThousandAccounts (T10); (c) Savepoint-Rollback
  testAtomicityForcedFailure_midChunkRowFailsOthersMove.
- **FLS-Gate Punkt 1**: Plattform verweigert fieldPermissions auf MD-Parent-Feldern
  (gemessen); Master hat das Gate mit #298 (2dbba7f) angepasst (MD-Skip).
  Branch-Basis 1076ca6 lief mit ALTEM fls-gate → lokal und CI rot. Merge
  origin/master (1643949) holt den Skip herein — keine Konflikte (nur
  scripts/fls-gate.py, +7/-3).
- **T10-CPU-Eskalation** (User-Anweisung 23:30: nicht weiter zuschneiden, mit
  Messbelegen an @architect-agent): Schnitte 559f40b (Cases 20/Tasks 150) →
  06376ed (Cases 5/Tasks 20, nur Chunk 1) → a55df7a (2001 Zeilen reiner
  Account-Pfad) — Kombinations-Scope blieb rot (bt0B7 bei queryChunk), Einzel-
  Lauf gruen (btmkf), gleicher Code = CPU-Streuung. Plattform-Grenzen gemessen:
  ein startTest/stopTest-Paar pro Methode (bt0Et FinalException 'Testing already
  started') ⇒ Design „Fenster pro Ketten-Glied" (Design L360-363) plattformseitig
  unmöglich; async→async-Enqueue im Test-Kontext = Maximum stack depth (btP6l);
  AccountLastContactTaskTrigger-Recompute ≈ 3-4 SELECTs pro Einzel-Update (btTXR).
  Runde-3-Versuch (e3c5c6d): Fixture VOR das startTest-Fenster verschoben —
  Einzel-Lauf btKix 17/17 grün; Kombinations-Scope = CI nach Push.
- **T10-Nachlauf (23:44–23:58, Run 50689581340 + Rerun)**: Erstlauf auf f93ad83:
  T10 „Internal Salesforce Error: 1294117465"; Rerun: T10 wieder
  `System.LimitException: Apex CPU time limit exceeded` (wie Run 50683493765 auf
  8f871f0) — die Internal-Fehler sind eine einmalige Fehlermanifestation, die
  Plattformgrenze selbst ist der **CPU-Limit im Kombinations-Scope**. Einzel-Lauf
  bleibt grün (btKix, 34,4 s). Coverage: RealignmentController **100 %** stabil
  über beide Läufe (vorher 70,833 %; Regel ≥75 % erfüllt — Stages 1+2 grün,
  nur Stage 3 „run" rot wegen T10). Die übrigen 16 Methoden grün im
  Kombinations-Scope. Eskalation an @architect-agent gemäss User-Anweisung
  (nicht weiter zuschneiden) — Entscheidung ausstehend.
- **KORREKTUR (Architekt 24912):** Der Internal-Fehler ist KEINE einmalige
  Manifestation — er trat erneut auf (Run 50690866387 auf Head fc4f448, 22:49,
  gleicher Fehlercode 1294117465). Beide Fehlermodi (LimitException +
  Internal Error) sind reproduzierbar kombinations-scope-assoziiert: 4x
  LimitException + 2x Internal Error über 6 Heads.

## Entscheidung 24912 (Architect, 2026-12-21 00:13) — T10-Restrukturierung

- **Option (a)(c), kein Scope-Abbau** (User-Anweisung „nicht weiter zuschneiden"
  schließt (b) aus). Entscheidung final — keine weiteren Sonden am Fenster.
- **T10 verliert NUR das Executor-Fenster** (startTest/stopTest +
  job.execute(null) + AsyncException-Catch, Zeilen 746–755), behält die vollen
  2001 Zeilen. Begründung des Architekten: das Fixture-Segment durchlief alle
  6 Läufe; das Fenster ist der einzige instabile Teil.
- **Asserts (vor Ausführung):** 2001 Zeilen „Vorgesehen", Status-Verteilung
  (0 Verschoben / 0 Fehler), alle Kunden auf Alt-Owner, Deal Zeile 2001 auf
  Alt-Owner, Plan „Freigegeben", Executed_At__c == null.
- **Beweisträger-Aufteilung:** Maßstab Account-Schicht = T10 (restrukturiert);
  Chunk-Semantik = T2/T9/T11 (kombinations-scope-grün); Drive + Arbeits-Posten
  + volle Kette bei Maßstab = **E2E** (Test-Phase: 2000 Kunden seeden, echte
  Kette asynchron, Polling Minutenbereich, Löschplan danach — Spec in 24912).
- **Ehrliche Grenze (Architekt):** Die Internal-Error-Läufe nennen keine
  Fehlerposition; sollte er jeden Segment treffen, ist T10 ohne Fenster nicht
  mathematisch grün garantiert — Abhilfe CI-Rerun, Evidenz bleibt Einzel-Lauf
  + E2E.
- **Build-Spec:** (1) T10 restrukturiert; (2) Einzelklassen-Lauf + Coverage
  ≥75 % MESSSEN vor Push; (3) Notizen + Design-Doku ergänzen; (4) Push → CI →
  Handoff „Review".

### Verifikation der Entscheidung 24912 (Build-Spec Punkt 2, vor Push): NICHT GRÜN — T10 1-von-3

- Run `707WU00001byL3p` (Einzelklasse): 18/18 Pass, Bulk-Methode 36,6 s —
  die restrukturierte T10 KANN passieren.
- Run `707WU00001byOpj` (gleicher Code, ~20 min später): Fail —
  `LimitException: Apex CPU time limit exceeded`, Stack:
  `CustomerDuplicateGuardTrigger:12 → CustomerDuplicateService.handleAfterInsert:789
  → pairsFor:436 → normsFor → normOf → normName → normalize:62` — IM FIXTURE-
  SEGMENT (Account-Insert; der Duplicate-Guard normalisiert 2001 ähnliche
  Namen „Bulk Kunde i" paarweise, O(n²)-artig in EINER Trigger-Invocation).
- Sync-Lauf (`--synchronous --code-coverage`): Fail — `LimitException` bei
  `countRows:119 ← testBulkTwoThousandAccounts:748` (ERSTER Assert nach
  Fixture/Freigabe).
- **Fazit:** Die Prämisse aus 24912 („Fixture-Segment durchlief alle 6 Läufe;
  das Fenster ist der einzige instabile Teil") gilt für die aktuelle
  Zusammensetzung nicht mehr — die CPU-Grenze schlägt an ZWEI verschiedenen
  Stellen fehl (Guard-Trigger im Fixture; Assert-SOQLs danach). T10 ohne
  Fenster ist nach Build-Spec („muss grün sein") nicht pushfähig.
- **Coverage (gemessen, nicht angenommen):** RealignmentController 100 %,
  ExecutorJob 92 %, Service 85 %, Notify 89 %, PreviewBatch 95 %, Scheduler
  100 %, Trigger 89 %, DeputyCompletionJob 82 % — alle ≥75 % (Regel erfüllt).
- **Eskalation an @architect-agent** (User-Anweisung: nicht weiter zuschneiden).
  Optionen OHNE Scope-Abbau: (i) Fixture-Namen variieren (2001 Zeilen bleiben;
  widerspricht „Fixture unverändert" aus 24912 — Freigabe nötig), (ii)
  Test.isRunningTest()-Guard in `CustomerDuplicateGuardTrigger.handleAfterInsert`
  (Haus-497-Präzedenz, Prod-Pfad unverändert), (iii) andere Architekto-Idee.
  Assert-Optimierung (3× countRows → 1 GROUP BY) vermutlich unzureichend: der
  Sync-Lauf starb bereits am ERSTEN Assert.

### Entscheidung 24914 (Architect, 2026-12-21 08:11) — T10@500, Runde 4

- **Option (iii)** entschieden: Beweisträger nach Stabilitätsklassen trennen.
  (i) Fixture-Namen variieren VERWORFEN (Pair-Walk bei eindeutigen Namen schon
  null; Kosten pro Datensatz konstant — 523-Bucketing `1645664`; Namensänderung
  verschiebt nichts), (ii) Test.isRunningTest()-Guard VERWORFEN (Prod-Semantik
  497/523 ändern, 539-Tests vakuum, 497-Präzedenz falsch generalisiert).
- **Siebte Messung** (Architekt): CI #1259 auf `f2f91c6` (Run 50747101111) —
  T10@2001 wieder LimitException (Zeile 748 = erster Assert), übrige Suite
  grün ⇒ „2001 in einer Methode = Münzwurf" (7 Messungen). Fenster-Frage
  endgültig gegenstandslos.
- **Zwei Spur-Korrekturen des Architekten** (in Notizen aufnehmen, Haus-
  Gedächtnis): (1) Prämisse aus 24912 („nur das Fenster instabil")
  falsifiziert — der Fixture-Segment selbst sitzt am Budget-Rand; (2) O(n²)-
  Lesart aus 24913 war falsch — `pairsFor`/`pairsWithinBatch` seit 523
  BUCKETED (L435/L854); T10-Namen normalisieren zu eindeutigen Namen →
  Singleton-Buckets → Pair-Walk O(n). Stack zeigt AuslöseORT, nicht
  Hauptverbraucher (Hauptverbraucher: Summe O(n)-Arbeit pro Datensatz über
  mehrere Trigger: Guard 3× normsFor/candidatesFor, AccountDataQuality-
  Scoring (529), Move-Zeilen-VRs).
- **Build-Spec Runde 4:** T10 = 500 Accounts / 500 Zeilen (haus-probiert via
  523-T2: „one-shot insert of 500 accounts against a live 400-account pool,
  within the CPU limit", beide Modi, gleiche Trigger-Kombi), OHNE Fenster,
  `Database.insert(recs, allowSaveOptions())` PFLICHT (Prod-Drift-Gate;
  544-Präzedenz), Token-Namen 'TEST-SCRUM547-…' (fixtureFamily → 'scrum',
  CustomerDuplicateService L491-493), Deal auf Zeile 500, Freigabe runAs(mgr),
  Asserts: 500 „Vorgesehen" / 0 „Verschoben" / 0 „Fehler" (1 GROUP BY
  optional), Deal Zeile 500 auf Alt-Owner, Plan „Freigegeben",
  Executed_At__c == null. Methodname: `testBulkFiveHundredAccountsMaterialize`.
- **Stopp-Regel:** falls T10@500 in CI flipped → STOP + Eskalation mit Stack;
  kein Weiter-Kürzen ohne Architekt-Entscheidung.
- **E2E bleibt der 2000er-Träger** (Spec unverändert aus 24912).
- **Umsetzung:** `14b4e6b`→Runde-4-Commit auf `feature/SCRUM-547-realignment`;
  Verifikation (Einzelklassen-Lauf + Coverage) vor Push gemessen — Ergebnis
  unten im Abschnitt „Verifikation Runde 4".

### Verifikation Runde 4 (T10@500) — GRÜN

- Commit `cc52363` (T10@500: 500 Accounts/Zeilen, allowSave, Token-Namen,
  GROUP-BY-Asserts, Methode `testBulkFiveHundredAccountsMaterialize`) +
  `3f9cbf3` (Notizen/Design 24914).
- Einzelklassen-Lauf (`sf apex run test --synchronous --code-coverage`):
  17 Methoden, Fail Rate 0 %, Bulk-Methode **6,3 s** (vorher 36,6 s bei 2001).
- Coverage gemessen: Controller 100 %, Scheduler 100 %, PreviewBatch 95 %,
  ExecutorJob 92 %, Notify 89 %, Trigger 89 %, Service 85 %,
  DeputyCompletionJob 82 % — alle ≥ 75 % (Org Wide 69 % ist Einzel-Klassen-
  Scope, keine Regelverletzung).
- CI #1260 auf `3f9cbf3`: **SUCCESS** — Smoke grün, Apex-Gate grün
  (T10@500 kombinations-scope; Stopp-Regel 24914 nicht ausgelöst), Lint+README grün.
- Drift-Gate: skipped — strukturell, nicht wegen Smoke: ci.yml L351
  (`if: github.event_name != 'pull_request'`) + Workflow hat keinen push-Trigger
  (seit 16.10 per User-Wunsch entfernt; nur pull_request[master] +
  workflow_dispatch). Gate läuft nur per manuellem Dispatch (auf master).
  allowSave-Absicherung verbaut, men wird von PR-CI nicht gefahren;
  Prod-Verifikation wie bei 544 über den Release-Pfad. In Jira 24915 protokollt.

### SCRUM-549 Layout-Fix (2026-12-21, nach Test-Phase des Tester-Agent)

- **Befund bestätigt:** die Default-Layouts der drei Objekte wurden vor dem
  Anlegen der Custom-Felder erzeugt und nie aktualisiert (Tester 24918/24919;
  Repo trackete keine Layout-Dateien für die drei Objekte).
- **Discovery-Pfade (Haus-Gedächtnis, gemessen):**
  - Tooling-`Layout` hat KEIN `DeveloperName`-Feld: `Name` = Label,
    `FullName` = „<ApiName>-<LayoutLabel>". `FullName` ist nur bei Ein-Zeilen-
    Filter querybar; Semi-Join auf `ObjectDefinition` nicht supported
    („sObject type not supported"). Weg: `SELECT Name, TableEnumOrId FROM
    Layout LIMIT 2000` → clientseitig filtern → `SELECT FullName FROM Layout
    WHERE TableEnumOrId='<01B-Id>'` pro Objekt.
  - Layout-Labels sind DEUtsch und irreführend: Plan = „Sales-Regionsumplanung
    Layout", **Move = „Betroffener Kunde Layout"**, Mapping =
    „Regionsumplanung-Zuordnung Layout". FullNames:
    `SalesRegionRealignment__c-Sales-Regionsumplanung Layout`,
    `Realignment_Move__c-Betroffener Kunde Layout`,
    `Realignment_Mapping__c-Regionsumplanung-Zuordnung Layout`.
  - FlexiPage-Query: **0 Record Pages** für die drei Objekte (15 im Org, alle
    fremd) ⇒ die „Record Pages" des Testers sind die Standard-Seite, die das
    Page Layout rendelt — Layout-Fix wirkt auf Edit-Dialog UND Details-Tab.
- **Fix:** alle Custom-Felder der drei Objekte ins (Information-)Layout.
  Behavior nach Design: Nutzerfelder `Edit` (Plan: Status__c,
  Effective_Date__c; Move: Status__c, Decision__c, Deputy__c; Mapping:
  Postal_Prefixes__c, Countries__c, Target_Owner__c), Maschinen-/
  Traceability-Felder `Readonly` (Executed/Released_At/By, Previous_Owner,
  Is_Key_Account, Target_Owner[Move], Moved_At, Final_Owner, Error_Detail,
  Open_*-Zähler). Retrieve → patchen → Deploy (NoTestRun, Manifest-Version
  61.0 aus `manifest/package.xml`) → **Re-Retrieve als Org-Readback**: alle
  Felder present (4/4, 6/6, 3/3 Stichproben; Vollständigkeit vor Deploy per
  XML-Check: 9/17/8 Felder, keine Duplikate).
- **LWC-Placement (549-Zusatzbefund):** Design L221/L389 führt Placement als
  Org-Schritt beim Prod-Release („DevOps, Prod — nicht jetzt"); E2E deckt
  Preview/Retry über den echten Controller-Apex-Pfad ab. Bestätigung an den
  Tester in Jira; Placement bleibt Release-Schritt.
