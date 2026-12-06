# SCRUM-509 — Developer-Notizen (Befunde, die den Kontext überleben)

Stand 2026-12-06. Worktree `/home/fino/Desktop/SoftwareProjects/Salesforce/scr509-wt`,
Branch `feature/SCRUM-509-discount-approval` (Architect-Commit 456326f auf origin/master 16ede85).
Build-Spec: `docs/SCRUM-509-design.md` (nur Repo-Datei, nicht Jira-Markup).

## Verifizierte Shapes (aus Repo-Dateien, nicht aus dem Kopf)

- Currency: `<type>Currency</type><precision>18</precision><scale>2</precision>` — Quelle Account/Open_Opportunity_Value__c.
- Number: precision 3 scale 0 (CustomerTransfer/Accounts_Transferred__c); Percent 5/2 (Discount_in_Pct__c).
- Lookup: referenceTo/relationshipLabel/relationshipName/required (DiscountApprovalManager__c/Rep__c).
- Picklist: valueSet/valueSetDefinition/sorted/value(fullName,default,label) (Discount_Approval__c).
- AutoNumber-NameField im object-meta (CustomerTransfer__c.object-meta.xml); Tab: `<motif>Custom13: Box</motif>` (aus Repo-Tabs gesammelt, nicht geraten).
- ListView Columns auf Standard-Objekt: bare Custom-Field-Namen (`Discount_in_Pct__c`), Standard-Objekt-Tokens `OPPORTUNITY.NAME` (Discount_Approval_Waiting.listView-meta.xml).
- cls-meta/trigger-meta: apiVersion 67.0, `<status>Active</status>` (eingleilig).
- Controller-House-Pattern: `public without sharing` + statische @AuraEnabled-Methoden (CustomerTransferController).
- Queueable-House-Pattern: Payload im Job mitführen, `notify()` statisch extrahiert, FeedItem guarded `!Test.isRunningTest()` (DiscountApprovalNotification, SCRUM-447-Messung).

## Wichtige Messungen/Fakten

- **Trigger-DML ist System-Mode (keine FLS-Erzwingung):** SCRUM445_Discount_Owner granting hat KEIN Edit auf
  Opportunity.Discount_Approval__c, trotzdem schreibt der 445-Trigger dieses Feld beim Rep-Save und die
  445-Tests sind grün/released. Konsequenz: Rep-PS braucht KEIN Entry/Request-Create für Trigger-Pfade;
  Write-PS (viewAll/modifyAll) dient dem SHARING (OWD Private im Escalations-/Batch-Kontext), nicht FLS.
- **Blast Radius:** Nur SCRUM445DiscountApprovalTest + SCRUM445DiscountFlsTest (+ tests/e2e/SCRUM-445-*.spec.ts)
  setzen Discount_in_Pct__c / entscheiden per Picklist. Andere Klassen referenzieren die Felder nur in PS-Grants.
  → 445-Tests müssen im selben PR an den neuen Mechanismus angepasst (house rule: geteiltes Verhalten ändern = Tests mitziehen).
- **Playwright-E2E bleibt Tester-Sache** (Test-Artefakt, Role Boundary); mein PR liefert Apex-Tests.
  Im Handoff-Kommentar benennen.
- **Prod Drift Gate:** neue Objekte existieren in Prod bis zum Release nicht → SCRUM509*-Tests compilen in Prod rot.
  Mechanismus: ci/prod-known-test-failures.txt (Format `<TestClass>.<method>  <ticket>  <reason>`).
  Beim CI-Verlauf prüfen, ob Einträge nötig sind (gh run watch / annotations).
