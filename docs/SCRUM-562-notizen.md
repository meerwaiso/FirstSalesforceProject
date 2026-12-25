# SCRUM-562 Notizen (Architect)

- Survey am 24.12.2026 gegen `origin/master` Commit `e227213` (SCRUM-561 head).
- Gruppenbaum = Standard-`Account.ParentId`; GroupRollupJob "walks up to the root" (Haus SCRUM-521, `GroupRollupEnqueuer.cls` Header). Merge-Kompensation dort dokumentiert — Rahmenvertrag-Recalc erbt die Frage NICHT automatisch (eigener Trigger).
- Discount-Freigabe Haus SCRUM-509: `DiscountApprovalService.needsApproval(o)` + `Discount_Request__c`-Lifecycle + Close-Won-Gate via `addError` in `DiscountApprovalHandler` (before insert/update). ValRule `No_Won_Without_Approval` deaktiviert, Hard Cap 25 % als ValRule aktiv. Entscheidungsweg läuft über Controller auf Discount_Request__c (445-Picklist-Weg ersetzt).
- Notifier-Haus SCRUM-553 `DemoReservationNotifier`: FeedItem + inline `Messaging.SingleEmailMessage`, E-Mail-Limit-Check, SYSTEM_MODE, `@TestVisible sentInTest`-Naht.
- Escalation-Haus SCRUM-555 `ReferenzEscalationBatch`: je Batch eine Klasse, Chunk 50 via `Database.executeBatch(batch, 50)` im Scheduler; CRON = LAUFZEIT (`System.schedule`), keine Metadata. Manager-Auflösung ADR-3 dort: Mapping (`DiscountApprovalManager__c`: Rep__c→Manager__c) → `User.ManagerId` → Fallback.
- `User.ManagerId` wird bereits in mind. 5 Klassen genutzt (CommissionStatementService, ForecastFreezeBatch, ForecastGuard, ForecastRecalcService, ReferenzEscalationBatch).
- ReportType-Haus SCRUM-561 `SCRUM561_GoodwillUebersicht`: baseObject = Custom-Object, Cross-Object-Spalten als API-Name (`Case__c.CaseNumber`), `<table>`-Element pro Spalte. Report-Ordner: `reports/Sales/...` bzw. `reports/Service/...`.
- Layouts: nur Classic `.layout-meta.xml` im Repo (z. B. `Goodwill_Geste__c-Gutmachungs-Geste Layout.layout-meta.xml`); Lightning-Record-Pages leben in der Org → Org-Step.
- PermissionSet-Naming-Haus: `SCRUMNNN_Feature` (+ `_Write`-Variante, z. B. SCRUM388_AccountReactivation[_Write]).
- Currency/Percent-Shapes: gutwill `Wert_Euro__c` ist der Referenz-Currency-Field im Repo — Developer exakte Shape (precision/scale/digits) aus `objects/Goodwill_Geste__c/fields/Wert_Euro__c.field-meta.xml` übernehmen.
- FLS-Gate: `scripts/fls-gate.py` — JEDES neue nicht-required-Feld braucht fieldPermissions-Eintrag (auch Lookups mit required=false; gemessen SCRUM-550). Required-Felder sind von der Plattform ausgenommen ("You cannot deploy to a required field", gemessen SCRUM-505) und per object-CRUD sichtbar.
- Mixed-DML: Recalc/Batches schreiben nur Business-DML (Vertrag/Stufe/Historie) — keine Setup-DML im selben Transaktion (Haus 550). Deploy/validate erzwingt MIXED_DML NICHT — grün ist kein Beweis.
- Test-Org-User: `devops-agent` (CLI) + Meerwais Osmani (Human). House-Regel: jedes PS wird BEIDEN zugewiesen (Developer in Test-Org, DevOps in Prod) + Read-back.
- OWD: `sharingModel` steht in der object-meta.xml (source-deploybar); exaktes Enum für "Public Read Only" vor Deploy gegen metadataRegistry/Describe verifizieren — nicht raten.
- Renewal-Gate Identität: Mapping/ManagerId-Datenstand in Test-Org VON DEVELOPER MESSEN (SCRUM-467-Lektion: Diskriminator existieren lassen, nicht annehmen). Fallback-Verhalten im Design dokumentiert.

## Developer-Notizen (SCRUM-562 Implementierung)

