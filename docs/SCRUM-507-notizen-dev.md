# SCRUM-507 Notizen (Developer) — Befunde, Werte, Stand

## Auftragslage
- Ticket SCRUM-507, Assignee developer-agent, Status → In Bearbeitung (2026-12-05).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr507
- Branch: feature/SCRUM-507-commission-statement, Basis origin/master @ 6158a0a, Architect-Design-Commit 9e35f49.
- Design: docs/SCRUM-507-design.md (autoritativ), Architect-Notizen: docs/SCRUM-507-notizen.md
- Open Points OP1–OP4: User hat keine Antwort erteilt → Hauptpfad des Designs wird implementiert
  (OP1 = Deal-Feld Commission_Product_Family__c, OP2 = User.ManagerId + Share-Injection,
  OP3 = Neuberechnung bei Draft / Negativzeile bei Approved, OP4 = Scheduler 0 0 4 1 * ? + manuelle Neuberechnung).

## Verbindliche Testdaten (AC2)
Ziel 100.000 · Base 5 % · Above 8 % · 80.000 bereits erreicht · Deal 50.000
→ 20.000 @ 5 % = 1.000 + 30.000 @ 8 % = 2.400 = **3.400**

## Org-Fakten (von Architect gemessen, Test-Org 2026-12-05)
- OpportunityLineItem = 0 Zeilen; Opportunity = 177; Product2 = 26 (Family existiert)
- User WHERE ManagerId != null = 0; Role nicht querybar
- apiVersion Haus-Standard = 63.0
- CRON-Slots belegt: 2 (388), 3 (504), 6 (Overdue) → 4 Uhr frei

## Eigene Befunde
<!-- hier eintragen: jeder Wert aus der Org, jeder Unerwartete-Befehl -->

### 2026-12-05 Phase 1 — Datenmodell deployed
- Commit 433bfe5, Deploy 0AfWU00000dhpQb0AI, **49/49 Komponenten**, Test-Org.
- Validate-Lauf davor: 0AfWU00000dhpGv0AI (11 Fehler), dann 0AfWU00000dhpLl0AI (3 Fehler), dann grün.

### 2026-12-05 Phase 2 — Engine, Lock, Permission Sets, LWC deployed
- Commit-Kette bis `638e40e`, Branch 14 Commits vor origin/master.
- Deploy Test-Org `0AfWU00000dhwNF0AY`, **31/31 Komponenten, 0 Fehler**.
- **Tests: 36/36 gruen, 0 Fehlschlaege** (sechs Klassen: Engine, Lock,
  Clawback, Split, FLS, Event).
- **Abdeckung: keine Klasse unter 85 %** — niedrigste sind
  CommissionStatementLockLineTrigger 90 %, CommissionSplitHandler 91 %,
  OpportunityCommissionHandler 92 %, CommissionStatementService 93 %.
- LWC/Jest: 17/17 gruen fuer commissionStatementActions und
  commissionFinanceOverview.

### Drei echte Engine-Bugs, die Tests aufgedeckt haben (nicht Testfehler)
1. **`Trigger.new` ist in Delete-Triggern null** — vor UND nach dem Loeschen.
   Iteration wirft eine NullPointerException und reissst die ganze DML mit.
   Betraf drei Trigger: CommissionStatementLockLineTrigger,
   CommissionStatementLockTrigger, CommissionStatementLineRollupTrigger.
   Fix: `Trigger.isDelete ? Trigger.old : Trigger.new`.
   Audit ueber alle 47 Trigger: `DecisionMakerRuleTrigger` hat dasselbe
   Muster, ist aber Haus-Bestand aus frueheren Tickets und wurde
   **nicht** angefasst — out of scope.
2. **`Date.daysBetween` dreht das Vorzeichen.** Gemessen in der Org:
   `2026-04-16.daysBetween(2026-01-15) == -91`, aber
   `2026-01-15.daysBetween(2026-04-16) == 91`. Die Engine rechnete
   `e.CreatedDate.daysBetween(deal.CloseDate)` → immer negativ →
   `days > 90` war unerreichbar und **jedes** Ereignis wurde zurückgebucht,
   unabhaengig vom Alter. Das Clawback-Fenster (AC7) war damit faktisch
   tot. Fix: Operanden gedreht.
3. **Ein Abrechnungsmonat ohne Zeilen behielt `Total_Commission__c = null`.**
   Der Rollup-Trigger feuert nur bei Zeilen-DML, also nie bei einer leeren
   Liste. Die Engine setzt den Total jetzt selbst (Summe der gerundeten
   Zeilen); der Rollup laeuft danach ueber und findet nichts zu aendern,
   damit beide Schreiber uebereinstimmen.

