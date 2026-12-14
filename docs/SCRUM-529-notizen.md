# SCRUM-529 Notizen (Architect)

- Survey: origin/master @ 6fccbc6 (2026-12-14).
- Haus-Pattern SCRUM-516 LeadScore ist die fast identische Form (Score 0–100,
  Config-Gewichtung, Rebuilder-Backfill, Read/Config-PS-Paar, Config-Trigger→
  executeBatch). Dateien: classes/LeadScoreConfig|Handler|Service|Rebuilder.cls,
  triggers/LeadScoreTrigger|LeadScoreConfigTrigger.trigger,
  permissionsets/SCRUM516_LeadScore_{Read,Config}.permissionset-meta.xml.
- 516-Belege für FLS: Config-Read läuft unter FLS des Acting Users (gemessen
  449/487/505) → loadOnce() mit loadFailed-Resilienz; Read-PS gibt Config-Read
  an alle (R1/OP-1). Score-Feld editable=false in PS, Trigger schreibt trotzdem
  (516 live).
- PS-Regeln: keine User-objectPermissions (516-Kommentar, gemessen 2026-11-29);
  Required-Felder nehmen keine fieldPermissions (505(a)); Formula-Felder nicht
  FLS-setzbar; Text-Formel ohne <length> (394).
- Config-Object-OWD ReadWrite = Haus 487/516. groupingsDown FLAT, scope=org
  source-persistabel, Report-Level-Sharing = Org-Schritt (394).
- Report-Spalten-Namen nie raten: sf api request rest
  /services/data/v62.0/analytics/reportTypes/Account (516/394-Lehre).
- Sprint-Feld über jira_get_issue (fields=...sprint) nicht zurückgegeben →
  PO gefragt.
- Worktree: /home/fino/.hermes/profiles/architect-agent/cache/scratch/wt-529,
  Branch feature/SCRUM-529-account-data-quality von origin/master.

# SCRUM-529 Notizen (Developer)

## Stand
- 2026-12-14: Ticket Assignee developer-agent, Status "In Bearbeitung" (zurückgelesen).
  Eigener Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-529 auf
  feature/SCRUM-529-account-data-quality (7b6c79e = Design-Doc, remote).
  Shared Checkout liegt auf SCRUM-424 mit fremden Änderungen — nicht dort arbeiten.

## Design-Kern (docs/SCRUM-529-design.md, voll gelesen)
- Config Data_Quality_Config__c: ReadWrite, 5 Number(3,0) Punkte_Branche/Website/
  Telefon/Adresse/Kontakt__c, Default 20, required=false, KEIN Seed (Service
  fällt auf Defaults zurück), genau ein Record "Standard", Service liest LIMIT 1.
- Account: Data_Quality_Score__c Number(3,0) Default 0; Data_Quality_Luecken__c
  Text(255) deutsche Labels kommagetrennt, leer wenn vollständig;
  Data_Quality_Anzeige__c Text-Formel IF(Score<50,"UNVOELLLSTAENDIG","") ohne length.
- Score = round(100 * Σ(vorhandene Gewichte)/Σ(alle Gewichte)); Schwelle 50 fest.
- Trigger: AccountDataQualityTrigger (Account a-i/u; Industry, Website, Phone,
  Street, City, PostalCode, Country old-vs-new), ContactDataQualityTrigger
  (Contact a-i/u/d; Email geändert ODER AccountId geändert old+new; delete→old.AccountId),
  DataQualityConfigTrigger (a-i/u → Cache invalidate + executeBatch(Rebuilder,200) in try/catch).
- Klassen: AccountDataQualityService (einzige Definition, without sharing,
  loadOnce-Cache, Aggregate Contact WHERE Email!=null GROUP BY AccountId in
  200er-Chunks, DML nur bei echter Änderung, Savepoint-Wrapper Haus 476,
  fresh sObjects Haus 459), AccountDataQualityHandler (try/catch niedrigst),
  AccountDataQualityRebuilder (Batchable+Stateful, QueryLocator GESAMTER
  Account-Bestand, 200er-Chunks, startRebuild()-Helper).
  ⚠️ QueryLocator SELECT muss ALLE gelesenen Felder enthalten (516-Lehre).
- Layouts: Account-Account Layout + Account-Account (Sales) Layout.
  Tab Data_Quality_Config__c (CustomTab, sichtbar nur via Config-PS tabSettings).