- Org-Step 5 gemessen 24.12.2026: `Discount_Approval_Config__c` existiert in Test-Org (1 Datensatz) → voller 509-Request-Lifecycle verfuegbar.
- Org-Step 6 gemessen 24.12.2026: `DiscountApprovalManager__c` = 2 Zeilen (Rep__c→Manager__c), 4 User mit `ManagerId != null` → Manager-Aufloesung STRICT testbar; Fallback bleibt fuer unmapped Reps.
- sharingModel-Hausform fuer "Public Read Only" im Repo: `<sharingModel>Read</sharingModel>` (Feiertag__c, Kontingent_Config__c, MarketingConsentLog__c — alle deployed). metadataRegistry der CLI enthalt keine Enum-Werte; Deploy-Validator ist das Oracle.
- `sf data query --json` dieser CLI-Version (2.150.6) liefert leeres `records`-Array fuer COUNT()-Zeilen — `totalSize` bzw. Non-JSON-Summenzeile zaehlen.
- CLI-MD-Form (Haus OpenOpportunityHistory__c/Realignment_Mapping__c): referenceTo/relationshipLabel/relationshipName/relationshipOrder/reparentableMasterDetail/writeRequiresMasterRead.
- Commit d23bdd3: Datenmodell (4 Objekte, 29 Dateien) + Tab.

### Laufzeit-Befunde Implementierungsrunde 24.12.2026 (alle gemessen, Läufe in Klammern)

- **MD-Ref-Update:** Ein Update auf einem gecachten (in-memory) Kind-SObject schreibt ALLE gemerkten Felder — inklusive der Master-Detail-Ref; deren Schreiben fuer PS-User scheitert mit CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY ('fields being inaccessible'). Fix: frischer SObject (nur Id + geaendertes Feld). Gemessen via Diag2: updRabatt/updStufeNr/updSchwelle=OK, updVertragRef=FAIL. Haus-Regel (c) bestaetigt.
- **tmpVar1 (zwei Ausloeser, FollowupMonitoringHandler.recalculate):** (1) Inline-SOQL im FOR-EACH-Header + Bind + Trigger-Kette + Testkontext → 'Variable does not exist: tmpVar1'; List-Kopie allein half NICHT (Lauf ceM1p), Query herausziehen war der effective Fix (Lauf cdsfJ). (2) Haus-488-Muster (Set→List) bleibt fuer loadMappings korrekt. Fremde Klasse im Delta → Coverage-Implikation siehe unten.
- **Opportunity-Ketten-Fixture-PS:** 467/520_TestObjectAccess geben Objekt-CRUD + Opportunity-Feldrechte, aber KEINE Feldrechte auf Followup_Obligation__c → recalculate-Q2 stirbt an 'No such column Opportunity__c' (Lauf cdsfJ). Zuweisung von SCRUM459_FollowupMonitoring_Read (deckt genau die Q2-Felder) loest es. Nie eine fremde PS erweitern — zuweisen statt meta-aendern.
- **User-Fixture-Reihenfolge:** ManagerId = mgr.Id wird bei der KONSTRUKTION ausgewertet — mgr muss VOR der rep-Konstruktion inserten sein (Laeufe ce4I0 + ceGsT: 1 statt 2 Empfaenger).
- **Ein startTest/stopTest-Paar pro Methode:** zweites Paar → FinalException 'Testing already started' (Lauf ceGsT/ceE9D). executeBatch AUSSERhalb eines Fensters laeuft nicht vor spaeteren Assertions (async laeuft bei stopTest) — Reihenfolge-Fenster-Tests dahingehend umgebaut (markerReset: Reset-Check bleibt, Nach-Warnen via Dedup-Test).
- **Historie-Format:** Currency(18,2)/Percent(5,2) → toPlainString '200000.00' / '5.00' — Assert-Strings muessen Scale enthalten (Lauf ceE9D; Diag3-Messung der echten Zeilen).
- **Org-ValRule LossReason_PflichtBeiClosedLost:** Closed Lost verlangt Loss_Reason__c; Haus-Wert 'ZuTeuer' (CampaignRollupServiceTest:47).
- **test-hygiene-gate:** feste Literal-Adressen in User-SOQL werden beanstanded; Bind-Expression (:('a' + b)) besteht das Gate.
- **Coverage-Gate (apex-gate.sh Stufe 1, Scope = Ticket-Tests):** WarnScheduler 0 % + VolumeTrigger 72,2 % → Scheduler-Test (Haus-544-Muster: execute(null) direkt) + Trigger-Delete/Undelete-Test (ein Fenster). **FollowupMonitoringHandler (fremde Klasse, im Delta): 46,8 % unter Ticket-Scope** — die Haus-459/495-Tests decken sie org-wide (RunLocalTests/Prod-Gate gruen), aber der PR-Gate-Scope (nur Ticket-Tests) sieht sie nicht.
- **PS-Zuweisung Test-Org:** Sales+Service je an devops-agent@cline.test und Meerwais Osmani (4/4 read-back via PermissionSetAssignment); Feld-Readback (Zugesagtes/Gueltiger_Rabatt/Fehlbetrag) als CLI-User fehlerfrei.
- **Diag-Methodik:** dreiteilige Temporaer-Klassen (DiagTest/Diag2Test/Diag3Test) mit assert(false, report) als Report-Kanal — vor Push/Handoff wieder entfernt (test-hygiene-gate beanstandet Literal-Adressen; Destructive-Deploy via --pre-destructive-changes, Flag --post-destructive existiert NICHT in CLI 2.150.6).

