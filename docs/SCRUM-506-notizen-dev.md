# SCRUM-506 Notizen (Developer) — harterkämpfte Befunde

Zweigtabelle für den Developer; wird am Ticket-Ende mit committet.
Design-Referenz: docs/SCRUM-506-design.md (Architect, Commit e3f9588).

## Org-/Tool-Fakten (gemessen, nicht neu herleiten)

- Report-Oracle `sf api request rest /services/data/v62.0/analytics/reportTypes/Opportunity`:
  Response ist in `result.body` (schon geparstes Dict, NICHT erneut json.loadsen — TypeError-Falle).
  `scopeInfo` liegt in `reportTypeMetadata.scopeInfo` (NICHT reportExtendedMetadata).
  values: user / **team** / organization / scopingRule → `scope=team` oracle-bestaetigt (2026-12-05).
  `reportExtendedMetadata.groupingColumnInfo` ist ein LEEKES DICT `{}` — die Oracle kennt keine
  Grouping-Feld-Liste fuer Opportunity. Enduertlich fuer AMOUNT-Gruppierung entscheidet allein der
  Deploy-Validator (Rejection-Oracle). Bei Ablehnung: Eskalation gemäss Design, kein Ersatz-Sort.
- CLI-Target-Org = Test-Org, User `devops-agent@cline.test` (CLI 2.150.6).
- Repo hat KEINE Trigger auf OpportunityContactRole oder Contact vor 506 (Trigger-Liste geprueft)
  → OCR-Trigger von 506 ist der einzige; keine Kollisions-Risiko.
- 505-Haus-Testform: Fixture-User braucht zusaetzlich zu den eigenen PS:
  SCRUM381_LeadFollowUp, SCRUM459_FollowupMonitoring_Read/_Write (OpportunityFollowupMonitorTrigger
  SOQLt die 459-Felder UNGUARDED — ohne die PS: "No such column 'Followup_Required__c'"),
  SCRUM449OpportunityRisk fuer Anchor-Lesartzen. PS-Namen existieren im Repo (geprueft).
- `OpportunityRiskService.userEditedRecord()` (449): die drei neuen 506-Felder sind NICHT
  Mitglieder der Liste → Flag-Writes koennen den Last_User_Change__c-Anker nicht bewegen
  (Regressionstest sichert das ab, wie 505 T7).
- apiVersion der Trigger-Meta: 67.0 (Haus-Stand).

## Messwerte Runde 2/3 (validate 0AfWU00000dhdFl0AI, 2026-12-05) — KORRIGIERT

- **F0-PROBE war ROT — Ursache NICHT die P1-Insert-Zuweisung** (Erstverdacht
  war FLS-Erzwingung auf Trigger-Zuweisungen beim INSERT; WIDERSPROCHEN:
  F1 insertet GRUEN unter dem READ-only-Holder mit P1-Zuweisung).
  ECHTE Ursache (Deploy-Report 0AfWU00000dhdFl0AI, stackTrace):
  DecisionMakerRecomputeQueueable.execute:28 -> recomputeForOppIds:211 ->
  recomputeScope:269 (update buffer). Der QUEUEABLE-FLUSH am Methodenende
  lief im Rep-Kontext (READ-only: SOQL gruen weil lesbar, UPDATE rot weil
  nicht editierbar). T6 blieb gruen, weil sein Flush nicht-dirty war.
- **Plattform-Faktum (Apex Developer Guide, offiziell)**: Ab API 67.0 laeuft
  Apex im USER-Context-Default — FLS wird erzwungen. 'Async Apex = System
  Context' (ADR-6-Praemisse) gilt NUR bis API 66. System-Mode muss EXPLIZIT:
  WITH SYSTEM_MODE (statische SOQL), Database.query(str, AccessLevel.SYSTEM_MODE),
  Database.update(list, true, AccessLevel.SYSTEM_MODE),
  Database.getQueryLocator([..], AccessLevel.SYSTEM_MODE). Alle vier Overloads
  via apexref-Seite verifiziert (curl+grep), nicht geraten.
- **Fix (Runde 3)**: DecisionMakerService (loadRule, dmContactNames,
  recomputeForOppIds, recomputeAllOpen, beide update-Statements) +
  DecisionMakerBackfillBatch.start() explizit SYSTEM_MODE. Service/Queueable/
  Batch waren bereits without sharing. KEINE Rechteaenderung: Rep bleibt
  READ-only (PO-Spez intact); Probe-Intent (System-Kontext schreibt Flags)
  jetzt explizit erfuellt. ADR-6-Praemisse war falsch — im Handoff an den
  Architect dokumentieren (Review ist die Konsultation).
- Trigger-Zuweisung (P1, Before-Context) erzwingt KEINE FLS — gemessen:
  F1-Holder (READ-only) insertet, Flag gesetzt, gruen. Das 436/505-Hausfaktum
  bleibt fuer Trigger-Zuweisungen gueltig.
- Alle uebrigen 15 Tests gruene (T1-T11, F1-F4) — inkl. T3 nach Fix
  (BEIDE DM-OCRs aendern, LIMIT-1 liess einen DM stehen) und F1 (Regel-Fixture
  unter Ops-User: der VALIDATE-Running-User hat keine FLS auf neue Felder).