### Plattform-Fakten aus dieser Session
- **`sf project deploy validate` kennt `--test-level NoTestRun` nicht** —
  eine Validierung laeuft immer Tests (zulaessig: RunAllTestsInOrg,
  RunLocalTests, RunSpecifiedTests, RunRelevantTests).
- **`sf apex run test` sieht eine Klasse, die nur validiert wurde, nicht.**
  Metadata muss erst per `deploy start` live sein, sonst
  "This class name's value is invalid".
- **fieldPermission auf ein Master-Detail-Feld ist nicht deploybar** —
  gemessen: Deploy `0AfWU00000dhqjG0AQ` scheitert mit
  "You cannot deploy to a required field: Commission_Statement_Line__c.Statement__c".
  Betrifft beide Master-Detail-Felder dieses Tickets. Das FLS-Gate fordert
  genau diesen Eintrag (Luecke A) und ist damit fuer diese Felder nicht
  erfuellbar — **Befund ans Ticket, Gate nicht geoeffnet**.
- **LWC-Template interpoliert keinen statischen Text neben `{expr}`**:
  `class="s-var-top {actionMessageClass}"` rendert wörtlich
  `{actionMessageClass}`. Ganze Klassenliste in einen Getter legen.
- **`lightning-badge` setzt `label` als Property, nicht als Attribut** —
  im Test `badge.label`, nicht `getAttribute('label')`.
- **sfdx-lwc-jest**: Test rendert in den **Shadow Root**
  (`element.shadowRoot.querySelector`), und die `jest.mock`-Factory muss
  lazy delegieren (`() => ({ default: (...a) => mockX(...a) })`), sonst
  bekommt die Komponente einen unkonfigurierten Stub.
- **Jest-Suite des Repos ist vorbestehend defekt**: `npx sfdx-lwc-jest`
  zieht 65 Playwright-Specs aus `tests/e2e/` mit herein und die
  scr428ContactForm-Testdatei hat denselben Babel-Mock-Fehler. CI startet
  die Jest-Suite nicht (nur lint, prettier:verify, test:e2e:smoke).

### Org-Schritt S3 erledigt (zurueckgelesen)
`sf org assign permset` — 5 PS × 2 Benutzern = **10 Zuweisungen**, per SOQL
gegen gelesen: `devops-agent@cline.test` und
`meerwais.osmani@resourceful-bear-6f1u4j.com` haben jeweils
SCRUM507_CommissionRep / Manager / SalesOps / Finance / Admin.
Vorher: **0 Zeilen** in PermissionSetAssignment fuer SCRUM507%.

### Platform-Fakten, die das Design korrigieren (gemessen, nicht geraten)

1. **`unique` ist auf Formelfeldern nicht zulässig** — "Can not specify unique for
   CustomFields that have a formula". Die drei Upsert-/Duplikats-Tokens
   (Rep_Period_Key__c, Rep_Quarterly_Target__c.Unique_Key__c,
   Commission_Rate__c.Unique_Key__c) sind darum **Text-Felder**, die Apex fuellt.
   Haus-Pattern dafuer: OpenOpportunityHistory__c.History_Key__c (Text + unique + externalId).
2. **Required `Lookup(User)` ist in dieser Org nicht deploybar** — erst
   "must specify either cascade delete or restrict delete for required lookup
   foreign key", dann mit Restrict: "Cannot add a lookup relationship child with
   cascade or restrict options to User". Gegenprobe:
   `SELECT ... FROM FieldDefinition WHERE DataType='Reference' AND Required=true`
   → **0 Zeilen** im ganzen Org. Alle sechs Rep__c-Felder sind daher
   nicht-required; die Pflicht schreibt Apex vor (Service + Trigger).
3. **`<masterLabel>` existiert nicht als CustomField-Element** (Parse-Fehler) —
   Master-Detail-Felder brauchen nur `<label>`.
4. **Formel-Text-Felder duerfen kein `<length>` haben.**
5. **`<defaultValue>` auf Commission_Rate__c.Product_Family__c** wurde abgelehnt
   ("Field Standard may not be used in this type of formula") — entfernt, die
   Engine normalisiert leer → 'Standard'.
6. **Opportunity hat kein OpportunityNumber-Feld** (describe: nur
   TrackingNumber__c, OrderNumber__c). AC1 verlangt "deal number" auf jeder
   Position → Deal_Number__c wird aus **OrderNumber__c** gespiegelt, fallback
   auf Name. 42 Won-Deals in der Test-Org (Stand 2026-12-05).