## Spec v2 — Nutzerbestätigung 24.12. (Architect)
- Midpoint-Schwelle: UNTER 40 % der Zusage (nicht 50 %); 45 % warnt nicht; Wert muss leicht änderbar sein -> MDT `SCRUM562_WarnConfig__mdt` (Single-Record `Standard`, Haus 428 + customMetadata-Record per Source-Deploy).
- Approval statt Hardblock: bestätigt -> 509-Pfad bleibt wie designt (keine Änderungsanforderung).
- Gebaute Stellen mit hart 0.5 (Stand 4e70c82): RahmenvertragVolumeService.cls:26 (AT_RISK_FRACTION), :391 (computeRisk); RahmenvertragRiskBatch.cls:7/:42/:59 (Filter + Meldungstext). Umstellen auf eine Config-Lesestelle + @TestVisible-Seam; Fallback-Konstante DEFAULT_AT_RISK_FRACTION = 0.4.
- Default-Record (40/90) kommt mit dem Deploy (customMetadata-XML) -> kein Org-Step für die Record-Anlage; Readback per MDT-SOQL im Developer-Handoff.

### Spec-v2-Umbau 40 %-Config (24.12., Laufzeit-Befunde)

- **NEXT_N_DAYS verlangt ein Integer-LITERAL** — `NEXT_N_DAYS:variable` wirft 'Missing INTEGER_LITERAL' + Kaskaden-Parsefehler. Config-Wert als gebundenes Cutoff-Datum (`Date cutoff = today().addDays(days)` → `<= :cutoff`).
- **MDT-SOQL im Testkontext (Queueable bei stopTest):** 'sObject type X__mdt is not supported' — ARTEFAKT des Test-Job-Kontexts. Gemessen: Runner-Kontext (direkter Call) funktioniert; ECHTER Org-Job-Kontext funktioniert (RV-0001: Ist_Gefaehrdet=true, AsyncApexJob Completed, MDT-Record 40/90 per SOQL read-back). Fix gemaess Design: @TestVisible-Seam in allen Testmethoden, die computeRisk erreichen (WarnTest 6 Methoden).
- **WarnConfig-MDT:** Record `Standard` (40/90) kommt per Source-Deploy in die Org (Haus-428-Muster: objects/-Dir + customMetadata/-Record, Manifest-Member CustomObject/CustomField/CustomMetadata) — kein Org-Step; Readback per MDT-SOQL im Handoff (40/90 bestaetigt).
- **Volumen-Aggregation pro Konto (ADR-3):** Grenz-Tests mit mehreren Verträgen brauchen GETRENNT KONTEN je Fall — drei Verträge auf einem Konto teilen sich die Deal-Summe (248000 EUR → keiner unter 40 %).

## Rebase nach 563-Merge (24.12., fcfdb2e in master)
- PR #305 (SCRUM-563 tmpVar1-Fix) gemerged 22:48 UTC -> master fcfdb2e.
- feature/SCRUM-562-rahmenvertraege auf origin/master rebased: EIN Konflikt
  (FollowupMonitoringHandler.cls, Commit c7d52e5), rein kommentar-getrieben,
  master-Version behalten. Commit 09aeaa0 (tmpVar1-Fix v2) wurde von git
  selbst gedroppt: 'patch contents already upstream'.
- Handler nach Rebase IDENTISCH mit master (git diff leer) -> nicht mehr im
  Ticket-Diff -> Coverage-Gate-Aeugerung entfaellt.
- Gate nach Rebase: scripts/apex-gate.sh --base origin/master --tests
  <8x SCRUM562-Klassen> = GREEN (validate, in sync, run).
  Test-Run 707WU00001cinXc: 50 ran, 100% pass, Org-Coverage 77%.
- PUSH-STATUS: Force-Push ist per Deny-Regel gesperrt. Rebase hat die
  Historie umgeschrieben, ein normaler Push wird abgelehnt (non-fast-
  forward). Noetig: User force-pusht selbst ODER Alternative: origin/
  master in den Branch mergen (Merge-Commit, normaler Push moeglich).