- Report Kunden_Datenqualitaet → reports/Sales/: reportType Account, scope org,
  Filter Score lessThan 50, groupingsDown Owner (FLAT), Sort Score Asc,
  Spalten Owner/Score/Lücken. ⚠️ API-Namen via Analytics-API verifizieren.
- PS-Paar: SCRUM529_AccountDataQuality_Read (Account-Score+Luecken read/edit=false;
  Config objectPermissions allowRead nur; 5 Gewicht-Felder read/edit=false;
  classAccesses Service/Handler/Rebuilder; keine User-objectPermissions;
  Formula-Feld KEIN Eintrag) + SCRUM529_AccountDataQuality_Config
  (Config allowRead/Create/Edit, kein Delete; 5 Felder editable+readable;
  tabSettings Visible; classAccesses Rebuilder/Service).
- Deploy-Reihenfolge (516-Haus): Phase1 CustomField+CustomObject, Phase2
  Layout+Tab, Phase3 Apex+PS (NoTestRun, dann sf apex run test separat).
- Zuweisung Read-PS: CLI-User + menschlicher Test-Account; Readback PSA in
  Handoff. Backfill Test-Org: Rebuilder anonymous, Readback
  COUNT WHERE Data_Quality_Score__c=null → 0.

## Befehle/Umgebung
- Org-Alias: `sf org list` prüfen (Test-Org).
- 516-Testklassen im Repo: SCRUM516LeadScoreTest.cls, SCRUM516LeadScoreFlsTest.cls (Form-Vorlage).

## To-dos
- [x] Test-Form-Vorlage lesen (SCRUM516LeadScoreTest / FlsTest)
- [x] Text-Formel-Beispiel ohne <length> (Satisfaction_Arger__c = Haus-Beleg)
- [x] Report-Typ-Spalten via Analytics-API verifiziert: reportType MUSS
      AccountList sein ("Account" ist kein gueltiger reportType — BAD_REQUEST);
      detailColumnInfo/USERS.NAME + ACCOUNT.NAME gueltig; Custom-Feldspalten
      im Format Account.<ApiName> (453-Beweis, deployt).
- [x] Implementieren: Object+8 Felder, 3 Trigger, 3 Klassen, 2 Testklassen,
      Layouts, Tab, 2 PS, Report, 3 Manifeste
- [ ] Tests laufen (Hintergrund-Run proc_03d672b43e4b)
- [ ] PS zuweisen (Read-PS an CLI-User + Test-Account), PSA-Readback
- [ ] Backfill Rebuilder Test-Org + Readback Score!=null
- [ ] Push + PR + Jira-Handoff (comment, assign, column, ping)

## Deploy-Log Test-Org (2026-12-14)
- Phase 1 (Felder+Object): Dry-Run OK, deploy OK.
- Phase 2 (Layouts/Tab/Report): FEHLER 1: Report <scope>org</scope> abgelehnt
  ("not one of the picklist choices") → <scope>organization</scope> (14 Haus-
  Reports nutzen das). FEHLER 2: Manifest-Member "Account-Account (Sales)
  Layout" nicht gefunden → URL-kodiert "Account-Account %28Sales%29 Layout"
  (Haus-Manifeste 359/365/367 nutzen %28/%29). Danach: Succeeded (5 Komponenten).
- Phase 3 (Apex+PS): Dry-Run FEHLGRÜN mit 4 Fehlerklassen, alle gefixt:
  1. Account hat KEIN Street/City/PostalCode/Country — Rechnungsadresse ist
     BillingStreet/BillingCity/BillingPostalCode/BillingCountry
     ("No such column 'Street' on entity 'Account'"). Design §3 nannte die
     Contact-Feldnamen; auf Account sind es die Billing*-Felder.
  2. Apex hat KEIN List.sublist(start,end) und KEINEN %-Modulo-Operator
     ("Found punctuation symbol '%' that isn't valid") → manueller Chunk-Loop
     + Math.mod(a,b) (Haus-Beleg CaseReminderService).
  3. Rundung: Decimal.ROUND_HALF_UP existiert nicht →
     System.RoundingMode.HALF_UP.
  4. PS-Description "data value too large" → Read-PS-Beschreibung auf 180
     Zeichen gekuerzt (Config-PS 226, beide <=255).
  Auch: Test-PS-Ansatz verworfen — es gibt KEIN Haus-Muster fuer
  DML-erstellte PermissionSets (Repo-Grep: leer); loadFailed-Test laeuft
  ohne PS (Standard User hat Account-CRUD per Profil, fehlt nur Config-Zugriff).
  Danach Dry-Run: Succeeded. Echt-Deploy Phase 3: Succeeded.
