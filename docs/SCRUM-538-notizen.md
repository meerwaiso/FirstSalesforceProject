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