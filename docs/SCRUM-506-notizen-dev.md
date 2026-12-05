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

## Implementierungs-Entscheidungen (Abweichungen/Veraendernungen zum Design)

- P2-Probe (System-Kontext des Queueable): Queueables laufen in Tests NICHT synchron.
  Der Probe-Test misst daher, was synchron messbar ist: (a) runAs(Rep nur mit Read-PS) legt DM-OCR
  an → keine FLS-Exception im synchronen Pfad (Trigger enqueued nur), (b) Enqueue-Zaehler == 1.
  Der eigentliche System-Kontext-Write wird live uber S1/S3-Readback geprueft. Wenn der Rep im
  Live-Betrieb keine Flags sieht → Eskalation an Architect (Design-Regel).
- Gate liest LIVE-OCRs ueber denselben Service-SOQL wie die Flag-Pflege (1 Query pro Trigger-Invocation).
- Insert in späte Stage: OCRs koennen fuer eine noch nicht existente Opportunity nicht existieren →
  DM-Check beim Insert ist per Defintion leer (ADR-7 erfuellbar).