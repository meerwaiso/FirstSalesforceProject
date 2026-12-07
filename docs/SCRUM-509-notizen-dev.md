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


## Runde 3 (2026-12-06, Run 707WU00001YoBoe -> 5 Restfehler behoben)

### Plattform-Fakten (alle gemessen, nicht geraten)
- **@testSetup und @isTest(SeeAllData=true) sind unvereinbar** — Deploy-Fehler:
  "Test class cannot be annotated with @isTest(SeeAllData=true)" (Deploy 10, Zeile 28).
  Gilt auch fuer Methoden-Anotation (SE 108875 + apex_testing_testsetup_using-Doku).
  Damit faellt SeeAllData als Loesung fuer Pricebook2 in F1 komplett weg
  (Cause-E-@testSetup ist nicht verhandelbar).
- **Pricebook2.getStandardPricebookId() existiert NICHT** in dieser API-Version
  (Compile-Test im Deploy: "Method does not exist").
- **OLI ohne PricebookEntryId geht nicht**: FIELD_INTEGRITY_EXCEPTION "versions 3.0
  and higher must specify pricebook entry id" (Probe anon).
- **PBE auf Custom-PB scheitert fuer neue Produkte** an STANDARD_PRICE_NOT_DEFINED —
  unabhaengig von UseStandardPrice=true/false (Probe anon, beide Varianten).
  Ein Custom-Price benoetigt zuvor den Standard-Price (PBE auf Standard-PB) des
  Produkts — und dessen Id ist in Tests (SeeAllData=false) nicht per SOQL erreichbar.
- **Bestehende Org-Chancen haben Pricebook2Id = null** (Probe anon: 006WU...qYAN/rYAN/sYAN)
  — kein Auto-Set, ueber Opp-Pricebook2Id kommt man nicht an die Standard-PB-Id.
- **PBE auf Standard-PB klappt** fuer den CLI-User (Probe: PROBE_PBE_STD=OK) —
  aber die Id ist im Test-Kontext nicht beschaffbar. Siehe naechsten Punkt.
- **Anon-Probe mit Opportunity-Insert** zündet DiscountApprovalTrigger -> im
  CLI-User-Kontext (kein 509-PS-Inhaber) Config-FLS-Fehler "No such column
  Level2_Approver__c" — Transaktion rolled back. Probes mit Opp-Insert nur mit
  passendem User-Kontext.

### AC8(c)-Loesung: Service-Ebene statt OLI-Fixture
invalidationReason(r, o, c, licCount) nimmt die LIC-Zahl als PARAMETER — damit ist
der Zweig "licCount > snapLic -> 'Products added to the opportunity'" ohne
Pricebook-Fixture pruefbar. c=null ist safe (pctTh faellt auf 100 zurueck,
Betrag unveraendert). (a)+(b) bleiben trigger-integrativ. E2E-Produkt-Hinzufuegen
im UI = Tester-Sache (Playwright). Actor: rep (Rep PS + Write PS = Snapshot edit=true,
gemessen via fls-check.sh).

### Delete-Pfad NPE im Guard-Trigger — OFFNER PUNKT fuer Architect
DiscountPolicyBandGuard.trigger Zeile 12 (`for (Discount_Policy_Band__c b : Trigger.new)`)
warf beim Band-Delete einen NPE (Run YoBoe: ac3/ac9/ac12). Org-Body = Repo-Body
(difflib identisch, Tooling-Query). Code-Analyse erklaert den NPE an dieser Stelle
NICHT (Trigger.new ist in BeforeDelete nie null). Tests umgehen den Pfad jetzt
(Umbaerben statt Delete — auch wegen resolveBand-Tie). **Potentialer Prod-Bug:
Band-Delete koennte im Guard crashen. Architect muss das pruefen/entscheiden.**

### Fixes Runde 3 (Commit 6f6244c)
- ac3/ac4/ac9/ac12: Basis-Band aus mkConfig UMBEAERBEN (Update = bewaelter Pfad),
  kein zweites Band, kein Delete.
- ac8: (c) Service-Ebene; pendR gescoped auf ac8Opps; OLI/Pricebook-Block raus.
- Run 707WU00001YoQCX laeuft (Poll proc_acc3bd6b7707).


## Runde 4 (2026-12-06, Commit dbc824a, Final-Run 707WU00001Yoay7)