- Test-Fakten: Test.startTest-ZWEITPAAR in einer Methode -> 'Testing already
  started' (gemessen); Limits-Delta ohne Window funktioniert. loadRule als
  Single-SObject-Zuweisung wirft bei 0 Zeilen -> List-Query. Geleertes
  Textfeld liest sich als null zurueck (nicht '') -> computeFlags gibt null.
  Queueable OHNE Test.stopTest() laeuft trotzdem (Flush am Methodenende);
  der Fehler wird dem enqueueenden Test zugerechnet, stackTrace zeigt nur
  Job-Frames. Deploy-Report holt stackTrace: `sf project deploy report -i <id>`.

## Org-Setup S1/S3 Read-backs (2026-12-05, nach Deploy 0AfWU00000dheTZ0AY + 0AfWU00000dheq90AA)

- **S1 PermissionSetAssignment** (4 Zeilen, IDsAufgelöst):
  - SCRUM506_DecisionMaker_Read (0PSWU00000YYAJ74AP) -> devops-agent@cline.test
    (005WU000017tEKLYA2) UND meerwais.osmani@resourceful-bear-6f1u4j.com (005WU000017tBhRYAU)
  - SCRUM506_DecisionMaker_Rule (0PSWU00000YYAJ84AP) -> meerwais.osmani (Sales-Ops)
  - SCRUM506_DecisionMaker_Write (0PSWU00000YYAJ94AP) -> meerwais.osmani (Sales-Ops)
  - Befehlsform: `sf org assign permset -n <PS> -b <username> -o Test-Org` (mehrfaches -b ok)
- **S1 Feld-Read-back durch echte Session** (REST als CLI-User, FLS erzwungen):
  `SELECT Id, Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c
   FROM Opportunity LIMIT 1` -> OK: false / null / false.
- **S3 Backfill**: Job 707WU00001YbDNQYA3 Completed, 0 Errors, 1/1 Items.
  Read-backs: Has=true -> 0 (erwartet bei 0 DM-OCRs), DM-OCR-Count -> 0,
  Missing=true -> 0 (erwartet: NOCH KEIN Regelrecord — S2 ist der Sales-Ops-UI-Schritt),
  offene Opportunities -> 104 (unverändert).
- **S2 offen** (Sales-Ops UI: Regelrecord anlegen — AC5-Positivpfad, durch den
  After-Trigger die sofortige Recompute-Wirkung; nicht Developer-Schritt).
- **S4 offen** (Prod bei Release, DevOps: S1-S3 + Read-PS an ALLE Opportunity-
  lesenden User + Rule/Write an Sales-Ops).
- CLI-Faktum: `SELECT COUNT() c FROM` — Alias nach COUNT() wird abgelehnt
  ('unexpected token'); ohne Alias funktioniert es, CLI zeigt den Count-Wert
  als 'Total number of records retrieved'.

## Report-Form (gemessen 2026-12-05, phase-2 validates)

- `groupingsDown` auf `AMOUNT` (Sort Desc) wird von der Plattform ALS Gruppierung
  AKZEPTIERT (der Design-Eskalations-Trigger 'Platform rejects AMOUNT as a
  grouping field' ist NICHT eingetreten).
- ABER: ein Feld darf NICHT gleichzeitig in `<columns>` (selected columns) und
  in `groupingsDown` stehen — Validator: 'columns-field: You can't include
  groupings in the selected columns list: AMOUNT'. Das Design (Zeile 105-106)
  forderte beides; die Plattform erzwingt die Entscheidung.
- Fix: AMOUNT aus `<columns>` entfernt (OPPORTUNITY_NAME/FULL_NAME/STAGE_NAME
  bleiben). Der Betrag bleibt sichtbar — als Gruppen-Header (jede verschiedene
  Summe = eine Gruppe, absteigend = 'largest first', AC7 erhalten); mit
  showDetails=true stehen die Deals unter ihrer Betragsgruppe (Design Zeile 105
  beschreibt genau diesen Modus). KEIN Sort-Ersatz, KEIN stiller Verzicht.
- Report-`<description>`: max 255 chars (zweiter 255er-Fund nach PS/VR —
  auch Report-Metadata unterliegt dem Limit).

## Implementierungs-Entscheidungen (Abweichungen/Veraendernungen zum Design)

- P2-Probe (System-Kontext des Queueable): Queueables laufen in Tests NICHT synchron.
  Der Probe-Test misst daher, was synchron messbar ist: (a) runAs(Rep nur mit Read-PS) legt DM-OCR
  an → keine FLS-Exception im synchronen Pfad (Trigger enqueued nur), (b) Enqueue-Zaehler == 1.
  Der eigentliche System-Kontext-Write wird live uber S1/S3-Readback geprueft. Wenn der Rep im
  Live-Betrieb keine Flags sieht → Eskalation an Architect (Design-Regel).
- Gate liest LIVE-OCRs ueber denselben Service-SOQL wie die Flag-Pflege (1 Query pro Trigger-Invocation).
- Insert in späte Stage: OCRs koennen fuer eine noch nicht existente Opportunity nicht existieren →
  DM-Check beim Insert ist per Defintion leer (ADR-7 erfuellbar).