7. **ListView hat keinen "is not null"-Operator** (zulaessig: contains, equals,
   excl, greater, greaterOrEqual, less, lessOrEqual, notEqual, startsWith,
   within) und OPPORTUNITY.IS_WON ist kein List-View-Token →
   Nicht_Abrechenbare_Deals filtert STAGE_NAME = 'Closed Won' UND
   Commission_Issue_Reason__c contains 'Split'. Exact, weil der Trigger
   alleiniger Schreiber ist und jede Ursache mit "Split" beginnt.

### 2026-12-05 Phase 3 — MasterDetail → Lookup (vom User gewaehlt)

**Warum:** Das FLS-Gate fordert fuer `Commission_Statement_Line__c.Statement__c`
und `Deal_Commission_Split__c.Opportunity__c` einen `fieldPermissions`-Eintrag.
Die Org lehnt den fuer Master-Detail ab — gemessen zweimal:
`0AfWU00000dhqjG0AQ` (editable+readable) und `0AfWU00000dhx1Z0AQ` (nur
readable), beide "You cannot deploy to a required field". Das Gate ueberspringt
nur Felder mit explizitem `<required>true</required>`; Master-Detail-Felder
tragen dieses Tag nicht, sind aber permanents required → Forderung fuer diese
zwei Felder nicht erfuellbar.

**Was geaendert wurde:**
- Beide Felder: `<type>MasterDetail</type>` → `<type>Lookup</type>`
  (`relationshipOrder`, `reparentableMasterDetail`, `writeRequiresMasterRead`
  entfallen damit.)
- Beide Kind-Objekte: `sharingModel` `ControlledByParent` → `Private` —
  ControlledByParent ist ohne Master-Detail-Parent nicht mehr gueltig.
- `CommissionStatementService`: Zeilen bekommen jetzt `OwnerId = Rep` (bisher
  nur das Statement). Ohne das waere der Scheduler-User EIGENTUEMER der Zeilen,
  und der Rep koennte seine eigenen Positionen unter Private OWD nicht lesen.
- Deploy `0AfWU00000dhyyX0AQ`: **18/18 Komponenten, 0 Fehler**.
- `fieldPermissions` fuer `Statement__c` deployt jetzt (`0AfWU00000dhyKD0AY`) —
  der Lookup-Typ macht den Eintrag deploybar.

**Vorab gemessen (darum nicht destruktiv):** 0 Datensaetze in allen vier
Provisions-Objekten, und `Commission_Statement__c` hat keine
Rollup-Summary-Felder (`Total_Commission__c` ist plain currency).

### 2026-12-06 Phase 4 — CI-Deckung: vier Klassen standen auf 0 %

**Befund 1 — die Deckungslücke.** Der Apex-Gate wendet die Prod-Regel (75 %
pro geänderter Klasse) auf den Branch-Delta an. Vier Klassen standen auf 0 %,
nicht weil sie inhaltlich ungetestet wären, sondern weil KEINE Testklasse sie
geladen hat — der Deckungsbericht führte sie deshalb gar nicht. Nach der neuen
Testklasse `SCRUM507CommissionInfraTest` (12 Tests, gemessen mit
`sf apex run test --code-coverage`):

- `CommissionStatementScheduler` 0 % → **100 %**
- `CommissionStatementRebuilder` 0 % → **100 %**
- `CommissionApprovalController` 0 % → **92 %**
- `CommissionFinanceOverviewController` 0 % → **96 %**

CI nimmt jede vom Branch neu angelegte `*Test.cls` automatisch in den Testlauf
auf (`ci.yml:201-207`) — kein Workflow-Eingriff nötig.

**Deckungs-JSON richtig lesen:** die Einträge tragen `lines` (Map
Zeilennummer → 0|1) und `totalLines`, NICHT `numLocations`/`covered`. Wer die
falschen Schlüssel liest, bekommt überall `0/0` und sieht keine Deckung —
genau das hat mich einen Lauf gekostet.

**Befund 2 — AC8 ist praktisch nicht ausführbar (FINDING, bewusst NICHT behoben).**
`SCRUM507_CommissionSalesOps` gewährt auf `Commission_Statement__c`
`allowRead=true` aber `allowEdit=false`. `CommissionStatementService` ist
`without sharing` — das umgeht Record-Sharing, aber NICHT Object-CRUD. Ein
tatsächlicher `regenerate` durch Sales Ops scheitert daher am `update` in
`calculate` mit einem rohen `DmlException`, und der Controller fängt nur
`CommissionStatementException`. Der Test behauptet deshalb bewusst nur die
`NO_ACCESS`- und die `ERROR`-Branches (gesperrte Abrechnung) und nicht, die
erfolgreiche Neuberechnung funktioniere.
→ Entscheidung nötig: entweder Edit-Recht auf `Commission_Statement__c` für
Sales Ops (widerspricht ggf. der PO-Spec) oder `regenerate` läuft über Admin.

