# SCRUM-564 Notizen (Architect) — gehärtete Befunde

- Survey: origin/master @ 5aa13b7 (25.12.2026). Shared Checkout stand auf feature/SCRUM-424 mit fremden Dateien — nicht angefasst, eigener Worktree unter scratch/wt-564.
- Absence__c: Obj exists in Test-Org (2 Saetze) UND Prod-Org (Tabelle da, 0 Saetze) — gemessen via `sf data query "SELECT Count() FROM Absence__c"` je Org. Objekt liegt NICHT im Repo (org-only, seit SCRUM-457) → nur lesen, nie re-deployen. Felder aus AbsenceSyncHandler.cls: Absent_User__c, Deputy__c, Start__c, End__c.
- Product2 in Test-Org: 26 Saetze (gemessen 25.12.) → Lookup taugt fuer Scope-Filter.
- Serial uniqueness Haus-Pattern: Demo_Devic__c.Serial_Number__c hat `<unique>true</unique>` + Guard-Klasse (SCRUM-468) — verifiziert per field-meta.xml.
- Working-days Haus-Pattern: CaseReminderService ADR-2 = Mo-Fr, KEIN Feiertag/BusinessHours; ReferenzanfrageService.workingDaysSince = zaehlt Werktage. Feiertag__c existiert im Repo, wird aber nicht ausgewertet.
- Self-approval Haus-Pattern: DiscountApprovalService Z.467: `Current_Approver__c == Requested_By__c` → Exception. Approver-Rolle via Config; hier neu: PS-Mitgliedschaft (SCRUM-467-Befund: Rollen sind unassigned, Diskriminator = PS).
- Mail-Limits Haus-Pattern: RealignmentNotify — sendEmail ≤10/Transaktion, ≤100 To, getEmailInvocations()-Check, Queueable-Chunks.
- Manager-Eskalation Haus-Pattern: ReferenzEscalationBatch → User.ManagerId, Fallback ohne Manager = Log.
- Text-Formula-Felder: OHNE `<length>` (Deploy verweigert, SCRUM-394 verifiziert).
- FLS-Fallback 459/505: Trigger-DML laeuft im FLS-Modus des agierenden Users → jede PS, die einen Schreibpfad feuern kann, braucht Edit-FLS auf jedem geschriebenen Feld (auch required=false-Lookups, SCRUM-550-Befund).
- Jira: transition-ID fuer "In Bearbeitung" = 21 (SCRUM-Board). Assignee-String: developer-agent.
- Offene Defaults im Design: Q1 QM+Sales, Q2 Rolle via PS, Q3 Mo-Fr, Q4 zwei Stufen; O-2 Move-Alt-Kunde bleibt Open; O-6 Service liest keine fremden Statements.
## Developer-Notizen (SCRUM-564 Implementierung)

- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-564, Branch feature/SCRUM-564-product-recall (von 9c2d2fa).
- DESIGN-KONFLIKT (gemessen, Repo-Beweis): MD-Kinder koennen NICHT Private sein — alle 7 MD-Kinder-Objekte im Repo sind ControlledByParent (grep sharingModel). Design will aber Private fuer RCT/RRS (sensitive Personendaten, O-6).
  -> LOESUNG (Implementierung): RCT.Recall_Customer__c und RRS.Affected_Device__c als LOOKUP (required=true) statt MD, OWD Private bleibt so erosbar wie designt. Alles andere wie Design. In Jira-Kommentar an Architect-flagged (Review kann ablehnen).
