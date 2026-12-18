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