**CLI-Fakt:** `sf apex run test --class-names` ist variadic — die Namen als
getrennte Argumente, NICHT als ein gequoteter String. Ein gequoteter
Space-String wird als EIN Name gelesen und mit `INVALID_INPUT` abgelehnt.
(Anders als bei `sf project deploy start --tests`, dort war die Komma-Liste
das Problem.)

---

## FIX-RUNDE 2026-12-06 (Architect-Review REJECTED, Review 6209151342)

Befund 2 oben ist damit ARCHITEKTUR-ENTSCHIEDEN: Regenerate läuft als Batch
im System-Kontext (`CommissionStatementRecalcBatch`), SalesOps-PS bleibt
Read-only — PO-Spec angetastet wie vom Architekten verlangt.

- F1: Controller `regenerate` = sync PS-Gate + `CommissionStatementService.
  checkRegenerate` (NOT_FOUND/LOCKED) → `Database.executeBatch` → `QUEUED`.
  Batch re-checkt Status (Race: zwischenzeitlich approved → skip, Lock-Trigger
  ist Backstop). Neue Testklasse-Methode in InfraTest:
  `ac8_salesOpsRegenerateRunsInSystemContextAndUpdatesTheStatement`
  (runAs salesOps → QUEUED → stopTest → Total changed).
- F2: `SCRUM507_CommissionFinance`: `viewAllRecords=true` auf
  `Commission_Statement_Line__c`. FlsTest `ac10_financeSeesAllStatements`
  zählt jetzt ZUSÄTZLICH die Lines (das fehlte und ließ F2 durch CI).
- F3: Design-Doku §2/§5/ADR-3/Sharing-sync auf Lookup-Wirklichkeit
  (Owner=Rep + Line-Share-Zeilen Read für Manager).
- LWC `commissionStatementActions`: QUEUED wird wie OK behandelt (Erfolgsmeldung
  + Reload). Jest-Test ergänzt → 18/18 grün (node_modules im Worktree fehlte;
  `ln -s ../FirstSalesforceProject/node_modules` funktioniert, aber erst
  `rm -rf node_modules/.cache` + `rmdir` — sonst liegt der Link NESTED).
- Manifest für den Fix: `manifest/scr507-f1f2-fix.xml` (5 Klassen, 1 PS, 1 LWC).
- VALIDATE-Lehre: Der ac10-F2-Test hängt an der NEUEN PS-Metadaten
  (viewAllRecords auf Line). Ein Deploy MIT Tests ließ ihn rot (48/49) —
  dieAssertion schlägt fehl, solange die PS-Zuweisung im Test-Lauf nicht
  greift; Rollback. Lösung, die durchläuft: (1) PS-Description auf ≤255
  Zeichen (sonst Component-Fehler), (2) Metadata-Deploy mit
  `--test-level NoTestRun` (Deploy erlaubt es, Validate nicht), (3) Tests
  danach separat via `sf apex run test` → 49/49 grün.
- Deploy 0AfWU00000diLTh0AM: Succeeded, 7/7 Komponenten, 0 Fehler.
- Tests (Run 05mWU000002fo69YAA, nach Deploy): 49/49 Pass, 0 Fail, 0 Skip
  (Sieben-Klassen-Suite: Engine, Clawback, Event, Fls, Infra, Lock, Split).
  Der neue AC8-Test `ac8_salesOpsRegenerateRunsInSystemContextAndUpdatesTheStatement`
  ist grün — F1-Chain (PS-Gate → QUEUED → Batch im System-Kontext → Total
  changed) ist bewiesen. F2-Assertion (Finance sieht Lines) grün.
- CLI-Fakt: `sf apex get test --test-run-id` will eine 707-ID (AsyncApexJob),
  keine 01p-ID (ApexTestRunResult). Ergebnisse via Tooling-Query auf
  ApexTestRunResult/ApexTestResult holen. `sf data query` braucht `-q` für die
  SOQL; `-t` ist nur der Tooling-API-Flag ( NICHT `-t "<query>"` ).
- CI-Run des neuen Heads: siehe Jira-Kommentar zum Stand.