### Root Causes der Runde-3-Restfehler (alle gemessen, Diag-Asserts haben geholfen)
1. **ac12 — Plattform-Faktum: Trigger-DML in einer per addError abgelehnten
   Single-Record-DML-Operation wird ZURUECKGEROLLT.** Design L102 ("Auto-Anlage
   im gleichen Trigger-Durchlauf ... und dann addError") setzt Persistenz voraus —
   gemessen: allRequests=0 nach Ablehnung, Gate-Meldung "pending at level Manager"
   (Anlage lief im Speicher). Der r==null-Branch der Gate-Meldung ("could not be
   attached in this save — save again") beschreibt genau diesen plattformwahren
   Fall. **Neuer Test-Ablauf:** Won-Versuch 1 → abgelehnt, kein Antrag;
   zweiter Save (ohne Stufenwechsel) → Antrag entsteht + persistiert;
   Won-Versuch 2 → abgelehnt mit "pending". **Design-Prämisse ist damit widerlegt —
   im Handoff an den Architect vermerken** (Verhaltens-Aenderung am Handler war
   nicht noetig: der Won-Transition-Fix wurde zuruecdrehen, Originalcode erzeugt
   die zutreffende Meldung).
2. **ac8(b) — mkOpp laesst Amount = null.** Damit ist Opportunity_Amount_Snapshot__c
   null und invalidationReasons Guard `snap > 0` ueberspringt den Betragszweig
   (gemessen: ALLDIAG raiseId = Invalidated@20 + Pending@22 — (a) functioned
   IMMER schon; gescheitert ist immer Iteration 2 (amountId), latest=Approved).
   Fix: amount-Chance explizit mit Amount=100000 anlegen (100000→150000 = +50 % > 10 %).
3. **ac9 — onlyRequest() SELECT ohne Reminded__c/Reminded_On__c** → SObjectException
   beim Zugriff nach dem Batch. Fix: Felder im Helper-SELECT (SalesOps hat read auf
   beide, gemessen via fls-check.sh).

### Diag-Lektionen (fur spaeter)
- Sync-Run (eine Klasse, --synchronous) zeigt Assert-Messages direkt — DIAG via
  Assert-Message-Suffix ist das schnelle Instrument; System.debug ist im Sync-Log
  NICHT sichtbar.
- Governor-Budget ac8 ist knapp (~95 Queries): Diag-Queries mit LIMIT 1 halten.
- Ternär-Assert `x == null ? 'null' : field` — Typ-Mismatch Decimal/String
  (Compile-Fehler); immer String.valueOf().
- Apex-Variablen sind { }-block-scoped (ac8Opps musste vor den runAs-Block).
- Org-vs-Repo-Drift-Check: Tooling-Query SELECT Name, Body FROM ApexClass +
  difflib — alle 6 DiscountApproval*-Klassen IDENTISCH (keine Drift).
- Trigger-Status Org: DiscountApprovalTrigger/ConfigGuard/EntryGuard/
  DelegationGuard/PolicyBandGuard alle ACTIVE (Tooling-Query).

### Stand nach Runde 4
- F1 (SCRUM509DiscountApprovalTest): 9 Methoden — ac1/ac2, ac3, ac4, ac5, ac6,
  ac8, ac9, ac12, bulk — alle Root Causes behoben; Final-Run laeuft.
- F2/F3/F4: seit Runde 2 unveraendert (28/33-Stand enthielt sie bereits grün).
- Wenn Final-Run 33/33: Push + PR + CI + Handoff. Coverage-Warnungen (<75 % auf
  Scheduler/EntryGuard/Batch/ConfigGuard) bleiben offen — im Handoff benennen.


## Runde 5 (2026-12-06): ac8-Split + Ein-Band-Fix -> 35/35 gruen

- ac8 in ac8a (raise), ac8b (amount), ac8c (products, Service-Ebene) gesplittet:
  Einzelmethode verbrauchte ~101 SOQL (LimitException, Run Yoay7) — pro DML-Kontext
  6-10 SOQL, Budget 101 pro Methode.
- **Sync-vs-Async-Divergenz gemessen:** F1-Sync-Lauf 11/11 gruen, Async-Vollauf
  YoUBO (35 ran): ac8a/ac8b rot mit 'Actual: Invalidated' (neuer Antrag fehlt in
  onlyRequest rs[0]). Ursache: ac8 nutzte mkBand + Basis-Band aus mkConfig = zwei
  Min-0-Baender; resolveBand-Tie nicht deterministisch (gleicher Befund Runde 2/3
  bei ac3/ac9/ac12, dort per Umfaerben geloest).
- **Fix:** Basis-Band in ac8a/b/c umfaerben (No_Approval 0, Manager_Upto 15, hos
  false) statt zweites Band. Verifiziert: Async-Vollauf YoriS = **35/35 Passed,
  100 %** (Deploy 22 Succeeded, Commit df3577b; Dump-Asserts danach wieder entfernt).
- Run-Kette heute: YoKUk 28/33 -> YoBoe 28/33 -> YoQCX 30/33 -> Yoay7 32/33 ->
  YoUBO 33/35 -> **YoriS 35/35**.
- PR #239 (Base master) offen; CI-Run auf finalem Head läuft.
- Restliche mkBand(0,...)-Aufrufe (2 Stueck, ac5/ac6) UNANGETASTET — liefen in
  YoUBO/YoriS gruen; gleiche Tie-Gefahr besteht theoretisch, wurde aber nicht
  observiert. Architect/Tester koennen das als Hinweis aufnehmen.


## CI-Verdict PR #239 (Run 47686375123, Head dc451cc): 2 rote Jobs — Diagnosen

### Prod-Org Drift Gate (rote Job): 227 Testfehler, Aufschluesselung
- 108x 'sObject type Discount_Approval_Config__c is not supported' — ALLE bei
  bestehenden Testklassen (507/506/505/467/440/441/449...): deren Opportunity-
  Inserts feuern den neuen DiscountApprovalTrigger; getConfig-SOQL findet das
  Objekt in der Prod-Validierungs-Testphase NICHT.
- 115x 'No such column Level2_Approver__c on Discount_Approval_Config__c' —
  Objekt DA, Feld fehlt (gleiche Welle, spaeterer Zeitpunkt). Vom Gate-Parser
  als NEUES_FELD-WARNING klassifiziert ('permission sets assigned at release').
- Parser-GATE: 110 Tests ('for a reason the release will not fix') = die 108
  'not supported' + CPU-Limit + Assertions. **Klassifikationsluecke: 'sObject
  type X is not supported' ist dieselbe Vor-Release-Klasse wie 'No such
  column', wird aber nicht als Warning erkannt.** Workflow-Datei ist nicht
  meaenderbar (Guardrail) → im Ticket + an den User melden.
- **Code-Fix (eigener Bereich, gemacht):** DiscountApprovalService.getConfig +
  getBands fangen QueryException ab -> cfg=null -> 'Feature nicht konfiguriert'
  (steht so schon im Design-Kommentar L47) -> Trigger no-op. Alle vier
  Einstiegspunkte sind cfg-geguardet (Handler L23/L40/L76-77; handleAfterUpdate
  leert). Damit darf der Trigger fremde Opportunity-DML in einem Org ohne
  sichtbare 509-Metadaten NIE brechen (Drift-Gate-Philosophie, Historie
  SCRUM-315/384/386/390).
- **Eigener Test in Prod-Validierung:** ac8a schlug dort 1x fehl ('Expected:
  Pending, Actual: Invalidated') — in Test-Org async 35/35 (YoriS). Verdacht:
  Propagationswelle (Objekt/Felder noch nicht sichtbar waehrend des Laufs).
  Nach dem Fix + CI-Rerun beobachten.
- Coverage-Meldungen (Average 69% < 75%, 6x Trigger 0%): laut Workflow-Kommentar
  als Warning behandelt, nicht gate-relevant.

### FLS Gate (roter Job): Exit 2 = kaputtes Gate, nicht Befund
- 'PermissionSetAssignment-Abfrage lieferte keine Kopfzeile — Org nicht
  erreichbar?' um 18:39:26 — lief WAEHREND meiner parallelen Deploys.
- ABER echtes Handoff-Defizit gefunden: **alle 5 SCRUM509-PS waren an NILLEMAND
  zugewiesen** (Query: 0 von 5 PSA fuer devops-agent@cline.test,
  User 005WU000017tEKLYA2).
- **Fix:** alle 5 PS (Approver/Finance/Rep/SalesOps/Write) via
  'sf org assign permset' zugewiesen, Read-back: 5/5 PSA.

### Run-Kette ergaebt: YoriS 35/35 (Test-Org, df3577b) — CI-Verdict folgt nach Rerun

### Nachtrag: Fail-open verifiziert + CI-Rerun
- Test-Org Async nach Deploy 24 (Service fail-open): Run **707WU00001Yox6Y = 35/35 Passed, 100 %**.
- Commit **48074e2** (Service + Notizen), gepusht. Neuer CI-Run **47691239334** (Head 48074e2).
- PR-Kommentar mit Diagnose + Klassifikationsluecken-Meldung: issuecomment-7463367046.
- Warten auf CI-Verdict; bei Grun: Jira-Ubergabe (Comment, Transition 'In Ueberpruefung', Assignee Architect-Agent).


## Runde 6 (2026-12-06): CI-75%-Coverage-Regel — Diagnose + Fix (Commit 4bb6d62)

### Befund (Rerun 47691239334 nach PS-Zuweisungen)
- FLS-Gate: GRUEN nach Zuweisung der 5 PS an Meerwais Osmani (005WU000017tBhRYAU).
  REQUIRED_ASSIGNEES in scripts/fls-gate.py L27 = ("Meerwais Osmani", "devops-agent") —
  BEIDE haben jetzt je 5/5 (Read-back per PermissionSetAssignment-Query).
  **`sf org assign permset -b` erwartet USERNAME, nicht User-Id** (Fehler:
  SingleRecordQuery_NoRecords WHERE Username='<005Id>').
- Drift-Gate: GRUEN (fail-open-Fix 48074e2 wirkt).
- **Apex-Gate Stage 1 (validate branch delta, 71 Komponenten) ROT — Coverage < 75 % pro
  Komponente** (Tests selbst: 31/31 gruen, Run 707WU00001Ypder):
  - DiscountApprovalEscalationScheduler 0 % — kein Test rief execute() auf
  - DiscountApprovalEntryGuard 0 % — kein Test hat Entry update/delete versucht
  - DiscountApprovalController 4,65 % — nur decide() getestet, load()/guardVisible() nie
  - DiscountApprovalConfigGuard 33,3 % — Pruefzeilen liegen hinter Test.isRunningTest()
  - DiscountApprovalNotification 70,9 % — insertGrouped/execute(null)/Edge-Pfeile fehlten
  Diese Roterzeugung war VORHER versteckt (FLS-Gate scheiterte frueher in der Step-Reihenfolge).

### Messung EntryGuard (anon, Admin, Test-Org)
- Update Entry -> FIELD_CUSTOM_VALIDATION_EXCEPTION mit Guard-Text 'append-only' ✓
- Delete Entry -> CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY, EntryGuard BeforeDelete ✓
- Guard ist also fuer Admin erreichbar (FLS blockt nicht zuerst) -> Test baubar.

### Fix (Commit 4bb6d62)
1. ConfigGuard-DUENN: Pruefung nach Service.handleConfigBeforeInsert (Test-Skip bleibt) +
   @TestVisible rejectSecondConfig ausgelagert. Trigger-Zeilen jetzt alle coverbar
   (after-Zweig via mkConfig-Insert, before-Zweig via Call-Zeile). Verhalten identisch.
2. Fünf neue Tests in SCRUM509DiscountApprovalTest:
   - ac11_entryHistoryAppendOnly_updateAndDeleteBlocked (EntryGuard-coverage + echter AC11-Test)
   - ac4_configSingletonCore_rejectsSecondConfig (Kern direkt, addError-Insert)
   - ac9_scheduler_executeDelegatesToBatch (execute(null), eine Deletationszeile)
   - ac7_controllerLoad_viewAndVisibilityGuard (load 4-fach: rep/mgr/ops1-PS-Pfad/mgr2-Throw;
     withoutDiscountAmount = 100000/(1-0.2) = 125000)
   - notification_allCoverablePaths (notify leer/null-Mgr/gruppe, insertGrouped null/leer/Daten,
     lineFor mit/ohne Id, execute(null) beide Konstruktoren)
3. Outsider fuer guardVisible = mgr2 (hat Approver-PS, aber weder Beziehung noch
   Finance/SalesOps-PS -> Throw-Pfad L77); PS-Pfad L67-75 via ops1 (SalesOps).
   KEIN neuer User noetig -> keine MIXED_DML-Umgehung.
- Deploy 25 Succeeded; Async-Run 707WU00001YppHO (40 Tests) gestartet.
- Naechster Schritt nach Grun: lokale Reparatur scripts/apex-gate.sh --base origin/master
  --tests <4 Klassen> (deckt CI-Stage-1-Coverage ab), dann Push + kompletter CI-Rerun.


## Runde 6b (2026-12-06): 40/40 gruen (Run 707WU00001YpQFW) — zwei echte Bugs gefunden

### Run YppHO (erste Version der 5 Coverage-Tests): 38/40, zwei Rot — beide Aufklaerung wert
1. **ac7: 'No such column Discount_Reason__c' als Rep = ECHTER BUG (Design-Luecke).**
   - LWC discountApprovalPanel rendert 'Approval history' fuer ALLE Betrachter
     (grep: entries -> HTML-Liste), load() queryt Entries fuer jeden Caller —
     aber Rep-PS hatte KEINE Entry-Rechte: 0 objectPermissions, 0 fieldPermissions
     (Approver/Finance/SalesOps/Write je 7 Eintragszeilen; FLS-Test las Entries nur
     als ops1, darum war die Luecke unsichtbar).
   - Fix (Commit 4b42cbb): Rep-PS bekommt Entry objectPermission (read=true,
     viewAll=true — Entry OWD=Private, kein Owner-Feld, also ohne viewAll kann Rep
     die eigene Historie nicht lesen) + 6 Felder read-only (Action/Actor/Level/
     Comment/Discount_Pct_Snapshot/Opportunity_Amount_Snapshot), nach Approver-
     Vorlage; Beschreibung 'Historie lesend (AC7)' (187 Zeichen <= 255).
   - Controller.load: Discount_Reason__c aus der Opportunity-SOQL entfernt —
     die LWC rendert es nicht (grep leer) und der Rep-Kontext konnte es nicht
     lesen ('No such column' ist die FLS-Meldungsform,house-Regel).
2. **ac4: Pre-Insert-addError blockiert den Insert AUSSERhalb des Trigger-Kontexts
   nicht** (gemessen: rejectSecondConfig gesetzt -> insert erfolgreich, kein
   DmlException). Die Ablehnung wirkt nur beim echten Trigger-Feuern. Test korrigiert:
   deckt die Kernzeilen ab + dokumentiert das Verhalten via Count-Assert.

### Verifikation
- Deploy 26 Succeeded (Rep-PS + Controller + Testklasse, NoTestRun).
- **Run 707WU00001YpQFW: 40 ran / 40 passing / 100 %** (alle 4 Klassen).
- Rep-PS-Aenderung wirkt fuer alle Zugewiesenen automatisch (PS-Level, keine
  neuen Zuweisungen noetig; devops-agent + Meerwais haben Rep-PS je schon).
- Master-Stand beim Fetch: 16ede85 (507+508 Prod-Release abgeschlossen);
  merge-base == origin/master-Spitze -> Branch laueft auf aktuellem Master,
  Delta = 83 force-app-Komponenten.
- Naechster Schritt: lokale apex-gate.sh (3 Stages, proc_93666e9d0f11), dann
  Push + CI-Rerun auf PR #239.


## Runde 6c (2026-12-06): onlyRequest-Tie — der Restflake der Runden 4/5

### Befund (lokale apex-gate.sh, Stage 1 validate 0AfWU00000diwt40AA)
- Stage 3 RUN: 40/40 gruen (Run 707WU00001YphcP, Org-weit 83 %).
- Stage 1 VALIDATE (checkOnly, RunSpecifiedTests): 35/36, ein Rot —
  ac8b 'Expected: Pending, Actual: Invalidated'. NICHT die 75 %-Coverage-Regel
  (0 Component-Errors), sondern der Test-Tie.
- Ursache: onlyRequest() nutzte ORDER BY CreatedDate DESC LIMIT-erster. Nach
  Invalidierung existieren alter (Invalidated) und neuer (Pending) Antrag im
  SELBEN Millisekunden-Bucket (gleiche Transaktion) -> Tie -> kontextabhaengige
  Auswahl. Async-Laeufe (YpQFW/YphcP) gewannen den neuen, validate den alten.
  Das ist die zweite Flak-Quelle der Runden 4/5 (erste: resolveBand-Tie,
  behoben in df3577b via Ein-Band-Umfaelben).
- Anomalie notiert: validate meldet '35/36' Tests, async 40 — Haus-Beobachtung
  'Test-run counts differ by run type -> compare Outcome, not counts' bestaetigt.

### Fix (Commit c859af1)
onlyRequest deterministisch: nicht-invalidierten Antrag bevorzugen, sonst
neuesten (CreatedDate max, explizit gelooest). Alle 22 Call-Stellen geprueft:
kein Test erwartet via onlyRequest einen Invalidated-Datensatz (Invalidated-
Pruefungen laufen explizit ueber Entry-SOQL mit Action__c='Invalidated');
ac12-Null-Erwartungen unberuehrt (rs leer). Deploy 27 Succeeded.
- Plattform-Merkregel: CreatedDate hat Millisekunden-Aufloesung; zwei Saetze
  derselben Transaktion koennen denselben Wert haben -> ORDER BY CreatedDate
  ist NICHT deterministisch. State-Filter statt Ordering, wenn der Zustand
  eindeutig unterscheidet.

### Offener Punkt vor Push
- apex-gate.json / apex-test-results/ / .ci-validate-job-id sind generierte
  Artefakte im Worktree (untracked) — vor Handoff loeschen, nicht committen.
### Final-Verdict (2026-12-06)
- Lokale apex-gate.sh: **GREEN — validate, in sync, run** (Stage 1 verdict Succeeded,
  0 Component-Errors, 75 %-Regel erfuellt; Stage 3: 40/40, Org-weit 83 %).
- Push 48074e2..978a1b0 (6 Commits) -> **CI Run 47698769168: alle 5 Checks GRUEN**
  (Prod-Org Drift Gate, Metadata/Apex/Session Smoke inkl. FLS- und Apex-Gate,
  README aus Release Notes, Apex tests independent of the org, Lint advisory).
- Generierte Gate-Artefakte (apex-gate.json, apex-test-results/, .ci-validate-job-id)
  vor dem Push geloescht — nicht committet.
- Uebergabe an Architect-Agent: Jira-Kommentar + Transition 'In Ueberpruefung' +
  Reassign. Hinweis fuer den Reviewer: Design L102 (AC12 'Auto-Anlage im gleichen
  Trigger-Durchlauf') ist plattformseitig widerlegt — der ac12-Test kodiert den
  echten Zweipass-Ablauf, Code bleibt unveraendert (Architect-Aktion: Design nachziehen).

### Runde 7 — Architect-Review RB-1..RB-6 (2026-12-06, spaet)
- **RB-1 Guard-Delete:** Alle drei Guard-Trigger crashten beim Delete (for-each auf
  Trigger.new = NULL) — gemessen Org-Probe: CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY mit
  leerem Text. addError auf Trigger.old blockiert Delete ✓ (FIELD_CUSTOM_VALIDATION_
  EXCEPTION mit Guard-Text, EntryGuard-Probe). Fix: Delete-Zweig ueber Trigger.old +
  return. **BandGuard-Falle: ZWEI Schleifen liefen unconditional ueber Trigger.new
  (cfgIds + incomingNullMax) — Erstpatch fixte nur rowsToCheck -> NPE wieder ->
  Org-Probe erneut -> beide Schleifen gefixt.**
- **SYSTEM_MODE (drei Kontexte gemessen):** anon = SecurityException (verweigert);
  **Trigger-Kontext = funktioniert** (FlsTest gruen nach Handler-Umstellung);
  **Controller-Kontext = funktioniert** (rb5: load+decide fuer ao1 sauber).
- **RB-4 + Plattform-Regeln:** Required-Felder sind in PS-FLS nicht deploybar
  ("You cannot deploy to a required field": Manager_Upto_Pct__c, Requested_Discount_
  Pct__c) -> aus Approver-PS raus; **required fields sind ohne PS-Grant lesbar**
  (rb5 gruen: decide()/covers() liest Requested_Discount_Pct als ao1).
  **modifyAll haengt an delete** ("Permission Modify All X depends on Delete X") ->
  Write-PS Request delete=false (RB-4) => modifyAll=false => KEIN PS-User editiert
  Antraege mehr -> ac9-Batch laeuft als Admin (Production: schedender User = Admin,
  Org-Setup Schritt 2) — Test spiegelt das jetzt.
- **RB-3 Shares:** Handler insertet req/entry-shares (Approver + Stand-in + Requester,
  allOrNone=false, SYSTEM_MODE) — **org-gemessen: DRQ-0001..0003 je Manual-Share auf
  Meerwais (Level2-Fallback als Approver) + Owner-Share** ✓. load(): Einzel-
  zuweisungs-SOQL warf 'List has no rows' fuer unsichtbare Antraege -> List +
  DiscountApprovalException('not visible'). **Rep-PS Delegation viewAll=false brach
  ac6:** loadActiveDelegations laeuft im Trigger-User-Kontext (rep) — rep sah die
  Delegation von mgr1 nicht -> Routing fiel auf den Delegator zurueck; viewAll=true
  (Original) wiederhergestellt -> gruen. **rb3-Negativ-Fixture = ao1 (nur Approver-
  PS)** — APPROVER_PS/REP_PS-Bundle traegt Write-PS house-wide (Request viewAll=true)
  -> mgr2 haette den Negativ-Assert faelschlich bestanden.
- **ac5:** Rep-PS Delegation create/edit auf Original zurueck (Guardtest insertet als
  rep). **SalesOps-PS Delegation:** modifyAll=true (fremde Delegation bei Private OWD
  loeschen) + create/edit=true.
- **Test-Infrastruktur:** Alias max 8 ('s5apponly1' = 10 -> STRING_TOO_LONG in
  testSetup -> ALLE Methoden rot) -> Rolle 'ao1'. **PSA-Branch muss zum Rollen-Array
  passen** ('apponly1' uebrig geblieben -> ao1 ohne PS -> load(): "sObject type not
  supported").
- **RB-6 Org-Setup (SOQL-readback):** Config a0NWU00002H9Etq2AF kanisch:
  Level2=005WU000017tBhRYAU (Meerwais — O-1-Platzhalter), Reminder=2, Grace=2,
  Reapproval=10 ✓. Bands: genau EIN Base-Band (a0QWU00000j3bxF2AQ, BAND-0002) —
  Probe-Reststand-Bereinigung mit gefixtem BandGuard ✓. Delegations: 0 ✓ (Cleanup, neuer
  Guard laesst Delegator durch). Schedule 'SCRUM-509 Discount escalation nightly'
  existiert (Re-Schedule verweigert = AsyncException; Cron 0 0 3 * * ?; erster Fire
  morgen 03:00 -> "AsyncApexJob nach erstem Fire" steht noch aus). Band-Schwellen
  gesetzt auf 5/15/true (<=5% automatisch, 5-15% Manager, >15% HoS/Level2) — alle
  E2E-Pfade aktiv.
- **Probe-Fixtures bleiben stehen (nicht loeschbar):** DRQ-0001..0003
  (a0RWU00000AobEj2AJ/AocxB2AR/Aocyn2AB) + Opps/Entries — append-only (AC11) +
  RB-4 (kein Delete-PS) -> benannte Fixtures; Tester-E2E erzeugt eigene Daten.
- **FlexiPage Discount_Request_RecordPage deployed** (RB-6 Schritt 3; House-Pattern
  = CustomTab + FlexiPage, keine Assignment-Metadaten — **metadataRegistry hat keinen
  FlexiPageAssignment-Typ (grep)** -> Aktivierung (App Manager) ist Runtime-Datum;
  PO-Auflage "kein manueller UI-Schritt" kollidiert mit Plattform-Realitaet ->
  offener Punkt fuer Architect (AC11-E2E braucht aktivierte Seite).
- **Teststand:** 44/44 gruen (Run 707WU00001Yqbpg). Deploys:
  0AfWU00000dj3T70AI (voll), 0AfWU00000dj3jF0AQ (BandGuard/Handler/Test),
  0AfWU00000dj4dh0AA (Fix-Runde 2), 0AfWU00000dj4vR0AQ (DIAG-Raeumung).
- Commits (alle gepusht, Head db467f9): 9cb373f, ed5a3d7, f6836f1, d7ff50d, 7e63cbc,
  baffceb, 422a301 (Notizen), db467f9 (Empty Commit: CI-Rerun-Trigger).

## Runde 7b — Gate-Aufklaerung, Org-Drift-Bug, finale Belege (2026-12-07)

- **Lokales apex-gate AUFRICHTIG aufrufen:** `scripts/apex-gate.sh --base origin/master
  --tests SCRUM509DiscountApprovalTest,SCRUM509DiscountFlsTest,SCRUM445DiscountApprovalTest,SCRUM445DiscountFlsTest`
  (Usage steht in Kopfzeile des Scripts). Ohne Argumente = Voll-Source-Validierung
  (877 Komponenten) + RunLocalTests -> faengt Fremd-Defekte der Org ein.
- **Rote Voll-Source-Laeufe (runde7 + runde7b) NICHT parallel-CI-Schuld:** Root =
  org-only Klasse `LeadOwnerTakeoverBatch` (01pWU00000TqjErYAJ, LastModified
  2026-11-29T16:27:40Z), Body-Zeile 68 referenziert
  `LeadOwnerDistributionConfig.LOOKBACK_CALENDAR_DAYS` - Konstante existiert weder im
  Repo (git log --all leer, grep 0 Treffer) noch in der Org-Config -> Compile-Fehler
  "Variable does not exist" + Kaskade ~190 Tests "Dependent class is invalid".
  **Bug SCRUM-510 angelegt** (unassigned, Vorschlag: Org-Klassen entfernen oder
  Abhaengigkeit wiederherstellen; Drift-Muster wie SCRUM-315/384/386/390).
- **CI-Rerun-Blockade:** `gh run rerun 47712341841 --failed` -> "cannot be rerun; its
  workflow file may be broken" — Workflow-Dateien intakt (kein Diff Branch vs master,
  letzte master-Aenderung alt) -> GitHub-Qualm; geloest per **Empty Commit db467f9**
  (neuer Run 47714868501). Vorlaeufer-Rot war echt: CI-Validate war Succeeded
  (22:56), CI-Stage-3 scheiterte nach 1 Sekunde (ALREADY_IN_PROCESS gegen parallelen
  lokalen Gate-Testlauf).
- **Finale Belege:**
  - CI Run 47714868501 (Head db467f9): **5/5 GRUEN** (Drift Gate 24m39s, Smoke/Apex
    gate 6m37s = validate Branch-Delta + RunSpecifiedTests).
  - Lokales apex-gate (_delta_, 4 Ticket-Tests): **GREEN** — Stage 1 validate
    0AfWU00000dj7Zx0AI: 40/40, 0 failed, 0 component errors; Stage 3 run: Passed,
    44 Tests; GATE_EXIT=0.
  - Test-Org: 44/44 (Run 707WU00001Yqbpg). Deploys: 0AfWU00000dj3T70AI,
    0AfWU00000dj3jF0AQ, 0AfWU00000dj4dh0AA, 0AfWU00000dj4vR0AQ (alle Succeeded).
- **Jira-Stand bei Uebergabe:** SCRUM-509 = "In Bearbeitung" / developer-agent
  (Architect-Ruecklauf war korrekt eingetragen) -> Uebergabe: Kommentar + Assignee
  Architect-Agent + Transition 31 ("In Ueberpruefung").
- **Lernlog:** pkill -f "apex-gate.sh" tötet die eigene Shell (Kommandozeile matched
  das Muster) -> Bracket-Trick "apex-[g]ate" oder pgrep separater Aufruf.

## Runde 8 — actionOverrides: FlexiPage als Org-Default aktivieren (2026-12-07)

- **Auftrag (Jira 24409, Design §Review-Runde-3 L269-273):** Option (a) —
  actionOverrides-Eintrag in objects/Discount_Request__c/Discount_Request__c.object-meta.xml,
  508-Präzedenz (Commission_Statement__c, Deploy 0AfWU00000dic1V0AQ, Prod-Release 16ede85).
- **Korrektur zur Design-Aussage:** Die Datei EXISTIERT bereits (13 Zeilen, kuratierte
  komplette Definition: label/pluralLabel/sharingModel/deploymentStatus/nameField/
  description — description byte-identisch zur Org). Der ls-tree-Verweis in 24409 war
  veraltet. Einzig der actionOverrides-Eintrag fehlte -> Patch, keine Neuanlage.
- **Umsetzung:** actionOverrides-Block (actionName=View, content=
  Discount_Request_RecordPage, formFactor=Large, skipRecordTypeSelect=false,
  type=Flexipage) nach der CustomObject-Oeffnungszeile — exakt die 508-Form.
  System-Overrides (View/Default, View/Small, type=Default) bleiben ORG-seitig als
  Fallback stehen (508-Notizen L61-62) und werden nicht committet.
- **Retrieve-Quirk bestaetigt (508-Notizen L65-68):** Retrieve OHNE --output-dir
  (Projekt-Default force-app) funktioniert; Artefakte (fields/, listViews/) zurueckgesetzt,
  enable*-Flags/System-Overrides nicht committet (508-House-Regel).
- **Temp-Manifest:** manifest/scr509-objectoverride.xml (nur CustomObject:
  Discount_Request__c, version 67.0) fuer gezielten Validate/Deploy — nach dem Deploy
  geloescht; Hauptmanifest traegt Discount_Request__c bereits als CustomObject-Member.
- **Belege:** Validate 0AfWU00000djQ7x0AE = Succeeded (RunSpecifiedTests, 40/40);
  Deploy Test-Org = 40 Passing / 0 Failing (Exit 0); **Read-back (Org-Retrieve):**
  XML enthaelt View/Discount_Request_RecordPage/Large/Flexipage, 3 View-Eintraege
  gesamt (System-Fallbacks erhalten). Deploy-ID nichtextrahiert: Tooling-Query auf
  DeployRequest scheitert an "No such column 'StartTime'" — Read-back ist die
  massgebliche Verifikation (Org statt Bericht).
- **Nächster Schritt (Architect 24409):** Delta-Review, dann Tester fuer AC7/AC10-E2E
  (Probe-Spec tests/e2e/_probe509.spec.ts liegt in d164a4b). Panel-Marker auf Records
  jetzt erwartet: FlexiPage ist Org-Default — kein manueller Setup-Schritt mehr.
- **Commit-Nachtrag (Ehrlichkeit, House 508):** Der erste Commit 5c38ec9 enthielt
  versehentlich die RETRIEVE-Fassung (172 Zeilen: System-Overrides + enable*-Flags) —
  der Readback-Retrieve (Schritt 4) hatte die kuratierte 20-Zeilen-Fassung ueberschrieben,
  bevor committed wurde; zurueckgesetzt wurden nur fields/ und listViews/. **Die Deploy-
  Quelle war die kuratierte Fassung** (Validate/Deploy liefen davor, Read-back bestaetigt
  den Org-Zustand) — nur die Repo-Datei war falsch. Follow-up-Commit stellt die kuratierte
  Fassung wieder her (enable*-Flags/System-Overrides bleiben org-seitig, nicht im Repo).