- **addError + DML im before-Trigger:** Persistenz der Auto-Anlage trotz addError ist UNGEklärt —
  AC12-Test misst es (Anfrage nach fehlgeschlagenem Won-Update per SOQL prüfen). Fallback falls Rollback:
  Konvergenz über nächsten Save (Regel „uncovered discount → create request" läuft bei jedem Update).
- **ListView Current-User-Filter:** Token für „Current_Approver__c = aktueller User" noch unklar
  (My_Discount_Requests kann filterScope=Mine nutzen). Vor Commit an Org-Retrieve verifizieren, nicht raten.
- Org-Setup (Design §Org-Setup-Schritte): Config-Singleton + Base-Band + PS-Zuweisungen +
  System.schedule('DiscountApprovalEscalation', ...) + LWC-Platzierung = Org-Schritte mit Read-back im Handoff.

## Validate-Rejections (gemessen 2026-12-06, je ein Durchlauf)

- sharingModel-Enum hier nur `Private` / `ReadWrite` / `ControlledByParent` im Repo — `PublicReadOnly` wird abgelehnt. Transparenz trotzdem via PS viewAllRecords (house rule).
- Required-Lookups brauchen deleteConstraint; ABER User-Lookups nehmen Weder Restrict noch Cascade an → required=false + Pflicht-Check im Guard-Trigger (Delegation). Objekt-Lookups: Restrict (Historie überlebt).
- `$USER.Id` in ListView-Filter: "only allowed in Mobile Configuration Filters" → Pending-Approver-View in ListView-Metadata NICHT möglich; View heißt jetzt Pending_Discount_Approvals (nur Status-Filter); Approver-Queue = LWC/Record-Page, Deviation im Handoff benennen.
- Layout: CreatedDate nicht nutzbar. ListView-Spalte `Obj__c.Name` lost nicht auf (Name-Spalte bei Custom-Object-Views weggelassen); prefixed Custom-Field-Spalten lost auf.
- PS: fieldPermissions auf REQUIRED-Feldern nicht deploybar ("You cannot deploy to a required field"); ModifyAll hängt von allowDelete ab; objectPermissions gruppiert halten; description ≤255 (auch ValRule).
- Share-Objekt: `<Object>__Share` (Discount_Request__Share falsch).
- `Date.dayOfWeek()` existiert laut Compiler NICHT → Zeller-Kongruenz in DiscountApprovalService.isWeekend.
- Test-Reihenfolge (house 442/445): setup DML (User, PSA) strikt zuerst, dann non-setup (Account, CMOM, Config, Band), Business unter runAs; Account-Insert INSIDE runAs direkt vor Opportunity (house 440).
- Config-Singleton-Kollisions-Lösung: ConfigGuard überspringt in Test.isRunningTest(); getConfig nimmt ORDER BY CreatedDate DESC LIMIT 1 → Test-Config (neueste) gewinnt, Prod-Singleton unverwechselbar. Org-Setup-Singleton bleibt für Live-Feature.
- **Org-Drift Test-Org (nicht mein Baustein):** Account.Contacts_Without_Mark__c fehlt in Org, obwohl in origin/master → ContactLeftGuardTrigger rot bei JEDEM Contact-Insert in Tests (SCRUM410 lief rot ohne mein Paket). Meine Tests inserten KEINE Contacts. In Handoff/Jira benennen.
- orgFixturePair() (445-Tests) verlangt exakt 2 Org-User mit allen drei 445-PS — für 509-Tests NICHT verwenden, eigene User anlegen.

## Status

- [x] Phase 1: 5 Objekte + Felder + Tabs + Discount_Reason__c + ValRule No_Won_Without_Approval active=false
- [ ] Phase 2: Apex (Service, Handler-Rewrite, Trigger, Guard-Trigger, Scheduler+Batch, Controller, LWC)
- [ ] Phase 3: PS (5 neu + Manager-PS Edit=false), Layouts, ListViews, Manifest
- [ ] Phase 4: Tests (SCRUM509DiscountApprovalTest, SCRUM509DiscountFlsTest, 445-Tests anpassen)
- [ ] Phase 5: validate + deploy Test-Org + Org-Setup + Read-backs
- [ ] Phase 6: push, PR, Jira-Handoff (comment/assign/column/ping)

## MIXED_DML_OPERATION — gemessen 2026-12-06 (RunLocalTests-Kontext)

- `sf apex run test` OHNE `-l` defaulted auf **RunLocalTests** (CLI-Help) — und
  RunLocalTests erzwingt in dieser Org MIXED_DML, RunSpecifiedTests NICHT
  (Deploy-Testphase: 21/29 gruen, keine MIXED_DML-Fehler; gleicher Code als
  RunLocalTests: 20/29 rot mit MIXED_DML).
- Exakte Fehlermeldung (ApexTestResult, Run 05mWU000002fqKrYAI):
  "DML operation on setup object is not permitted after you have updated a non-setup
  object (or vice versa): DiscountApprovalManager__c, original object:
  PermissionSetAssignment"
- HOUSE-REGEL (master, SCRUM445DiscountApprovalTest Zeile 53-58, 'SCRUM-442 Cause E',
  dort ebenfalls gemessen): **Ein CMOM-Insert (DiscountApprovalManager__c) darf KEINE
  PSA-Insert (PermissionSetAssignment) in derselben Transaktion teilen — in REICHER
  ORDNUNG.** Deshalb nutzen die master-CMOM-Methoden `existingUser`/`existingCloser`
  (bestehende Org-User per Query, NULL User/PSA-DML).
- Konsequenz fuer diesen Branch: Die 509/445-Anpassungen haben mkUser+grantPS+
  mkConfig/mkBand (intern je mkOpsUser = User+PSA-Insert) + mapRep (CMOM) in eine
  Transaktion gesteckt -> MIXED_DML unter RunLocalTests. CI-Test-Org-Job laeuft aber
  mit RunSpecifiedTests (ci.yml Z210: geaenderte Klassen -> RunSpecifiedTests), dort
  wird die Regel NICHT erzwungen. Der Prod-Drift-Gate (ci.yml Z371) laeuft
  RunLocalTests gegen Prod — dort koennte es rot werden (dann entscheiden:
  Refactor auf vorab provisionierte Org-User vs. known-failure-Eintrag).
- Fix-Optionen falls noetig: (a) 509-PS per Org-Setup-Step an bestehende Test-User
  zuweisen (Deploy-Ne-Assign ohnehin Pflicht), Tests nutzen existingUser-Pattern —
  null User/PSA-DML in Tests; (b) grantPS aus CMOM-Methoden entfernen.
- PricebookEntry.ProductCode ist NICHT writeable (Compile-Fehler, gemessen) —
  Produkt als Product2Id anlegen.
- Test-Org hat KEIN Standard-Pricebook (IsStandard-Query = 0 Zeilen, gemessen).


## Cause-E-Fix: @testSetup-Fixture-Konversion (2026-12-06, Umsetzung)

- Alle vier Testklassen: User+PSA-Insert aus den Testmethoden in `@testSetup` verlagert
  (eigene Transaktion, pro Methode zurueckgerollt; im Test-Kontext kein
  LICENSE_LIMIT_EXCEEDED — gemessen: LICENSE_LIMIT_EXCEEDED nur bei ECHTER Org-DML).
- Neuer Helfer `fixtureUser(role)` = Query auf `scr509_<role>@scr509.example.invalid`.
- Config/Band-Fixtures laufen jetzt in `runAs(fixtureUser('ops1'))` (SalesOps-PS aus
  @testSetup) — der Test-Runner hat kein CRUD auf den neuen Objekten.
- 445-Klassen: orgFixturePair-User erhalten die 509-PS als PSA-Ergaenzung in
  @testSetup (test-Kontext); Invariante "Exactly two" bleibt unangetastet, weil keine
  Fixture-User die 445-Dreifach-Kombination (Owner+Manager+System) traegt.
- ac2/ac9 (445) bleiben bei mkUser+grantPS (KEINE CMOM-Inserts → keine Kollision).
- FALLENDE FALLE: Ersetzung von "PSA inserts AFTER"-Kommentar-Bis-mkOpsUser hat
  existingUser/orgFixturePair/grantPS/mapRep verschluckt (Regex startete beim ERSTEN
  Kommentar, Zeile 53, nicht beim zweiten, Zeile ~151). Compile-Fehler
  'Method does not exist ... orgFixturePair' (Deploy 0AfWU00000dipEr0AI). Fix: Restore
  aus HEAD, Ersetzung exakt ab `private static Integer opsSeq = 0;`.
- MERKE: `sf apex run test --synchronous` + mehrere Klassen = Fehler
  'Synchronous test runs can include test methods from only one Apex class'
  (bestaetigt 2026-12-06, proc proc_c7cb63c9905b). Asynchron: `--json` liefert
  `result.testRunId` (707-Prefix), Polling via `sf apex get test -i <707-Id>`.
- Testlauf nach Konversion: 707WU00001YoKUk (Ergebnis siehe Commit-Notizen/Handoff).

## Runde 2: 28/33 gruen — Restfehler-Diagnose (2026-12-06, Lauf 707WU00001YoKUk)

Nach @testSetup-Konversion: 33 Tests, 28 pass (85 %), 5 rot. Alle Diagnosen gemessen:

1. **ac3 (Approved statt Head_Of_Sales):** Approver-PS hatte Config/Band `viewAll=false`
   → Private-OWD-Config (Owner ops1) fr mgr1 unsichtbar → getConfig()=null → b=null →
   Approve-Zweig. FIX: Approver-PS Config/Band viewAll=true. Zusaetzlich: zwei Baender
   mit Min 0 (mkConfig-Basis 15 % + eigenes Band) → resolveBand-Tie nicht deterministisch
   (Basis-Band gewann). FIX ac3/ac9/ac12: Basis-Band nach mkBand loeschen (Guard erlaubt
   es: eigenes Band hat Max leer → Invariante erfuellt; DiscountPolicyBandGuard gelesen).
2. **ac9 (No such column Delegator__c):** SalesOps-PS hatte OBJEKT-Zugriff auf
   Discount_Delegation__c (read+viewAll) aber NULL Feldrechte → im runAs(ops1)-Batch-
   Kontext 'No such column' (house-Regel bestaetigt). FIX: SalesOps + Delegator/Stand_In
   FLS read=true.
3. **PLATFORM-REGEL (gemessen, Deploy 0AfWU00000dipun0AA): PermissionSet-
   fieldPermissions fuer Felder mit `<required>true</required>` werden abgelehnt**
   ('You cannot deploy to a required field') — gilt fuer Start_Date__c/End_Date__c
   (beide required=true im Repo). Evidenz gegen FLS-Bedarf: ac6/ac3 liefen durch die
   Delegation-SOQL OHNE diese Feldrechte (required-Felder seemt FLS-Ausnahme aus).
   → Start/End-Entries wieder entfernt; nur Delegator/Stand_In (required=false) in PS.
4. **ac8 (STANDARD_PRICE_NOT_DEFINED):** Standard-Pricebook EXISTIERT nachweislich
   ('Standard Price Book', 01sWU00000JQ7VyYAL, IsStandard=true) — der Vorbefund
   'IsStandard-Query liefert 0 Zeilen' war FALSCH. FIX: Fixture nutzt Standard-PB,
   PBE mit UseStandardPrice-Default (UnitPrice=100). Feld 'StandardPrice' existiert NICHT
   auf PricebookEntry (Compile-Fehler 0AfWU00000dipun0AA) — Preisfeld ist UnitPrice.
5. **ac12b (Picklist-Edit 'stickte'):** appr traegt 509-Write-PS (nötig fuer decide-
   Writeback: Entry-Create + Opportunity-Edit) → konnte Discount_Approval__c selbst
   setzen. FIX: Negativ-Edit jetzt als fixtureUser('nops1') (nur 445_Discount_Read).
   ARCHITECT-HINWEIS fuer Handoff: Approver-PS allein REICHT fuer decide() nicht
   (Entry-Create/Opportunity-Edit fehlen) — Production-Approvers brauchen Write-PS-Zuweisung.

Testlauf nach Runde 2: 707WU00001YoBoe (Ergebnis s. naechsten Abschnitt/Handoff).
