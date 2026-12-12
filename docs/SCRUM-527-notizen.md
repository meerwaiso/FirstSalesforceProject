# SCRUM-527 — Notizen (Architect)

Hart erkämpfte Befunde, damit sie eine Kompression nicht verschluckt. Stand: 2026-12-11.

## Org-Fakten (Test-Org, gemessen 2026-12-11, read-only)

- `FiscalYear` ist als sObject **nicht querybar** — weder `-t` noch plain: „sObject type 'FiscalYear' is not supported". Die Kalenderdaten liegen in **`FiscalYearSettings`** (Spalten: Id, PeriodId, StartDate, EndDate, Name, IsStandardYear, YearType, QuarterLabelScheme, QuarterPrefix, …). Werte: 2024–2030, alle `IsStandardYear=true`, `YearType=Standard` ⇒ Kalenderquartal, kein Offset.
- `Opportunity.ForecastCategory` existiert (Picklist), Werte **ohne Commit**: Omitted, Pipeline, BestCase, MostLikely, Forecast, Closed (alle active). Datenverteilung: Closed 46, Pipeline 107, Omitted 33 (186 Opps). ⇒ dediziertes `Is_Committed__c`.
- `StageName` exakte Werte: Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review, **Closed Won**, **Closed Lost**.
- **0 von 8 Usern** mit `ManagerId` ≠ null. Hierarchie-ACs brauchen Testdaten vom Tester.
- Org-Aliases: `Test-Org` (devops-agent@cline.test), `Prod-Org` (devops-agent@cline.de), **kein** Default-User gesetzt.

## Repo-Fakten (origin/master @ 1645664, gesurveyt 2026-12-11)

- Shared-Checkout stand auf `feature/SCRUM-424-first-response` mit modificierten fremden Dateien ⇒ Arbeit IMMER im Worktree: `scratch/wt-527`, Branch `feature/SCRUM-527-forecast` von origin/master.
- `git config user.name` = **devops-agent** ⇒ Commit mit `-c user.name='architect-agent' -c user.email='architect-agent@cline.de'`.
- House-Patterns: `CaseOpenCountTrigger` (Handler, old+new bei Update), `CaseOpenCountRebuilder` (without sharing, 200er-Chunks, idempotent, Custom Button, SCRUM-367), `Rep_Quarterly_Target__c` mit `Unique_Key__c`-Upsert (SCRUM-507), `OpenOpportunityHistory__c` Snapshot-Muster (SCRUM-417), ReportTypes im Repo: `SCRUM417_OpportunityHistory`, `SCRUM483_Meine_Uebergabes`.
- PS-Naming-House: `SCRUMNNN_Feature_Read/_Write/_System/_Set`.

## Design-Entscheidungen (Kern, Details in SCRUM-527-design.md)

- **Async-Recompute** (Batchable without sharing), weil Trigger-/Service-DML im FLS-Modus des agierenden Users läuft (SCRUM-505 Messung) — synchron hätte jeder Rep ein _Write-PS gebraucht.
- Sharing: OWD Private + manuelle Shares **nur aufwärts** entlang `ManagerId`-Kette (Zykusschutz, Max-Tiefe 10). Peer-Isolation per Konstruktion. Report respektiert Record-Sharing.
- Freeze-Batch **parameterisiert** (`Quarter_Key`) — sonst sind AC12/AC14 in Test-Org unbeweisbar (nächster echter Quartalsende 2026-12-31).
- Keine rückwirkenden Snapshots für 2026-Q1…Q3 (nicht rekonstruierbar) — PO-Kenntnisnahme, nicht blockierend.
- Kein `_System`-PS: alle Systemwrites im System-Kontext; User-Mode-Pfade tragen `_Manager`/`_SalesOps`.
- Report-Spaltenamen erst **nach** Deploy des ReportTypes via Analytics-API (`sf api request rest /services/data/v62.0/analytics/reportTypes/<Type>`), `<scope>` aus `scopeInfo` — nie ableiten (SCRUM-394/414-Befunde).
- Report-**Level**-Sharing + LWC-Platzierung = Org-Schritte (nicht im Quell-Code).

## Offene Prüfpunkte für Developer

- Manuelle Shares per Apex auf Custom-Objekt (`Forecast_Line__Share`, RowCause Manual): im ersten Test beweisen (Insert + runAs-Leseprobe); falls Objekt-Metadata nicht trägt → sharingModel/Sharing-Settings nachziehen.
- PS-Zuweisung nach Deploy an CLI-User + Test-Accounts, Read-Back (house-Regel, 6× verletzt).
