# SCRUM-550 Notizen (Developer)

Hart erkämpfte Befunde — jede Zeile verifiziert, mit Fundstelle. Nicht der Plan (der steht im Design-Doc).

## Build-Plan (Phasen, Commit pro Phase)
- P1: 6 Objekte + Felder + Account/Case-Felder + Validierungsregel + Layouts
- P2: Apex (KontingentService, RecalcJob, Trigger-Handler, NotifyJob/Scheduler, Migration)
- P3: 3 PS + Agent_Field_Access regenerieren
- P4: Report-Typ + Report
- P5: Testklassen (Engine, Notify, Fls, Migration)
- Deploy: Test-Org phasenweise (Felder zuerst), Validate vor jedem Deploy.

## Org-Fakten (geerbt aus Architect-Notizen, 22.12.2026)
- Case.Priority = High/Medium/Low; „dringend" = High (User-Entscheidung U4).
- ParentId heißt ParentId (nicht ParentAccountId) — SCRUM-521 verifiziert.
- API 67: alle Service-Schreibpfade explizit AccessLevel.SYSTEM_MODE / SOQL WITH SYSTEM_MODE (Enum = SYSTEM_MODE).
- Repo-Checkout git-config = devops-agent → Commits mit `git -c user.name='developer-agent' -c user.email='developer-agent@cline.de'`.

## Repo-Fakten (eigene Befunde)
- Haus-Muster gelesen: GroupRollupService (Level-Walk, DML_CHUNK 50, write-only-on-change),
  GroupRollupEnqueuer/Job (Queueable-Kette, Chunk 2000), CampaignOverBudgetNotifier
  (Inline-Mail + Limits-Check vor Versand, reiner buildMessage), KeyAccountThresholdConfigTrigger
  (Single-Record-Guard), SCRUM424FirstResponseFlsTest (runAs-Muster: Setup-Inserts zuerst,
  fachliches DML in runAs, USER_MODE-Selekt als FLS-Prüfung).
- Formel-Number-Feld: precision 10 scale 0 Haus-Beispiel (Wartungsvertrag_Ende_Tage__c);
  Formula-Präzisionlimit 16 assumed — Wirksame_Stunden (18,2) ggf. auf 16,2 reduziert, Deploy-Validate entscheidet.
- Number-Default: `<defaultValue>0</defaultValue>` (Data_Quality_Score__c).
- Picklist-Shape: valueSetDefinition/sorted=false (CustomerTransfer Status__c).
- MasterDetail-Feld: relationshipOrder 0, reparentableMasterDetail false (OpenOpportunityHistory AccountId__c).
- Report-Typ auf Custom-Object: baseObject = Objekt, sections/columns mit table=Objekt
  (SCRUM483_Meine_Uebergabes; „Report is Obsolete"-Falle bei CustomEntity$-Form).
- Scheduler: Laufzeit-Objekt, kein Deploy — System.schedule in Org-Step;
  03:00 GroupRollupNightly, 04:00 AccountSatisfaction (Vorschlag), 02:00/06:00 reserviert.
  04:00-Kollision mit AccountSatisfactionScheduler möglich → Notiz im Handoff.
- fls-gate: A = fachliches PS pro neuem Feld; B = Zuweisung an „Meerwais Osmani" + „devops-agent";
  C = Testklassen mit neuen Feldern brauchen System.runAs(; D = Feld muss in Agent_Field_Access
  stehen → scripts/agent-field-access.py nach Feldern ausführen und Ergebnis committen.
- PS-Shape: SCRUM547_Realignment_Manager (objectPermissions + fieldPermissions, keine userPermissions).
- Layouts: Account/Case-Layout-Dateien im Repo = master + Delta, NIEMALS Org-Retrieve (Memory 468/469).

## Design-Lücken (im Handoff an Architect melden)
- Design verweist 2× auf „§ 4.4" (Agent-Read-Share Vergabe/Duplicate-Guard) — die Sektion
  existiert im Design-Doc nicht. Implementiert: Share-Vergabe im Engine-Pfad
  (KontingentService) beim Verbrauch + Duplicate-Guard über Share-Query.
- PS-Matrix: niemand hat editable auf Korrektur_von__c/Storniert__c (Engine-Space) —
  Korrektur-Linkung ist damit nur im Systemkontext möglich. Offener Punkt §10 deckt
  AC6-Interpretation bereits ab; im Handoff explizit benennen.