- OWD-Enums in object-meta (verifiziert via Repo + Metadata-Doku): Read = Public Read Only, Private, ReadWrite, ControlledByParent. 5 Register-Objekte = Read; RCU/ADP/History = ControlledByParent (MD-Kinder von Read-Eltern); RCT/RRS = Private.
- apiVersion 62.0 (alle cls-meta.xml), Meta-Shape: <apiVersion>62.0</apiVersion>.
- Rollup-Summary-Feld: Element heisst summaryForeignKey (NICHT summaryForeignKeyField — write_file-Lintblocker), Operationen: equals/notEqual/lessThan/... (NICHT 'equal'). ZWEI Rollups auf Recall__c mit selbem summaryForeignKey 'Recall__c' (RCU und ADP haben beide ein MD-Feld Recall__c) — Ambiguitaet? Phase-1-Deploy klrt. Fallback: zaehlen im Controller (Aggregate-SOQL).
- Guard-Patterns (verifiziert): Refused save = record.addError('msg') (DemoDevicGuard); Throws = eigene Klasse 'public class XException extends Exception {}' (DiscountApprovalService:21); Immutabilitaet = Trigger.oldMap-Check in before update/delete (CommissionStatementLockTrigger — CHECK OLD STATUS, nicht new).
- Workingdays: CaseReminderService.workingDaysBetween (Epoch-Anker 1970-01-01=Do, Math.mod(off,7), Mo-Fr = w>=4 || w<=1; Apex Date hat KEIN dayOfWeek()).
- Absence-Aufloesung: AbsenceSyncHandler.consider — latest End__c gewinnt, Ties -> String(Id) vergleich; Fenster offen wenn End__c >= today; Felder: Absent_User__c, Deputy__c, Start__c, End__c. Absence__c ist ORG-ONLY (nicht im Repo) — Apex darf es lesen (Objekt existiert in Test-Org), aber nie re-deployen. ACHTUNG: Test-Klassen die Absence__c fixturen -> Objekt existiert in Test-Org, OK.
- Mail-Limits: RealignmentNotify.sendCapped — Limits.getLimitEmailInvocations() - getEmailInvocations(), Chunk <= 10 Owner, je Chunk EIN sendEmail, <= 100 To je Message; bei erschöpftem Limit kein Hard-Fail.
- Escalation: ReferenzEscalationBatch — User.ManagerId, Fallback ohne Manager = Log.
- Case-Formula: objects/Case/fields/*.field-meta.xml ohne Case.object-meta.xml deploybar (Wartungsvertrag-Anzeige liegt so im Repo). Text-Formula OHNE <length>.
- Description in field-meta: NICHT <length>/<x> als Rohtext — unescaped <...> bricht XML (write_file-Lint fing das).
- Validate-Test-Level: Default RunLocalTests; NoTestRun nicht fuer validate zulaessig (Help gemessen). Deploy start hat --test-level NoTestRun.
- Phase-1-Deploy-Strategie: validate (RunLocalTests default) -> deploy start. Bei Budget-UNKNOWN_EXCEPTION: Budget pruefen, nicht in vollen Fenster retryen.
## Phase 2-4 Befunde (Compile-/Deploy-Orakel, gemessen 25.12.2026)

- Deploy P2+3: 0AfWU00000eDDd70AG Succeeded (NoTestRun; validate laeuft immer Tests -> Coverage-Gate 75% fuer neue Klassen ohne Tests = expected red, kein Metadata-Fehler).
- SUM(CASE WHEN ...) in SOQL wird vom Org-Compiler ABGELEHNT (Haus-Befund 2026-09-19 CaseEscalationKunde) -> In-Memory zaehlen aus geholter Liste.
- 'from' als Apex-Variablenname bricht den SOQL-Parser ("Unexpected token 'from'") — reserviertes Token (wie bulk/after/end).
- r.CreatedBy tippt im Compiler als USER (nicht String) -> .Id-Vergleich mit UserInfo.getUserId().
- PermissionSetAssignment hat KEIN Assignee-Relationship-Feld (PSA.Assignee.Name -> "Variable does not exist") -> zwei-step: AssigneeId-Query + User-Query.
- Layout-Deploy verweigert: CreatedDate in layoutItems UND in relatedLists ("Cannot use field:CreatedDate in a layout" / "Invalid field:CreatedDate in related list"). CreatedById als Layout-Item ist ok (CustomerTransfer-Pattern).
- PS <description> max 255 (QM_Head war ~300).
- ObjectPermission-Abhaengigkeit: Read/Edit auf MD-Kind-Objekt braucht Read auf Parent ("Permission Read Recall_Customer__c depends on Read Recall__c").
- CLI: sf data create record -v "F1=V1 F2=V2" (LEERzeichen-separiert, NICHT doppeltpunkt); sf apex run nur -f <datei> (kein --code); CronTrigger nicht per sf data query -t (not supported) — aber per anonymous Apex lesbar.
- PS-Ids Test-Org: QM_Head 0PSWU00000Z74M54AJ, QM_Manage 0PSWU00000Z74M64AJ, Recall_Read 0PSWU00000Z74M74AJ, Recall_System 0PSWU00000Z74M84AJ, Sales_Entry 0PSWU00000Z74M94AJ, Service_Entry 0PSWU00000Z74MA4AZ. User: devops-agent 005WU000017tEKLYA2, Meerwais 005WU000017tBhRYAU.
- Cron: 'SCRUM-564 RecallDeadline' 0 0 7 * * ? WAITING in Test-Org (07:00 frei gemessen). Prod = DevOps-Release-Step.
- FLS-Read-back: fls-check.sh gruen (Recall__c.Status__c, RCU.Deadline_At__c, Account.Gefaehrlicher_Recall_Aktiv__c) fuer beide User; 12/12 PSA-Zuweisungen read-back.
## Review-Runde 1 (Architect REQUEST_CHANGES, 25.12.2026) — Fixes + Befunde

- OWD ReadWrite: vom Architect BESTAETIGT (SCRUM-561/Goodwill_Geste__c = dieselbe Haus-Entscheidung). ADR-4 im Design-Doc in-place nachgezogen (Fix-Commit).
- F1 (fls-gate): JEDES neue Feld braucht fieldPermissions in einem fachlichen PS — auch Formel-Felder (Gap A). Case.Recall_Gefahr_Anzeige__c fehlte -> readable-Eintrag (editable=false) in SCRUM564_Recall_Read; fls-check.sh Case Recall_Gefahr_Anzeige__c gruen nach Deploy.
- F2: Neue Klasse SCRUM564ControllerTest (4 Tests) fuer RecallOverviewController + RecallCaseController. Falle: AutoNumber-Name reflected NICHT im In-memory-Objekt nach Insert (Haus 561) -> nach dem Seed fresh queryen, sonst assertEquals(null, 'RCL-xxxxxx').
- F3: CoreTest-Methode unconfirmedContact_doesNotInform_confirmedCorrectionDoes — Handler-Bedingung (Person_Confirmed=true => Informed) jetzt in beide Richtungen falsifizierbar.
- F4-Answer (gemessen am Code): RecallCustomerHandler.handleAfterUpdate recomputed nur bei Account__c-Wechsel -> status-only RCU-Update (Service-Pfad) läuft ins leere Set => KEIN Account-Write in Service-Kontext. Flag-Read-FLS kommt uebrigens via Recall_Read (alle User).
- O1 (non-blocking, PO-Entscheidung): Sales_Entry hat Delivered_Device__c allowEdit=true aber allowCreate=false — Q1-Default sagt „QM + Sales erfassen Geraete". Nicht unilateral geaendert.
- Prod-Fixes aus Phase-5-Tests (Commit 7be5770): RecallScopeService-Delta-Persistenz; RecallDeadlineService Query (Recall__r.Name fehlte) + Doppel-Add in toUpdate (queued-Flag); RecallEntryGuard with->without sharing (Deputy-Query liest Absence__c nicht unter Sharing — Haus-Pattern: alle Absence-lesenden Routing-Klassen sind without sharing); RecallDeadlineBatch.start() nur Id -> volle Felder.
- Jira: Transition „In Überprüfung" (Review) = 31. Tests gesamt: 28/28 (Core 9, Scope 3, Imm 3, DLB 5, Fls 4, Controller 4).
- O1 erledigt (PO-Entscheidung, Kommentar 25069): Sales_Entry Delivered_Device__c allowCreate false->true — Q1-Default „QM und Sales erfassen Geraete". Deploy Succeeded; Org-Read-back per Retrieve bestaetigt true. Kein Test assertet die Ablehnung (grep verifiziert) -> keine Testaenderung; kein Apex-Code beruehrt.
- F5 (Review Runde 2, einziger Blocker): RecallDeadlineScheduler hatte 0 % Coverage (Gate >= 75 %) — Head 1 starb beim FLS-Gate VOR der Coverage-Stufe, deshalb vorher nicht sichtbar. Fix-Form des Architekten (SCRUM-442-Präzedenz): Test-Methode scheduler_execute_startsDeadlineBatch in SCRUM564DeadlineBatchTest — new RecallDeadlineScheduler().execute(null) in EINEM startTest/stopTest-Paar; der Batch laeuft im Test-Kontext bei stopTest synchron. DeadlineBatchTest jetzt 6/6.
- Platzierung (Testphase): Die beiden LWCs waren in Test-Org nicht auf den Record-Seiten (Tester: AC12/AC13 BLOCKED, FlexiPage-Query = 0 Zeilen). House-Pattern SCRUM-508/509 (Read-back-verifiziert): FlexiPage nach Top-Level flexipages/ (NIE unter objects/<Obj>/ — SDR 2.150.6 TypeInferenceError), sobjectType bindet das Objekt, Template flexipage:recordHomeTemplateDesktop, Region main; Aktivierung = actionOverride View/Large type Flexipage + content im Objekt-Meta. Case hatte kein object-meta im Repo -> per Retrieve aus der Org geholt (224 Zeilen, 42 Default-Overrides, sharingModel ReadWriteTransfer), nur die View/Large-Eintraege umgestellt, sonst byte-gleich. Validate 0AfWU00000eDL610AG (RunSpecifiedTests FlsTest), Deploy Succeeded. Read-back: Recall_RecordPage + Case_Recall_RecordPage in der Org, beide Objekt-Metas zeigen View/Flexipage mit content. Nebeneffekt: Case-Seite in Test-Org rendert jetzt die FlexiPage statt Layout-Fallback — bare Page wie 508 (keine Related Lists/Feed); Prod-Placement bleibt DevOps-Step. tester/SCRUM-564 per Fast-Forward gemergegt (bf77aa6: Spec + Seed + Notizen).

## Tester-Notizen (SCRUM-564 Testen, 25.12.2026)

- Worktree: ../wt-564t, Branch tester/SCRUM-564 (von Head 5811cab abgezweigt — Test-Artefakte
  duerfen den freigegebenen Feature-Head nicht still veraendern; Haus-Pattern tester/*-Branches).
- Org-Stand beim Teststart (gemessen): PSA 12/12 (6 PS je User), FlexiPage %Recall% = 0 Zeilen
  -> LWC-Platzierung OFFEN (Developer-Org-Step, Kommentar 25073). LWC-Bundles selbst deployet
  (LightningComponentBundle: caseRecallPanel, recallOverview).
- Apex-eigener-Lauf 707WU00001ck5PH: 29/29 Pass (Core 9, Scope 3, Imm 3, DLB 6, Fls 4, Controller 4), Fail Rate 0%.
- Seed-Befunde: Problem_Description__c ist NICHT SOQL-filterbar ("can not be filtered in a query
  call") -> In-Memory-Match. Default-Felder (Status__c) reflektieren nicht im In-memory-Objekt
  nach Insert (Haus 561 bestaetigt) -> fresh re-query vor Statuswechsel. RCT/RRS sind immutabel
  -> KOENNEN NICHT GELoescht werden: Seed ist idempotent (Prefix TEST-564), nie delete-and-recreate.
- AC11-Fixture: Account-Flag Gefaehrlicher_Recall_Aktiv__c direkt geseedet (true) — die
  Berechnung ist Apex-abgedeckt (CoreTest.dangerFlag_onDuringGefahrRecall_offAfterClose);
  E2E beweist nur die Layout-Sichtbarkeit. Recall-Fixture bleibt Pending_Approval (Selbstfreigabe-
  Block: devops-agent kann eigenen Recall nicht approvEN — das ist AC4 live).
- RCT/RRS-RecordPages haben einen Edit-Button (Probe gemessen) — Immutabilität wird im DML-Layer
  erzwungen; E2E-AC14 = Edit-Versuch + SOQL-Readback "Wert unveraendert" + Originaltext bleibt.
- Case-Fixture: 00003570 / 500WU000036hiX3YAI (Subject 'TEST-564 E2E Fall Geraet') fuer AC12,
  sobald Platzierung steht.
- AC15-UI-Negativtest nicht moeglich (2/2 Lizenzen, beide User tragen alle PS) — Haus-Nachweis
  = Apex-runAs (SCRUM564FlsTest 4/4, eigener Lauf).

## Tester-Notizen Runde 2 (Panel-E2Es AC12/AC13, 25.12.2026)

- Platzierung steht (Developer 8fcd4d4): Recall_RecordPage + Case_Recall_RecordPage per
  View-Override aktiv; beide Panels rendern (ariaSnapshot-Probe: Heading "Rückruf-Übersicht" /
  "Offene Rückrufe (Kunde)", Overdue-Zeile Kunde C sichtbar).
- AC12-Fixture GESTEMPTELT pro Lauf (Haus 561): der Test verbraucht den RCU (Not_Informed ->
  Informed); RCU-Zeilen sind system-managed (weder Edit noch Delete) -> keine Zuruecksetzung
  moeglich. Akkumulation in Test-Org dokumentiert; Sweep nicht moeglich (RCT immutabel, RCU sperret Account-Loeschung).
- Neue Befunde (gemessen): SOQL-DateTime-Kriterium OHNE Huehrzeichen ("should not be
  enclosed in quotes"); Relationship-Felder in sf-data-query-JSON VERSCHACHELT
  ({'Account__r': {'Name': ...}}); Checkbox in LWC-Form: styled span.slds-checkbox INTERCEPTS
  Pointer-Events auf dem input -> Klick auf Labeltext + toBeChecked-Assertion;
  LongTextArea-Felder im Record-Inline-Edit rendern als textarea OHNE name-Attribut.
- AC13-Zaehler: UI-Kacheln == Rollup-Feld == manuelle Fachzaehlung (Semantik aus field-meta:
  Informed = Status != Not_Informed, Finished = Status == Finished) — Dreifach-Assertion.

## Developer-Nachtrag (25.12.2026, ARCHITECT-Protokollnotiz)

- **PROD-Placement-Warnung Case-Seite (Haus-Befund SCRUM-555, 2026-12-23):** Die Test-Org-
  Platzierung des Case-Panels laeuft ueber View-Override in `Case.object-meta` — auf einem
  STANDARD-Objekt ersetzt eine minimal Panel-only Page als Override die Standard-Seite und
  kaskadiert ueber alle Standardfeld-Komponenten (SCRUM-555: 81 Opportunity-Feldkomponenten
  gemessen = Drift-Risiko gegen den Prod-Seitenzustand). Die Recall__c-Route (Custom-Object)
  ist ueber 508/509 belegt — dort unproblematisch. **Prod-Placement der Case-Seite muss beim
  Release eine bewusste Entscheidung sein** (Page korrekt komponieren ODER die Regression
  bewusst acceptieren) — nicht als Default aus Test-Org uebernehmen; im Release-Manifest/
  Notizen vermerken (DevOps-Step).

## Feiertags-Delta (25.12.2026, User-Antwort Q3 / ADR-2 revidiert, Head nach 048ba67)

- Delta: `RecallDeadlineService.isWorkingDay` prismt jetzt die Feiertags-Menge aus
  `Feiertag__c.Datum__c`. Haus-Pattern = `KontingentService.loadHolidays` (SCRUM-550): EIN
  Query `WITH SYSTEM_MODE` (umgeht Object-/Feld-Zugriff im Trigger-Pfad — Deadline-
  Neuberechnung laeuft als Business-User ueber DeliveredDeviceHandler/RecallScopeService),
  lazy static cache = einmal pro Lauf/Transaktion, `@TestVisible resetHolidayCacheForTest()`
  fuer Determinismus (Static-Leak zwischen Testmethoden waere sonst unkontrolliert).
- **Feiertag__c ist ein Bestands-Objekt aus SCRUM-550** (Repo: objects/Feiertag__c/, OWD
  `Read` = Public Read Only, AutoNumber FEIERTAG-{0000}, Pflege per PS SCRUM550_Innendienst)
  — NICHT re-deployen, nur lesen. Tabelle in Test-Org UND Prod-Org leer (gemessen vom
  Architect; Design-Doc Datenluecke) — Mechanismus greift erst mit gepflegten Feiertagen.
  Offene Daten-Entscheidung beim User/PO: wer pflegt, welches Bundesland.
- Grenzfall-Falle (gemessen, erster Testlauf): Der Anker Fr 25.12.2026 ist in diesem Haus-
  kalender ein WERKTAG (org-verifiziert) und das Fenster laeuft ab dem Tag NACH dem Anker —
  Baseline 2-Tage-Frist = 29.12., nicht 28.12. Ausserdem: zwei Feiertags-Fixtures in EINER
  Methode verunreinigen sich gegenseitig (beide im Cache) -> jeder Grenzfall in EIGENE
  Testmethode (DB-Rollback zwischen Methoden => sauberes Einzel-Fixture).
- Tests: DeadlineBatchTest jetzt 8/8 (workingDayMath + holidayOnFirstWorkingDay_shiftsTwoDay-
  Window [29.12->30.12] + holidayInsideTenDayWindow_shiftsDeadline [08.01->11.01] + 5 bestehend);
  ScopeChange + Core als Regressionsinsuranz auf die deadlineFrom-Pfaeide gruen.
- SCHREIB-Falle (2. Vorkommen in diesem Ticket): CJK-Artefakte ('返回' Runde F5, '因此'
  dieses Delta) einschleichen German-Kommentaren — vor Commit neue/gepatchte Kommentare nach
  nicht-lateinischen Zeichen scannen.

## Case-Page-Komposition (25.12.2026, User-Followup Punkt 2 — PR #307)

- User-Befund: die Panel-only Case_Recall_RecordPage wuerde die ganze Case-Seite in Prod
  ersetzen → Standard-Teile im selben PR nachziehen. Kompositions-Quelle = **Org-Retrieve
  von Opportunity_Record_Page** (nicht aus dem Kopf gebaut): header → force:highlightsPanel
  (collapsed=false, numVisibleActions=3, enableActions*=false, hideChatter/Slack=false),
  main → caseRecallPanel + flexipage:tabset(maintabs: activityTabContent →
  runtime_sales_activities:activityPanel, detailTabContent → force:detailPanel,
  feedTabContent → forceChatter:recordFeedContainer), sidebar → flexipage:tabset(sidebartabs:
  relatedTabContent → force:relatedListContainer, override=NONE, 10 rows, actionBar=true).
  Template recordHomeTemplateDesktop TRAEGT header+main+sidebar (Org-verifiziert via
  Opportunity-Seite + erfolgreicher Deploy). pathAssistant/subheader bewusst weglassen
  (User nannte keine Path-Komponente; subheader gehoert zum WithSubheader-Template).
- Validate + Deploy Succeeded; Read-back: 12 Komponenten / 9 Regions+Facets in der Org.
- FlexiPage-Description ≤255 gilt auch hier (Erstentwurf 262 → 224 gekuerzt; 508-Befund
  bestaetigt). UI-Rendering-Check = Tester-E2E-Scope; Developer-Verifikationsebene =
  Metadata-Read-back.
