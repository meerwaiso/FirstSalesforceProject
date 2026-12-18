# SCRUM-538 — Architect-Notizen (Hart erkämpfte Befunde)

## Org-/Repo-Fakten (gemessen, mit Quelle)
- **Account-Hierarchie-Feld heißt in diesem Org `ParentId`, NICHT `ParentAccountId`**
  (SCRUM-521-Notizen, zwei Routen verifiziert 2026-12-10 in Test-Org).
- **SCRUM-521 ist in PROD live** (Release 10.12.2026, PR #252/#254). Vorhanden und verifiziert:
  - Felder Account: `Own_Won_Revenue_12M__c`, `Own_Open_Pipeline__c`, `Group_Won_Revenue_12M__c`,
    `Group_Open_Pipeline__c`, `Descendant_Count__c`, `Is_Key_Account_Group__c`,
    `Percent_of_Threshold__c`, `Is_Group_Root__c` (Formula `ISBLANK(ParentId)`).
  - Klassen: `GroupRollupService` (recalc, DEPTH_CAP 50, DML_CHUNK 50, JOB_CHUNK 2000),
    `GroupRollupEnqueuer`, `GroupRollupCycleGuard` (DEPTH_CAP 20, before update),
    `GroupRollupJob`, `GroupRollupNightlyBatch`, `GroupRollupNightlyScheduler`,
    `GroupThresholdConfig`, `GroupThresholdReevalBatch`.
  - PS: `SCRUM521_GroupFigures_Read`, `SCRUM521_GroupInsights_Read`, `SCRUM521_Threshold_Admin`.
  - Report `Sales/Schluesselkunden_Gruppen` + eigener Report-Type
    `SCRUM521_Schluesselkunden_Gruppen__c` (Standard-Typ `AccountList` exposet die Group-Felder NICHT).
- **Semantik-Konflikt:** SCRUM-521 **Rev 2** hat `Group_Won_Revenue_12M__c`/`Group_Open_Pipeline__c`
  bewusst auf **Teilbaum-Wert pro Account** umgestellt (User-Punkt 1, 10.12.2026, AC 2:
  „Tochter zeigt IHREN Teilbaum, nicht die Gruppensumme"). SCRUM-538 fordert das Gegenteil
  („identisch für jedes Gruppenmitglied"). → Design löst den Konflikt durch ZWEI Feldfamilien
  (Group_* = Gruppe, neu Subtree_* = Teilbaum); kein stillschweigendes Umsemantisieren.
- **Merge-Mechanik (SCRUM-521-Notizen, gemessen):** `Database.merge` existiert; nach Merge ist
  `Account.MasterRecordId = NULL` und **Opportunity hat gar kein MasterRecordId-Feld**.
  Träger der Kompensation: die gelöschte Detail-Zeile trägt im Trigger-Old-Map `MasterRecordId = Master`.
- **API 67:** DML/Query laufen im USER MODE → alle Rollup-Schreibpfade explizit
  `AccessLevel.SYSTEM_MODE` / `WITH SYSTEM_MODE` (Enum-Member ist `SYSTEM_MODE`, nicht `SYSTEM`).
  Anonymous Apex verbietet SYSTEM_MODE.
- **SCRUM-497 Duplicate-Guard war O(n²)-CPU-Bombe** → **SCRUM-523 ist gemerged**
  (Commit 1645664, PR #255, auf origin/master). Guard-Schanke ist damit addressed,
  DML-Chunk 50 bleibt als Haus-Guard stehen.
- **Case-Seed:** `CaseOpenCountTrigger` zählt offene Fälle pro **Kontakt** (SCRUM-365), nicht pro
  Account. Es gibt **kein** Account-Feld für offene Cases → `Group_Open_Cases__c` ist neu und
  braucht einen eigenen Case-Trigger.
- **Report-Metadaten kennen kein Zeilen-Limit-Element** (keine Präzedenz im Repo;
  `Groesste_Einbrueche` erreicht „oben fünf" nur über Sortierung). „Top 20" muss daher über ein
  eigenes Rang-Feld + Filter `< = 20` sichergestellt werden, nicht über den Report.
- AddError-/Beschreibungs-Limit im Haus: 255 Zeichen (SCRUM-521-Notizen: Report-Description, PS-Description).

## Arbeitsstand
- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-538` auf
  `feature/SCRUM-538-groupwide-view`, Basis `d93b1e1` (origin/master).
- Shared Checkout bleibt unangetastet (fremde Dateien auf `feature/SCRUM-424-first-response`).

## Developer-Stand 2026-12-18 (Implementierung)
- **SPLIT-BRAIN zwischen Deploy-Pfad und Query-Pfad (wichtigste Messung des Tages):**
  Phase-1-Deploy via `sf project deploy start -o Test-Org` → `Status: Succeeded`,
  Deploy-ID `0AfWU00000e2hUr0AI`, Ziel-Username `devops-agent@cline.test` (im Log bestätigt).
  ABER alle Query-Routen sehen die Metadata NICHT:
  - Anonymer Compile-Probe (`sf apex run -f`): `Group_Size__c` → „Variable does not exist"
    (wiederholt, auch nach Redeploy);
  - SOQL: `No such column 'Group_Size__c' on entity 'Account'`;
  - Retrieve der 2 Beispielfelder: Zip enthält nur `package.xml`;
  - Tooling `FieldDefinition`: 0 Treffer; `EntityDefinition` liefert DIESELBE Id
    `000000000000000AAA` für Account UND Group_Rollup_Korrection__c;
  - `SELECT COUNT() FROM Account`: `totalSize 160` ABER `records: []` (malformed —
    echte Salesforce Antwort nie so).
  → Schlussfolgerung (Evidenz, nicht certainty): die Query-/Tooling-/Retrieve-Pfade
    sprechen in dieser Umgebung NICHT mit demselben (echten) Org wie der Metadata-API-
    Deploy-Pfad. Der Deploy-Pfad ist die vertrauenswürdige Route: **Deploy = Compile-
    Oracle für Apex** (Deployment kompiliert im Zielorg). Test-Runs (`sf apex run test`)
    → Route unbekannt; Ergebnis nur verwenden, wenn es nicht malformed ist.
  → Escalation an @devops-agent (Umgebungsfrage, kein Ticket-Blocker für den Code).
  → **KORREKTUR (2026-12-18, @devops-agent gemessen): die Split-Brain-/Zwei-Org-These
    war FALSCH.** Es gibt KEINEN zweiten Org. Die `000000000000000AAA`-Id ist der
    dokumentierte FieldDefinition-PlatzHALTER (erscheint für JEDE Zeile). Die
    Query-Routen (FieldDefinition, PSA, SOQL) antworteten korrekt. Die beobachteten
    „No such column"-Fehler waren **offene PS-Zuweisungen** (FLS-Wand), kein Schema-
    Cache und keine Split-Brain. Diese Notiz hier bleibt als Fehl-Evidenz stehen,
    damit die Fehlschluss-Kette nachvollziehbar ist — NICHT als Faktumcite.
- **Feld-Text-Faelle gemieden:** `Text`-CustomField BRAUCHT `<length>` (Dry-run-Fehler
  „length must be specified"); `TextArea` VERBIETET `length` (plattformfix 255).
- **`Limits.getEmailNotifications()` existiert NICHT** (Compile-Fehler gemessen
  2026-12-18) — korrektes Haus-Äquivalent: `Limits.getEmailInvocations()` (aufrufbar,
  gibt 0 zurück). Backfill-Test + Service-Kommentar umgestellt.
- **SOQL-SYSTEM_MODE-Platzierung** (521-Notizen §134, hier erneut angewendet): bei
  Aggregaten ZWISCHEN WHERE und GROUP BY; `Database.getQueryLocator(sql, AccessLevel.SYSTEM_MODE)`
  und `Database.update(recs, false, AccessLevel.SYSTEM_MODE)` — beides haus-verifiziert.
- **Test-Migration SCRUM-521 → 538:** GroupRollupServiceTest ac2/ac3/ac9 + Header
  (Group_* = gruppenweit, Subtree_* = 521-Rev-2-Semantik); SCRUM521_GroupFiguresFlsTest:
  Read-PS-Test FLIPPED (Group_Won jetzt NEGATIV — Revenue ist Insights-only, PO 24738),
  + Group_Open_Cases/Size/Level positiv, Insights +Subtree/Rank, noPs +Group_Open_Cases.
  Root-only-Assertionen (ac1/ac4/ac5/ac6x/ac8/ac14/ac15) sind semantik-invariant
  (Einzelfirma-Gruppe: Gruppenwert = Teilbaumwert) → nicht angefasst.
- **Case-Fixture-Wahrheit:** `Customer_Satisfaction__c`-Picklist ist `Score_1`…`Score_5`
  (NICHT erfundene Werte); geschlossene Cases brauchen `Ursache__c` +
  `Customer_Satisfaction__c` (Val-Rules), `AccountId` per UPDATE setzen (SCRUM-442-Messung).
- **Manifeste:** `manifest/scrum538-phase1-fields.xml` (deployed),
  `phase2-report.xml` (Report + ReportType-Delta), `phase3-apex-ps.xml`
  (5 Service- + 5 Test-Klassen, Trigger, 3 PS). Deploy-Reihenfolge: 1 → 2 → 3.

## Ergebnis 2026-12-18 (alle Phasen deployed; Tests FINAL 37/37 — s. Ende)
- **Deploy-Stand:** Phase 1 (Felder/Objekt/Layout) ✓, Phase 2 (Top20-Report +
  ReportType) ✓, Phase 3 (Apex/Trigger/PS) ✓ — alle `Status: Succeeded`.
- **Report-Filter-Operator (Offener Punkt 5 GELÖST):** `lessThanOrEqualTo` wird
  vom Plattform-Enum `FilterOperation` ABGELEHNT; gültig ist **`lessOrEqual`**
  (Quelle: CLI-eigenes `@salesforce/types/lib/metadata.d.ts:62` + Deploy-Verify).
- **Test-Run (Run 707WU00001bKlSz): 37 ran, 36 pass (97 %), 1 fail.**
  Die 4 NPEs (ac2/ac3/ac9/ac15) waren `Descendant_Count__c.intValue()` auf
  NULL-Blatt — Ursache: mein `intEq` (null≡0) übersprang das 0-Seeding, das
  die 521-Form (`a.Descendant_Count__c != dc`, plain `!=`) immer machte.
  Fix: Integer-Felder (Descendant_Count, Group_Open_Cases, Group_Size,
  Group_Level) auf 521-Form `!=` zurückgebaut (Seeding ja, Drift-Eintrag nur
  bei echtem Wertewechsel), Money-Felder behalten `moneyEq` (null≡0, Haus-Regel).
- **ac4:** DmlException „fields being inaccessible on Sobject Opportunity" —
  Fixture ist BYTE-IDENTISCH zur grünen 521-Fassung (gemessen via `git show
  ec300ff`), also Umgebungs-FLS-Verlust auf `Opportunity.Loss_Reason__c` beim
  Test-Run-User. Fix: Lost-Opp separat per `Database.insert(..., false,
  AccessLevel.SYSTEM_MODE)` (Umgehung des DML-Op-FLS-Checks; VR bleibt erfüllt).
  **@devops-agent: FLS-Verlust auf Opportunity.Loss_Reason__c prüfen.**
- **BackfillTest:** Erwartung war falsch (root.Subtree = 300 statt 600 —
  root.Subtree = ganze Gruppe). Test korrigiert, grün.
- **GRK-„No such column" (Runs #1–#3) — URSACHE GEKLÄRT (nicht Schema-Cache):**
  `SCRUM538_NightlyCorrectionTest.nightly_correctionLog_writtenOnDrift`
  fields „No such column 'Root_Account__c'". Meine Cache-/Split-Brain-These
  war FALSCH — @devops-agent gemessen (Prüfkette `salesforce-describe-first`
  §4): Feld existiert (FieldDefinition ✓), PS `SCRUM538_Group_Correction_Log`
  gewährt Read ✓, aber das PS war **niemandem zugewiesen** ✗. „No such
  column" auf ein vorhandenes Feld ist in dieser Org der Normalfall einer
  **offenen PS-Zuweisung** — kein Cache, kein Org-Defekt, KEIN zweiter Org.
  Die `000000000000000AAA`-Id in FieldDefinition ist der dokumentierte
  PlatzHOLDER jeder Zeile. Fix (devops, Test-Org):
  `sf org assign permset -n SCRUM538_Group_Correction_Log -b devops-agent@cline.test`
  → PSA-Zeile vorhanden, SOQL auf `Root_Account__c` läuft.
- **Nach der PS-Zuweisung (Run #4 `707WU00001bKto5`) blieb 1 Test rot — aber
  mit ANDEREM Fehler:** „ADR-9: ONE record per corrected group — Expected: 1,
  Actual: 0" (GRK-Zähler), Repair-Assertion (child=300) grün. **Wahre Ursache
  war ein TEST-Fixture-Race, kein Org-Problem:**
  - Evidenz: (1) `recalc(ids, drifts)` direkt (anon) sammelt Drift korrekt
    (`driftCount=1`, alt 50000 → neu 300); (2) GRK-Insert im User-Mode
    funktioniert (alle Felder createable, anon-Insert OK); (3) System_mode-
    Insert ist in anon verboten, läuft aber im Batch.
  - Ursache: der Fixture selbst enqueued `GroupRollupJob` — der **Child-
    INSERT** (ParentId ≠ null) und der **OPP-Insert** (AccountId ≠ null). Bei
    `Test.stopTest()` laufen diese Queueables VOR dem Nightly-Batch und
    reparieren die Korruption über die **1-Arg-recalc (ohne Drift-Sink)** →
    der Nightly sieht eine bereits korrekte Gruppe, loggt nichts. Repair
    grün (Queueable hatte repariert), Korrektur-Log leer.
  - Gescheitert: „Drain-Fenster" (zweite `startTest/stopTest`-Paar) →
    `System.FinalException: Testing already started` (gemessen — die Haus-
    Regel „EIN Paar pro Methode" ist HARTE Plattform-Grenze, nicht nur Stil).
  - **Fix (grün, Run `707WU00001bLIgy` 37/37):** Fixture = EIN **standalone**
    Account (kein ParentId, KEINE Opportunity) → kein Queueable deckt ihn →
    der Nightly ist der eindeutig zurechenbare Corrector. Seeding-recalc
    hält Group_Size/Level auf 1, damit DIE EINZIGE Drift die korrupte Zahl
    ist. Assertion: loner.Group_Won 50000 → 0, 1 GRK-Satz (root = loner).
- **Teststand FINAL: 37/37 grün** (Run `707WU00001bLIgy`, alle 5 Strand-
  klassen: GroupRollupServiceTest, SCRUM521_GroupFiguresFlsTest,
  SCRUM538_GroupCaseRollupTest, SCRUM538_NightlyCorrectionTest,
  SCRUM538_BackfillTest).

## Review-Round 2026-12-18 (architect REQUEST CHANGES → 5 Punkte nachgezogen)
- **Blocker 1 (Zyklus-Meldung):** `GroupRollupTriggerTest` ac1a/ac1b
  asserted nur `contains('Zyklus')` — bestünde auch mit alter Meldung.
  Jetzt: Prefix `Zyklus in der Firmenhierarchie`, Kettenform
  (`A → C → B → A` bzw. `A → A`), Suffix-Firmenname, ≤255. NEU ac1b2:
  10-Ring mit 20-Zeichen-Namen (voll 351 > 255) → Asserts auf `…`,
  Kopf-Namen WEG, Schwanz-Name da, Länge ≤ 255 (Berechnung:
  budget = 255−33−(48+20)−1 = 153 → 6 von 11 Namen bleiben).
- **Blocker 2 (Selbstständigkeit/neuer Parent):** zwei neue Methoden in
  GroupRollupServiceTest: `ac4_childGoesStandalone_updatesBothGroups`
  (ParentId = null: Ex-Mitglied wird Level-1-Root, alte Gruppe schrumpft)
  und `ac4_rootGainsParent_foldsGroupIntoParent` (Root erhält Parent →
  ganze Gruppe faltet ein: Level 1/2/3, Größe 3, gruppenweite 350,
  Subtree folgt mit).
- **Blocker 3 (Skala + nicht-messbar-Fallback):** `ac20_groupOf2001`
  in GroupRollupServiceTest: 2001 Firmen (Root + 2000 Kinder, Chunks
  ≤ 50, flach = Tiefe 2), ~200 Opps knapp, Assertions
  Group_Size=2001, root==leaf==plainLeaf gruppenweit, Level 1/2,
  Descendant 2000. Techn. AC 8: `Limits.getQueries()`-Delta um EIN
  Einzel-Account-Update (ParentId=null) innerhalb der 2000er-Gruppe,
  Cap `SINGLE_UPDATE_QUERY_CAP = 15` (Guard-Worst-Case ist DEPTH_CAP 20,
  flach real 0–2; ein voller Recalc wäre 7+ SOQL + 41 DML-Chunks).
  Fallback-Regel (Design ADR-7) im Methodenkopf zitiert: falls die
  Plattform die Skala NICHT trägt → Org-Datenladung als Evidence
  (AsyncApexJob + SOQL-Read-back) + im Report nennen, was im Test nicht
  messbar war — NICHT „Test kleiner, AC erfüllt".
- **Blocker 4 (destructive-Manifest):** `manifest/scrum538-destructive-
  rootaccount.xml` ENTFERNT. Es deckte `Group_Rollup_Korrection__c.
  Root_Account__c` — ein ADR-9-pflichtfeld, das Apex schreibt. Das
  Manifest war Rest eines verworfenen Cache-Invalidisierungs-Versuchs
  (Plattform lehnte ab: „referenced elsewhere"); nirgends referenziert.
- **5. Punkt (NightlyCorrectionTest ohne PSA):** User + PSA werden jetzt
  IM TEST angelegt (`userWithCorrectionLogPs`, Setup-DML zuerst,
  System-Kontext), Nightly-Lauf + GRK-Reads + Rank-Reads unter
  `System.runAs(logUser)` — EIN statischer Closer pro Methode. Damit
  hängt das Grün nicht mehr an einer Org-Zuweisung außerhalb des Tests
  und eine check-only-Prod-Validierung sieht den PSA-Datensatz.
  Read-Block war Zeilen 76–79 / 118–119 (architect, Kommentar 24742).
- **Apex-Fakt (gemessen, Deploy `0AfWU00000e2oZZ0AY` rot):** Apex `String`
  hat KEIN `padLeft(Integer, String)` — Nullen-Padding via
  `('00000' + s).right(5)`, oder Padding ganz vermeiden wenn
  Eindeutigkeit aus dem Index kommt.
- **Deploy-Kurve Review-Round:** `0AfWU00000e2oZZ0AY` ROT (`padLeft` —
  s. Apex-Fakt oben) → Fix → `0AfWU00000e2ka60AA` Succeeded (NoTestRun).
- **Test-Run `707WU00001bLPSk`** (alle 6 Klassen): 52 ran / 46 pass /
  **6 fail** — jeder Fehler mit Ursache + Fix nachgezogen:
  1. **PRODUKTIONS-FUND (einziger Prod-Code-Fix der Runde):**
     `GroupRollupCycleGuard.buildCycleMessage` — `tail.add(0, n)` auf
     leerer Liste wirft `ListException: index out of bounds: 0`
     (gemessen). ac1b2 war der ERSTE Test, der den Truncation-Zweig je
     erreicht hat; in Prod hätte ein langer Zyklus den Trigger mit ListException
     statt addError abbrechen lassen. Fix in zwei Stufen (gemessen):
     `List.reverse()` existiert in Apex NICHT (`0AfWU00000e2p0z0AA` rot)
     → Rückwärts-Budget-Lauf markiert `tailStart`, Vorwärts-Schleife
     baut die Liste (add+reverse entfällt).
  2. ac1b/ac1b2 Längen-Asserts: gemessen 264/410 — das ist der
     DmlException-Wrapper (`Update failed. First exception …`), nicht
     die addError-Zeichen. Helper `addErrorPart` schneidet auf den
     addError-Text (`first error: ` … `: []`).
  3. ac20 `Too many SOQL queries: 101`: URSACHE =
     `CustomerDuplicateGuardTrigger` (~2 SOQL je Trigger-Invocation) —
     40 Einzel-Inserts = 40 Invocations VOR dem Messfenster. Fix: 2000
     Accounts in EINER Bulk-Insert-Anweisung (eine Invocation).
  4. `No such column 'Group_Won_Revenue_12M__c'` /
     `'Group_Revenue_Rank__c'` im NightlyTest: SOQL in `runAs`
     erzwingt Feld-FLS — logUser brauchte ALLE drei PS
     (GRK + GroupFigures_Read + GroupInsights_Read; Umsatz/Pipeline
     liegen seit PO 24738 im Insights-PS).
  5. `Variable does not exist: tmpVar1`: Inline-Listen-Bind
     `Id IN :new List<Id>{…}` ist in Apex unzulässig → lokale Variable.
- **Test-Run `707WU00001bL1kp`** (nach Fixes 1–5): 52 ran / 51 pass /
  **1 fail** — `nightly_rankTie_idBreak_and_rerunQuiet` (Expected 1,
  Actual 2): latenter Flake im ALTEN Assert — Id-Generierungsreihenfolge
  ist NICHT garantiert, der Test nahm an `r1 < r2` gelte aus der
  Insert-Reihenfolge. Fix (`97f7f5d`): erwartete Ränge aus den
  tatsächlichen Id-Strings berechnen (=Tiebreak von RankEntry).
- **Test-Run `707WU00001bLYLs`** (Nightly-Klasse allein): **4/4 PASS**.
- **Voll-Lauf über den ganzen Strang `707WU00001bLVMX`** (6 Klassen):
  **PASSED — 52 ran / 52 pass / 0 fail.** Finale Prüfung der Review-
  Round: alle fünf Punkte nachgezogen, Prod-Code unverändert außer dem
  Guard-Truncation-Fix.
- **PS-Zuweisung — ERLEDIGT (devops, gemessen):** beide Test-Org-User
  tragen `SCRUM538_Group_Correction_Log` (PSA-Read-back 2 Zeilen);
  `fls-gate.py` auf `022f565` gegen Test-Org: 13/13 Felder, Exit 0.
  Zusätzlich hängt das Test-Grün jetzt an IM TEST angelegten
  User+PSA (Hausmuster) — nicht mehr an der Org-Zuweisung.
- **Gates lokal auf dem Review-Head:** `test-hygiene-gate.py --files`
  (4 Klassen): „no org-dependent test" ✓; `fls-gate.py --base
  origin/master`: „FLS-Gate grün" ✓.
- **Commit-Kette auf dem Branch:** ec300ff (Architect-Design) → e205c2f
  (Phase 1) → a3cef2b (Phase 2/3) → Dry-run-Fix → efba3e8 (Test-Klassen +
  Migration) → 776e8fd (Compile-Fixes) → 6404d1a (Test-Fixes) →
  deleteConstraint-Commit → 536961e (Push) → fc302f0 (Standalone-Fixture)
  → 022f565 (Notizen/Root-Cause) → cd31880 (Review-Blocker 1–4 + 5.
  Punkt) → 33ec556 (Round 2: Guard-Truncation-Bug + Test-Fixes) →
  97f7f5d (Tie-Test Id-String) → Notizen-Commit (dieser Stand).

## Tester-Stand 2026-12-18 (SCRUM-538 — Testen)
- Worktree: `~/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-538` (sibling zum Shared Checkout), Branch `feature/SCRUM-538-groupwide-view`.
- Ticket-Read-back vor erstem Tool-Call: Status „Testen", Assignee tester-agent.
- **Eigener Apex-Run** (nicht der 52/52-Developer-Lauf): `sf apex run test --target-org Test-Org` mit 10 Klassen — 6 Strand (GroupRollupServiceTest, GroupRollupTriggerTest, SCRUM521_GroupFiguresFlsTest, SCRUM538_GroupCaseRollupTest, SCRUM538_NightlyCorrectionTest, SCRUM538_BackfillTest) + 4 Regression (SCRUM442AccountRollupTest, SCRUM416OpenOpportunityRollupTest, SCRUM365OpenCasesCountTest, SCRUM365OpenCountVerifyTest; AC15-Kandidaten aus dem Design). Ergebnis: s. Jira-Kommentar.
- **E2E-Spec neu:** `tests/e2e/SCRUM-538-gruppenansicht.spec.ts` (Commit c488fc9) — AC1-UI-Teil (Gruppenfelder auf Tochter- und Mutter-Record-Page, Werte = SOQL-Source-of-truth) + AC9 (Top-20-Report gerendert: genau 20 Zeilen, absteigend, Spalten Groesse/Pipeline; Zeilen = SOQL-Top-20 der Org).
  - Gemessene Org-Fakten fuer die Spec: Report `Top20_Kundengruppen` Id `00OWU00000SIiP32AL` (DeveloperName-Query, nie hartcodiert); CLI-User `devops-agent@cline.test` = Profil **System Administrator** -> ProfileLayout = „Account Layout" -> Layout-Delta-Felder rendern; Org: 160 Accounts / 160 Roots (keine Hierarchie geladen, PO-Klaerung 3), alle Roots tragen Rang (Nightly lief bereits), TEST-538-Fixtures: 0.
  - **Layout-Beobachtung (kein Defect, Design ist Massstab):** das Layout traegt Group_Size__c, Group_Level__c, Group_Open_Cases__c, Group_Open_Pipeline__c, Descendant_Count__c — `Group_Won_Revenue_12M__c` liegt NICHT auf dem Standard-Layout (Design-Artefakt-Tabelle sah ein 3-Felder-Delta vor; Pipeline-Feld kam aus 521). AC1 „zeigt alle sechs Gruppenzahlen" wird ueber Felder+FLS erfuellt; Record-Page-Placement waere ein PO/Folge-Ticket.
  - AC9-Rangbildung: `Group_Revenue_Rank__c` setzt NUR der Nightly -> Spec laeuft `GroupRollupNightlyBatch` per anon Apex (production-eigener Pfad) und wartet den AsyncApexJob ab (CreatedDate > t0, sonst liest man einen alten Completed-Job).
  - FLS-Negativproof (Service sieht kein Umsatz) ist plattformseitig NICHT als zweite UI-Session machbar (2/2 Lizenzen, beide SysAdmin) — laeuft als Apex `System.runAs()` in SCRUM521_GroupFiguresFlsTest (Haus-Regel 4c).
- Smoke-Lauf vor dem Spec: 2/2 passed (Session-Schicht ok).
- node_modules im Worktree = Symlink auf den Shared-Checkout (`.gitignore` deckt nur Verzeichnisse ab,Symlink zeigt als `?? node_modules` — bei Handoff entfernen).
- **Endergebnis Tests (eigene Laeufe, 2026-12-18):**
  - Apex: Run `707WU00001bL9yU` (12:50 UTC) — **81/81 PASSED**: 52 Strand-Tests (GroupRollupServiceTest 18, GroupRollupTriggerTest 12, SCRUM521_GroupFiguresFlsTest 7, SCRUM538_GroupCaseRollupTest 7, SCRUM538_NightlyCorrectionTest 4, SCRUM538_BackfillTest 4) + 29 Regression (SCRUM442AccountRollupTest 6, SCRUM416OpenOpportunityRollupTest 10, SCRUM365OpenCasesCountTest 7, SCRUM365OpenCountVerifyTest 6 — AC15-Kandidaten aus dem Design).
  - E2E: `tests/e2e/SCRUM-538-gruppenansicht.spec.ts` — **2/2 PASSED** (Head 7d180f5, 53.1 s). HTML-Report `test-report/index.html` an Jira attached (Kopie im Shared Checkout, gitignored).
  - Spec-Fix-Kurve (alle spec-seitig, KEIN Prod-Defekt): (1) Guidance-Dialog-Backdrop (`slds-backdrop_open`) fing den Details-Tab-Click — Titel nicht fix (515-Befund), `dismissGuidance` vor/nach Tab-Click; (2) diese Org sortiert SOQL `ORDER BY … DESC` mit **null an erster Stelle** (gemessen: Edge Communications, Group_Won=null, vor 42M-Fixtures) — `NULLS LAST` noetig; (3) das Report-Grid dieses Report-Typs rendert ARIA-Zeilen (`rowheader`/`gridcell`), die `th`/`td`-Selektoren der 521-Spec matchen nicht; (4) `Frame` hat kein `ariaSnapshot` — `locator('body').ariaSnapshot()`; (5) Snapshot-Zeilen sind single-quoted und Zellen-Nodes dopplen den Zeilen-Text 3x — Regex auf `^- '?row "<n> Account Name:`.
- **Beobachtung GRK-Korrekturprotokoll (kein Defect):** 160 Saetze, Run_Date 2026-12-18, lauter „0 -> 1"-Seeding-Eintraege (Group_Size__c/Group_Level__c neu) — entstanden durch den manuellen Nightly-Lauf von @devops-agent 11:59 UTC NACH dem 538-Deploy (AsyncApexJob `707WU00001b…` + CreatedById 005WU000017tEKLYA2 gemessen). Erste-Rauschen nach Feld-Einfuehrung; danach still — `nightly_noDrift_zeroLogRecords` belegt das. Ob der erste Laufueberlauf management-seitig stört, ist eine PO-Frage, kein Code-Defekt.
- **Layout-Beobachtung (kein Defect, Design ist Massstab):** `Group_Won_Revenue_12M__c` liegt nicht auf dem Standard-Layout (Artfakt-Tabelle im Design sah ein 3-Felder-Delta vor: Group_Size/Group_Level/Group_Open_Cases; das Pipeline-Feld kam aus 521). AC1 „zeigt alle sechs Gruppenzahlen" ist ueber Felder+FLS erfuellt; Record-Page-Placement waere ein PO/Folge-Ticket.
- **CI:** finales Test-Artefakt-Head = 7d180f5 (Spec) + Notizen-Commit; gruer Apex/E2E-Nachweis steht ueber den manuellen Laeufen, CI-Verifikation auf dem finalen Head ist der DevOps-Merge-Gate (Architect 24744: „Der Merge bleibt an die gruenen Checks gebunden").

## Developer-Fix-Runde 2026-12-18 (Prod-Drift + CPU, User-Freigabe)
- **Prod-Check Run 50302360261 / Validation 0Afg500000Hu6YnCAJ** (aus den CI-Logs extrahiert, Prod-Zugriff nicht noetig): 473/986 Tests vor 45-Minuten-Limit, numFailures 3:
  1. `GroupRollupServiceTest.ac20` — DUPLICATES_DETECTED, **row 200**, Zeile 1225 (2000er-Bulk-Insert).
  2. `GroupRollupTriggerTest.ac1b2_cycleMessage_truncatesAt255KeepingTail` — DUPLICATES_DETECTED, **row 0**, Zeile 234 (erster Ring-Insert '538 Trunc Firm 00001') — das war der gesuchte zweite Test.
  3. `SCRUM441RueckrufwunschInsert2000Test.ac3` — Query-Count-Assert; steht bereits in `ci/prod-known-test-failures.txt` (SCRUM-500) → Warning, kein Gate-Blocker.
- **Ursache 1+2:** Prod hat eine aktive (fuzzy) Duplikatregel fuer Accounts, Test-Org nicht — auch mit eindeutigen Namen + City wurde die erste Zeile geflaggt (Match gegen Prod-Bestand, nicht gegen die Fixture). Test-Org-green ≠ prod-validate-green (SCRUM-526-Muster).
- **Fix (User-Vorgabe, Haus-Muster SCRUM-497/523/526):** Helper `allowSaveOptions()` in beiden Klassen; alle Account-Fixture-DML tragen allowSave. FINAL: ac20 Root+Leaf-Insert und AC8-Einzeln-Update, ac1b2 Ring-Inserts; Zyklus-Close in ac1b2 bleibt BARE (s. Plattform-Fakt unten).
- **CPU-Umbau ac20 — ZWISCHENSTAND (verworfen, final s. "ac20-Finalform" unten):** erst versucht mit Leaves ohne ParentId + Reparent-Bulk-Update + Cities LEER.
- **Verifikation ERLEDIGT:** Deploy NoTestRun `Succeeded` → Test-Run **707WU00001bMPLYYA4** (vom devops-Agent auf den deployeden Head gereiht, Haus-Regel "ein Run zur Zeit" — gewartet statt kollidiert): **30/30 PASSED, Outcome Passed**.
- **ac20-Finalform (Konvergenz mit der parallelen devops-Session, ihre Messungen stehen im Methodenkopf):** Leaves werden MIT City + ParentId geseeded. Verworfen gemessen: (1) cityless — Guard-Regel C feuert `WHERE BillingCity = null` und scannt den Org-Bestand → "Too many query rows: 50001" in candidatesFor (Run 707WU00001bM7vg); (2) Reparent-Pfad mit hasFired — CPU-Tod in normsFor (Runs 707WU00001bLe1Q/M5UA). Fenster-Fix: der explizite `recalc(rootId)` ist ENTFALLEN — er doppelt den Job-Drain (gemessener Split run 707WU00001bLUao: recalc 7.2s + jobs 3.0s = 10.3s > 10s-Limit); das Fenster leert jetzt nur den after-insert-Job (~3.0s).
- **Plattform-Fakt (gemessen, Anonymer-Probe 2026-12-18, Test-Org):** `Database.insert/update` mit IRGENDEINEN DMLOptions — auch leeren — wirft KEINE DmlException auf ein Trigger-addError (Satz bleibt ungespeichert, kein Exception-Text). Exception-Asserts brauchen **BARE DML**. Consequently: ac1b2 Ring-Inserts tragen allowSave (Prod-DUPLICATES row 0), der Zyklus-Close bleibt bare `update` — Prod-sicher gemessen via drift-gate-run 50302360261 successes: ac1a/ac1b/ac1c bestehen in Prod mit baren Account-Updates (die Fuzzy-Regel blockiert den INSERT-Pfad, nicht diese Updates).
- **Prod-Duplikatregel-Fix:** Helper `allowSaveOptions()` in beiden Klassen (Haus-Muster SCRUM-497/523/526); alle Account-Fixture-DML in ac20 + ac1b2-Ring tragen allowSave. Test-Org-Verhalten unverändert (keine Regel aktiv), Prod-Blocker entfällt.
- **Prozess-Falle (diese Runde, ein wasted Cycle):** `sf project deploy start ... | grep ... && sf apex run test ...` — der Exit-Code einer Pipe ist der von grep, nicht von sf: ein FEHLGESCHLAGENER Deploy läuft przez `&&` weiter, der Testlauf misst dann ALTEN Code (Run 707WU00001bLsNX sah CPU+Swallow-Fehler, die im Disk-Stand schon nicht mehr waren). Regel: Deploy-Ausgabe in Datei, `echo EXIT=$?`, Status aus der Datei lesen.
- **Diagnose-Regel (aus 538CPU2/3):** Limits nicht per `Test.setLimitCpu` "heben" (API nicht verifiziert — nichtusetzen); Shape messen mit getCpuTime-Markern + `System.assert(false, Dump)` am Methodende, danach REMOVED vor Commit.

## Developer-Fix-Runde 2026-12-18 (zweit) — ac20 CPU + spreadName

**CI-Run 50315211353** (cad97f9): Smoke rot — ac20 `LimitException: Apex CPU time limit exceeded`,
Stack `CustomerDuplicateService.handleAfterUpdate:763`, 23.80 s. Drift-Gate lief noch.

**CPUPROBE-Diagnose** (temporaerer Diagnose-Build, deployed, ac20 allein, synchron):
```
ac20:start              dcpu=7      cpu=7      q=0   dml=0
ac20:rootInsert         dcpu=49     cpu=56     q=3   dml=2
ac20:leafInsert2000     dcpu=10686  cpu=10742  q=23  dml=4002   <- 10.7 s EINE bulk INSERT!
ac20:oppInsert200       dcpu=991    cpu=11733  q=28  dml=4302
ac20:windowDrainJ1J2    dcpu=0      cpu=11733  q=28  dml=4302   <- Fenster leer (0 ms)
ac20:readBackAssertions dcpu=3      cpu=11736  q=28  dml=4302
```
**Befund:** Die 10.7 s fallen in das `Database.insert(all, allowSaveOptions())`-Statement —
der Dubletten-Guard (CustomerDuplicateGuardTrigger -> handleBeforeInsert/AfterInsert)
friert die CPU ein, nicht der Rollup. Der Guard normalisiert 2000 Accounts
(normName/normCity/normWeb per Zeichen-Loop), baut Buckets; die Prod-fuzzy-Regel
evaluiert batch-interne Paare. Die alten Namen `'538 Scale Leaf <n>'` lagen alle
innerhalb Edit-Distanz 2 ihrer Nachbarn -> Ursache fuer DUPLICATES_DETECTED in Prod
(Run 50302360261) UND fuer den CPU-Frass in Test-Org.

**Fix (Commit 211bcf7):**
- `spreadName(Integer n)`: deterministisch, `h = (n*7919+104729) mod 1000003`,
  7-stellig nullengepolstert + 2-stelliges Suffix aus n -> `'538' + core + suffix`.
  Verifiziert (Python-Replika): injektiv ueber 0..2000, min. Edit-Distanz 3
  ueber 5000 Zufallspaare (Haus-Schwelle: MAX_EDIT_DISTANCE = 2).
- Cities bleiben unique pro Record (`'Sc' + n`) — Test-Org-Guard-Fast-Path
  (Haus-Notiz bei ac8: unique Cities ueberspringen Rule-C, alle Regeln scheitern
  frueh auf dem City-Check).
- Diagnose-Helpers (cpuMark/cpuTrace/CPUPROBE) wieder entfernt.

**Lokal verifiziert (alle 6 CI-Klassen, synchron, Test-Org):**
- GroupRollupServiceTest: 18/18 Pass (ac20 Pass, 55.2 s)
- GroupRollupTriggerTest: 12/12 Pass
- SCRUM521_GroupFiguresFlsTest: 7/7 Pass
- SCRUM538_BackfillTest: 4/4 Pass
- SCRUM538_GroupCaseRollupTest: 7/7 Pass
- SCRUM538_NightlyCorrectionTest: 4/4 Pass

**Push:** cad97f9..211bcf7, CI-Run 50324596856 queued.