- Test-Run: `sf apex run test --tests SCRUM529AccountDataQualityTest
  --tests SCRUM529AccountDataQualityFlsTest` (ein --tests pro Klasse,
  CLI-2.150.6-Regel).

## Wichtige Befehle
- Deploy: sf project deploy start --manifest <file> --target-org Test-Org
  --test-level NoTestRun (validate-Command akzeptiert kein NoTestRun;
  deploy start --dry-run --test-level NoTestRun = der Dry-Run-Pfad hier).
- Org: Test-Org (devops-agent@cline.test, trailblaze-Instanz). Prod-Org
  existiert als Alias — NIEMALS deployen.
- Destructive (Komponente aus Org löschen): sf project deploy start
  --manifest <leere package.xml, nur <version>> --pre-destructive-changes
  destructiveChanges.xml --test-level NoTestRun. --pre-destructive-changes
  OHNE --manifest wird abgelehnt ("All of the following must be provided").

## Verifikation & gemessene Befunde Test-Org (2026-12-14, Developer)
- **Backfill**: recomputeAll() sync stirbt bei 51 Enqueues ("Too many
  queueable jobs added to the queue: 51" — interaktiv ~50/Tx). Chunked
  anonym 40 Accounts/Tx × 9 Läufe → ALLE 333 Accounts gescort, Readback
  COUNT(score=null)=0. Verteilung: <50: 321, 50–79: 1, 80–99: 8, 100: 3.
- **SCRUM-497-Konflikt (wichtig für Architect)**: CustomerDuplicateGuard
  enqueued PRO-account einen CustomerDuplicateReport-Queueable, wenn die
  Account-Name-ähnliche Paare hat (Test-Org-Dichte ~30 %). Limits gemessen:
  Batch-/Queueable-Kontext = höchstens 1 zusätzlicher Enqueue/Tx (2. →
  LimitException ": 2"), interaktiv ~50. FOLGE: DataQualityConfigTrigger →
  executeBatch(Rebuilder, 200) stirbt in diesem Org, sobald ein Chunk
  ≥2 Paar-Accounts enthält (in ORG-Batch UND Test-Batch gemessen).
  Go-live-Backfill ist NICHT betroffen (chunked interaktiv). Options:
  Bug bei 497 (Guard soll bei Nicht-Identitäts-Updates nicht enqueuen)
  oder Rebuild-Redesign; Batch-Größe 1 überlebt, skaliert aber nicht.
- **System.runAs verbraucht EINE DML-Statement-Zählung** (leer Block = +1,
  gemessen m5/m6). Absolute Limits-Assertions um trigger-getriebene Updates
  herum sind ungültig (Name-only-Update in runAs liest legit 2 DML + 2
  Queries — Guard-Referenzqueries + Phantom). Damping-Gate stattdessen per
  DIREKTEM Handler-Call beweisen (0 DML / 0 Queries, gemessen).
- **'' → null**: leere Strings in Text-Feldern (und Formel-''-Ergebnisse)
  kommen als null zurück. Assertions: String.isBlank, nie assertEquals('').
- **Test-Fixtures nicht ähnlich benennen**: 'TEST-529-RB1/2/3' paarten beim
  497-Guard → Queueable-Limit tötete den Batch-Test. Use unrelated names
  (Aldenheim Metall / Bergisch Gartenbau / Cuxhaven Logistik — grün).
- **Default-0-Felder machen '!= null'-Assertions vakuum**: bulk-Test
  strengthening auf Luecken != null (Service schreibt Luecken immer
  nicht-leer für diese Fixtures).
- **Test-Runs nicht während Bulk-Org-Aktionen starten**: der erste Run
  (12:43) lief während des Backfills (~100 Enqueues) → 9 FALSE failures;
  ruhiger Org-Zustand → nur 3 echte.
- **Formel-Feld-FLS**: Data_Quality_Anzeige__c war für den CLI-User
  unsichtbar ("No such column" in SOQL) OHNE fieldPermissions-Eintrag —
  die Notiz "Formula-Felder nicht FLS-setzbar (505a)" ist FALSCH: Haus
  520 hat einen lives Eintrag (Renewal_Due_90D__c readable=true
  editable=false). Eintrag in Read-PS ergänzt; nach Deployment+Zuweisung:
  visible=true, Readback 'UNVOELLLSTAENDIG' ✓.
- **PS-Zuweisung (PSA-Readback)**: Read-PS → 10 User (alle aktiven außer
  Chatter-Systemuser: devops-agent, meerwais.osmani, 5 System-User nach
  Haus-382-Muster, scr527.mgrb/repa1/repb1); Config-PS → 3 (devops-agent,
  meerwais, scr527.mgrb). Formelle Sales-Ops-Zuweisung = Org-Schritt für
  PO/DevOps.
- **Endergebnis**: SCRUM529AccountDataQualityTest 11/11 grün,
  SCRUM529AccountDataQualityFlsTest 5/5 grün (synchronous runs),
  fls-gate.py --org Test-Org grün. Probe-Klassen wieder entfernt
  (Org via destructive deploy + lokal gelöscht).

## To-dos (Stand nach Verifikation)
- [x] Tests laufen + grün (11/11, 5/5)
- [x] PS zuweisen (Read → 10, Config → 3), PSA-Readback + Feld-Readback
- [x] Backfill Test-Org (chunked, 333 Accounts, null-Count = 0)
- [x] fls-gate.py --org Test-Org grün
- [ ] Push + PR + Jira-Handoff (comment, assign, column, ping)

## User-Direktive 2026-12-14: Bulk ≤ 1 Job pro Transaktion — Investigation abgeschlossen
- **Root cause der 51-Job-Storms**: `CustomerDuplicateService.handleAfterUpdate`
  enqueued PRO-record einen CustomerDuplicateReport-Job (Probe v2: 3 Paar-Accounts
  → +5 Jobs über Outer- + Service-Rewrite-Invocations; recomputeAll über den
  Bestand → ": 51"). Der INSERT-Pfad batched bereits (1 Job, bulkRun-Flag).
  Batch-/Queueable-Kontext toleriert max. 1 zusätzlichen Enqueue/Tx (gemessen ": 2")
  → genau das tötete die Rebuilder-Chunks (Befund #1 im Handoff).
- **Fix (SCRUM-529, User-Direktive "collect ids and enqueue once")**:
  handleAfterUpdate sammelt alle Rows (`pendingPairs.remove` konsumiert) → EIN Job
  pro Invocation; shared Per-Transaktions-Flag `reportEnqueued` in BEIDEN Pfaden
  (Insert + Update) → ≤ 1 Job pro Tx, ordensoffen (wer zuerst Rows hat, enqueued;
  die verschachtelte Invocation — Service-Rewrite derselben Accounts — bleibt still).
  Notification-Semantik: 1 batchierte FeedItem-Meldung pro Tx statt pro Record
  (Insert-Pfad hatte bulkRun-Semantik schon immer).
- **Probe v3 (gemessen, Klassen danach gelöscht)**: M1 Insert 3 paired → +1;
  M2 Update mit Paaren + Service-Write → +1 (ins +0); M3 Contact im selben Tx → +0.
- **Counter-Semantik (gemessen)**: `Limits.getQueueableJobs()` zählt
  `System.enqueueJob` (+1 Control), zählt `Database.executeBatch` NICHT (+0 bei
  Config-Insert); `runAs` erzeugt KEINE Phantom-Queueables (+0 leerer Block).
- **Neuer Test**: `bulk_200_maxOneJobPerTransaction` in
  SCRUM529AccountDataQualityTest — Worst-Case-Fixtures: 40 Cluster × 5 Accounts
  mit geteilter Website (websiteRuleHit in jedem Cluster, keine über Cluster),
  5 Phasen (Account-Insert, Account-Update, Contact-Insert, Contact-Update
  irrelevant, Contact-Delete): ≤ 1 Job pro Phase, Tx-Gesamt ≤ 1, P4 (LastName
  nur) == 0; nicht-vakuum: Luecken-Count 200 nach P2 + Endstand Score 40 nach P5.
- **Blast radius**: Guard-Änderung betrifft CustomerDuplicateService (497/523-Code).
  Keine 497/523-Testklasse assertiert Jobs/FeedItems (grep; Job-Body skipped in
  Tests via CustomerDuplicateReport:48). Asynch-Run 707WU00001aRxEv über
  SCRUM529AccountDataQualityTest, ...FlsTest, SCRUM497DuplicatePairTest,
  SCRUM497GuardImportTest, SCRUM523DuplicateGuardPerfTest, SCRUM497ReportTest.
- **Run-Ergebnis 707WU00001aRxEv: 36/36 Passed, 100 %,** outcome Passed —
  inkl. neuem bulk_200_maxOneJobPerTransaction (Pass) und aller vier
  497/523-Blast-Radius-Klassen.
- **Org-Weiterleitung (Rebuilder-Batch mit Gewichtswechsel) BLOCKIERT**:
  Config-Insert scheiterte an `STORAGE_LIMIT_EXCEEDED` (Test-Org-Speicher voll;
  Rollback sauber, 0 Config-Zeilen). Die AsyncApexJob-Zeilen "Completed err: 2"
  vom 12:44 sind ALTE Jobs des prä-Fix rebuilder-Tests, nicht neu. Nachweis
  steht damit im Test-Kontext (Probe v3 + 200er-Bulk-Test, grün).
  **Befund für DevOps/User**: Test-Org-Storage erreicht — weitere Daten-Inserts
  (FeedItems der Storm-Jobs? Test-Daten?) schlägen fehl; vor einem künftigen
  Org-Level-Rebuild-Lauf Storage prüfen/räumen.

## Apex-Gate-coverage: Cross-Ticket-Klasse SCRUM497 (2026-12-14, CI run 49302287413)
- **Befund**: `scripts/apex-gate.sh` Stage 1 (check-only validate des Branch-
  Delta, RunSpecifiedTests) verlangt ≥75 % Coverage auf JEDER geänderten Apex-
  Klasse aus den gewählten Tests. Gewählt wird per Workflow-Scope: Tickets aus
  BRANCHNAME + GEÄNDERTEN PFADEN (Union), dann `^(tickets)[A-Za-z0-9_]*Test.cls`.
  `CustomerDuplicateService.cls` (497-Code, von mir geändert) trägt keine
  Ticketnummer im Pfad → Scope blieb {529} → Coverage 54,9 % < 75 % → Gate rot,
  obwohl Stage 2 (in sync) und Stage 3 (run) grün waren.
- **Fix (legitim, nicht CI-Gaming)**: neuer Test `SCRUM497GuardBulkJobTest.cls`
  pinnt die neue Guard-Vertrag (“≤ 1 Job pro Tx bei Massenvorgang”) DIRECT in
  der 497-Suite — der Workflow“s eigene Pfad-Attribution (“changed paths cannot
  lie”) zieht damit 497 in den Scope, und die 497-Suite deckt ihre Klasse.
  Zwei Methoden: (1) `clusteredFixtures_actuallyPair_withinBatch` — Nicht-
  Vakuität: `pairsWithinBatch` (@TestVisible) muss > 0 Paare finden, sonst
  würden die Job-Assertions mit 0 erkannten Paaren trivial bestehen;
  (2) `bulkInsertAndUpdate_200PairedAccounts_maxOneJobPerTransaction` —
  p1/p2 ≤ 1 + (p1+p2) ≥ 1 + 200 aktualisiert.
- **Prod-Duplicate-Rule**: Prod hat eine AKTIVE Standard-Account-Duplicate-
  Rule (Alert on insert) — gehäufte Fixtures werfen dort DUPLICATES_DETECTED;
  daher `Database.insert/update` mit `DuplicateRuleHeader.allowSave=true`
  (Haus-Pattern, wie SCRUM497GuardImportTest).
- **Pre-Validation**: Run 707WU00001aS2wD über den VOLLSTÄNDIGEN künftigen CI-
  Scope (alle 8× SCRUM497*Test inkl. neu, 2× SCRUM529*Test) — Ergebnis in
  Notizen nachtrag, bevor gepusht wird.
  **ERGEBNIS: 55/55 Passed, 100 %** — inkl. SCRUM497GuardBulkJobTest
  (Pairing-Nicht-Vakuität bestätigt: pairsWithinBatch > 0; Job-Deltas ≤ 1).
- **Diagnostik (Prod-Validate-Fails)**: Service+Handler zeichnen jetzt den
  verschluckten Fehler auf (public statics im Haus-Stil: computeInvocations/
  writeAttempts/writeFailures/lastWriteFailure; handlerInvocations/
  lastHandlerFailure) + Test-Methode
  `diagnostic_serviceWritePath_visibleWhereScoresStayZero` (besteht still,
  wo der Service schreibt; scheitert mit captured state, wo nicht).
  **Falle gemessen (run 707WU00001aS12r, NPE Zeile 588)**: Apex
  `String.valueOf(null)` gibt NULL zurück (anders als Java!) — Assert-Message
  wird auch bei BESTEHENDEM Assert ausgewertet → `.left()` auf null → NPE.
  Fix: explizite Null-Checks. Danach run 707WU00001aRi8k: **13/13 Passed**.
- **Prod-Validate-Analyse**: 516-Test (gleiche Form) bestand dieselbe
  Validierung → nicht das Read-PS/editable=false-Design. Hypothesen, die die
  Diagnostik in Prod unterscheiden wird: Prod-eigene Account-Automation
  verweigert das Service-Update (wErr), Trigger feuert nie (hInv=0), Handler
  fing etwas (hErr), Config-Query tot (loadFailed).
- **Commits**: 46f37cc (Guard-Fix + 529-Bulk-Test), 86bd0a1 (Coverage-Fix +
  Diagnostik + Manifest). CI-Run 49306238473 (head 86bd0a1) — Smoke muss
  grün werden (Coverage über 497-Scope), Drift-Gate ~35 min; bei erneuten
  529-Fails in Prod benennt die Diag-Message die Ursache im Gate-Log.
- **529-Prod-Validate-Fails (run 49295175376)**: 10 Methoden von
  SCRUM529AccountDataQualityTest schlugen in der Prod-Validierung fehl
  (Service schrieb nichts: Score „Actual: 0" = Default, Luecken null).
  Keine Component-Drift-Fehler — Metadaten validieren in Prod; nur die Test-
  phase lieferte diese Asserts. Ursache unbekannt (Prod nicht ansteuerbar);
  Hypothesen: Prod-eigene Account-Automation/Validation-Rule blockiert das
  Service-Update im Trigger-Kontext, od. User-Mode-FLS (Haus 449: Event-
  Handler laufen in USER_MODE, editable=false-Felder nicht schreibbar).
  Der neue Run 49302287413 (Drift Gate lief) bzw. der Folgerun nach dem
  Coverage-Fix geben neue Daten.

## Prod-Validate-Root cause: GELÖST + Behandlung (2026-12-14 Nachmittag, run 49306238473, head 86bd0a1)
- **Diagnostik hat geliefert** (Drift-Gate-Log): `diag hErr=none | wErr=none |
  hInv=1 inv=1 att=0 wf=0 loadFailed=true: Expected: 20, Actual: 0` — Trigger
  feuerte 1×, Service wurde 1× aufgerufen, **kein Write versucht**, keine
  Exception. Ursache = `loadFailed=true`.
- **Kette**: `AccountDataQualityService.loadOnce()` → `configFieldsInvisible()`
  (User-Mode-Describe auf `Data_Quality_Config__c.Punkte_Branche__c` /
  `Punkte_Kontakt__c`) → für den Prod-Validate-Runner haben diese **neuen**
  Felder keine FLS: Check-only-Staging grantet Profile-FLS nicht, und die
  SCRUM529-PS ist vor Release nicht zugewiesen → `loadFailed=true` →
  `computeForAccounts` schreibt nichts → 12 Tests scheitern an
  Score/Gaps-Asserts (alle mit „Actual: 0"/„Actual: null").
- **Warum 516 grün ist**: identische Form (`LeadScoreConfig.configFieldsInvisible`),
  aber `Lead_Score_Config__c` existiert in Prod längst (released → FLS dort
  vergeben). 529 ist vor eigenem Release brandneu in Prod.
- **Verhalten ist Design (ADR-8, Haus 516)**: 516 testet die Skip-Pfad-Form
  explizit (`t4_loadFailed_userWithoutReadPs_saveSucceeds_noScore`, Zeile 631).
  Service/ADR wurden daher NICHT einseitig geändert.
- **Gate-Classifier** (ci.yml ~Zeile 557 `ursache()`): nur Meldungen mit
  „No such column"/„fields being inaccessible" zählen als NEUES_FELD
  (Warnung, „expected before release"); nackte Asserts = „other" → rot.
  Meine Fehler sind Value-Asserts (Service schluckt FLS) → „other".
- **Behandlung = Haus-Mechanismus** `ci/prod-known-test-failures.txt`:
  12 Einträge `SCRUM529AccountDataQualityTest.<methode>  SCRUM-529  <reason>`.
  Präzedenz: SCRUM-424 ac7 (Eintrag vor Release, entfernt in 93173f9 nach
  Release „passes in Prod-Org since release"), SCRUM-410→SCRUM-518. Dateikopf
  sagt „in its own PR" — hier im Feature-PR, weil die Einträge ausschließlich
  diesen Ticket-Test betreffen; Architect reviewt (Reject möglich).
- **DevOps-Aktion für den Release**: Nach dem Prod-Release die SCRUM529-PS
  dem CI-Prod-Validate-User zuweisen, sonst bleiben die Einträge auch nach
  Release rot (Warnung) und sind nicht entfernbar; dann meldet das Gate
  „passes again" → Zeilen löschen (424-Muster).
- **gleicher Run**: `loadFailed_userWithoutConfigRead_saveSurvives_noScoreWritten`
  = **Pass** in Prod-Validierung (Test des Skip-Pfads, umgebungsunabhängig);
  `SCRUM497TesterRulesTest.ac5_ac7` CPU-Fail war **nur Test-Org** (Contention
  durch überlappende Runs; isoliert 7/7; in Prod-Validierung bestanden).
  — **KORREKTUR 2026-12-14 (User): keine reine Contention.** Der Burn ist real
  und am Limit: isoliert SYNCHRON reproduziert = Fail, 15 499 ms (> 10-s-Limit).
  Der frühere isolierte asynchrone 7/7-Lauf hat den Burn nicht widerlegt
  (anderer Lauf-Typ/Kandidatenzustand). Fix siehe unten.

## CPU-Regression ac5_ac7 — Ursache, Messung, Fix (2026-12-14, User-Anweisung)

- User: Smoke rot erneut auf `6790ce0` (`Apex CPU time limit exceeded` in
  `SCRUM497TesterRulesTest.ac5_ac7_bulkSaveOfTwentyFive`), zweiter Lauf in Folge
  → als Regression behandelt, nicht als Flake. Bestätigt durch Messung.
- Messung (Probe `SCRUM529CpuProbeTest`, Test-Org, synchron, identische Daten):
  - p1 volle ac5_ac7-Replik (25 Accounts, Stadt `Bulkcity`, 15 Near-Dup-Paare):
    **14 706 ms** → LimitException.
  - p4 gleich groß, eindeutige Namen + Städte (kein Pairing): **243 ms** →
    Burn sitzt im PAIRING-Pfad, nicht in Trigger/Service/529-Scoring.
  - p2 Guard-Engine gegen aktuelle Org-Kandidaten: 24 ms (CAND=0).
  - p5 529-Service-Compute auf 25 Sätzen: 5 ms.
  - Pre-Fix-Service (`4557c8a`) deployed: p1 ebenfalls LimitException → die
    Enqueue-Änderung ist NICHT die Ursache; Ursache = vorbestehender
    Levenshtein-DP über `List<Integer>`-Zeilen für gleiches-Stadt-Paare
    (O(n·m) pro Paar + Boxen/clear()/add() pro Zelle).
- **Fix `CustomerDuplicateService.editDistance`**: gemeinsames Präfix/Suffix
  trimmen (exakte Levenshtein-Invarianz — identische Distanzen, nur kleinere
  DP) + `Integer[]` statt `List<Integer>` (kein Boxing pro Zelle).
  p1: 14 706 → **1 345 ms**; ac5_ac7: 15 499 (Fail) → **1 897 ms (Pass)**;
  SCRUM497TesterRulesTest **7/7** (Umlaut-/RuleC-Semantik erhalten);
  Blast-Radius-Suite (10 Klassen, asynchron, `707WU00001aSK0q`) **43/43**
  inkl. 523-Alt-Neu-Identität und 497-Guard-Bulk-Job-Vertrag.
- **521-Pattern-Rework (User-Anweisung)**: `SCRUM529AccountDataQualityTest`
  macht JEDE Business-DML in `runAs(dataUser())` — Temp-User (Standard-Profil)
  mit BEIDEN SCRUM529-PS, zugewiesen per Setup-DML in System-Kontext. Der
  runAs-Subject wird VOR dem Block ausgewertet → die User/PSA-Inserts laufen
  nie in einem runAs (MixedDML-sicher). Prod-Validierungs-Runner hält KEINE
  PS → `configFieldsInvisible` → loadFailed → Score 0; dataUser macht die
  Config lesbar, wo die PS-Metadaten existieren (Test-Org: deployed;
  Prod-Validierung: staged). **13/13 grün** (Test-Org, synchron).
  Rebauer-`executeBatch`/`recomputeAll()` in runAs(dataUser()) gewrappt
  (Batch-Kontext wird beim START captured); Damping-Gate-Messung INS den
  runAs-Block gezogen (runAs verbraucht einen DML-Statement-Count).
- `ci/prod-known-test-failures.txt`: **alle 12 SCRUM529-Einträge entfernt**
  (User-Entscheidung) — mit dem Rework bestehen die Tests in der Prod-
  Validierung ohne Allowlist.
- Probe-Klasse `SCRUM529CpuProbeTest` nach Messung entfernt (Repo gelöscht +
  Org via destructive deploy) — Messwerte stehen in diesem Abschnitt.

## Tester-Verifikation (2026-12-14, tester-agent)

Gemessene Fakten (Test-Org = Alias `devops-agent@cline.test`, 2026-12-14):

- SOQL: 333 Accounts gesamt; `Data_Quality_Score__c = null` → **0** (AC6-Backfill bestätigt); `Score < 50` → **321**.
- Report `Kunden_Datenqualitaet` Id `00OWU00000SDBGr2AP`. Metadata: scope organization, Filter lessThan 50, Gruppierung USERS.NAME flat, Sort Score Asc, showGrandTotal, **timeFrameFilter DUE_DATE/INTERVAL_CUSTOM** — Architect-Pflicht (a): Report-Zeilenzahl gegen SOQL-Zähler 321 abgleichen, beide Zahlen nennen.
- PSA-Readback: Read-PS `0PSWU00000YmRYc4AN` → **10 User**; Config-PS `0PSWU00000YmRYb4AN` → **3 User** — deckungsgleich mit Handover 24603 (Deploy≠Assign erneut verifiziert).
- Fixtures: LOW = `001WU0000242xNSYAY` ("Sample Account for Entitlements", Score 0, Lücken "Branche, Website, Telefon, Rechnungsadresse, Kontakt", Anzeige "UNVOELLLSTAENDIG"); FULL = `001WU0000242xNHYAY` (Burlington Textiles Corp of America, Score 100, kein Marker).
- Feld-Labels: "Data Quality Score", "Data Quality Lücken", "Datenqualität unvollständig?"; Layout-Sektion "Datenqualität" (Account-Account Layout, Zeile 323).
- Der Branch trägt KEINE 529-E2E-Spec → neu angelegt: `tests/e2e/SCRUM-529-datenqualitaet.spec.ts`.
- Apex-Verifikation: `SCRUM529AccountDataQualityTest` + `SCRUM529AccountDataQualityFlsTest` per RunSpecifiedTests selbst erneut gefahren (Ergebnis unten im Jira-Kommentar).

Probe-Befunde (2026-12-14, Einmal-Skripte in scratch/):

- **Lightning Record Page**: Account hat KEINE eigene FlexiPage — die Details-Tab
  rendert die Classic-Layout-Sektion (Haus 4b). Per `page.ariaSnapshot()` sichtbar:
  `heading "Datenqualität" [level=3]`, listitem `Datenqualität unvollständig? UNVOELLLSTAENDIG`,
  text `Data Quality Score 0`, text `Data Quality Lücken Branche, Website, Telefon,
  Rechnungsadresse, Kontakt` (Fixture LOW). Fixture FULL: `Data Quality Score 100`,
  listitem ohne Marker-Wert.
- **Classic-UI nicht separat prüfbar**: Die Org leitet `${my.salesforce.com}/<AccountId>`
  per Redirect auf `/lightning/r/Account/.../view` — es gibt keinen separaten
  Classic-Renderer in dieser Org. "Beide UIs" heißt damit: Classic-Layout-Metadaten
  (Repo + Org, deployt) und Lightning-Rendering (empirisch verifiziert). Fuer Prod
  bleibt der Architekt-Org-Schritt (eigene Lightning-Record-Page dort Sektion
  nachpflegen) ein Uebergabe-Punkt an DevOps.
- **Report**: Frame-URL `.../reports/lightningReportApp.app`; lazy Grid rendert
  zuerst nur Caption-Zeile, aber die Total-Zeile steht frueh: Frame-Text enthaelt
  `Total Records 321` — identisch zum SOQL-Zaehler Score<50 (321). Caption:
  `Account Owner ... Sorted by Account Owner, A-to-Z Ascending USERS.NAME`.
  timeFrameFilter blendet nichts aus (Pflicht (a) erfuellt: Report 321 = SOQL 321).
- E2E-Spec: `tests/e2e/SCRUM-529-datenqualitaet.spec.ts`, Commits 5b79d39 (Skelett)
  und 8b61c76 (Assertionen aus Probe). Smoke 2/2 gruen vorab.