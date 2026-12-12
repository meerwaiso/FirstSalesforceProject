# SCRUM-527 — Quarterly sales forecast with manager adjustments

Authoritative build spec. Architect-Agent, 2026-12-11. Surveyed against `origin/master` @ `1645664`.

## Ziel

Eine automatisch aus Opportunities gerechnete Quartalsprognose je Rep und Manager (Won / Committed / Best Case) mit Manager-Overrides (mit Grund), eingefrorenem Quartals-End-Snapshot, trail-fähiger Sales-Ops-Korrektur und einem Vergleichsreport über die letzten vier Quartale.

## Org-Befunde (verifiziert 2026-12-11, Test-Org, read-only via sf CLI)

1. **Fiskalischer Kalender:** `FiscalYearSettings` = Standard-Kalenderjahr (`IsStandardYear=true`), konfiguriert 2024–2030, kein Offset. ⇒ **Quartal = Kalenderquartal** aus `CloseDate`. Scope: 2026-Q1 … 2027-Q4 (aktuelles + nächstes Fiskaljahr). Annahme dokumentiert: sollte die Firma später auf Fiscal-Offset wechseln, ist die Quarter-Key-Ableitung anzupassen.
2. **ForecastCategory:** Feld existiert auf Opportunity, aber die Picklist enthält **keinen Commit-Wert** (gemessen: Omitted, Pipeline, BestCase, MostLikely, Forecast, Closed; Datenstand: Closed 46, Pipeline 107, Omitted 33). ⇒ Der PO-Fallback greift: **dediziertes Feld `Opportunity.Is_Committed__c`**.
3. **Manager-Kette:** **0 von 8 Usern** haben `ManagerId` gesetzt. Das Design behandelt `ManagerId = null` (Rep ohne Manager sieht nur eigene Zeile, keine Rollup-Zeile). Für die Hierarchie-ACs (7, 11) muss der Tester in Test-Org Manager-Testdaten anlegen (3-stufige Kette + Peer-Branch).
4. **StageName-Werte (exakt, alle active):** offene Stages: Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review; geschlossen: `Closed Won`, `Closed Lost`.
5. **House-Patterns** (origin/master @ 1645664, reused): Trigger→bulkified-Handler mit old+new bei Update (`CaseOpenCountTrigger`), Rebuilder-Batch `without sharing`, chunked, idempotent, per Custom Button, mit Run-Log (`CaseOpenCountRebuilder`, SCRUM-367), `Unique_Key__c`-Upsert-Pattern (`Rep_Quarterly_Target__c`, SCRUM-507), Snapshot-Objekt mit `Snapshot_*__c` (`OpenOpportunityHistory__c`, SCRUM-417), ReportType auf Custom-Objekt (`SCRUM417_OpportunityHistory.reportType-meta.xml`), PS-Naming `_Read`/`_Write`/`_System`/`_Set`.

## ADR — Architektur-Entscheidungen

1. **Apex, nicht Flow.** Die Logik ist nicht-trivial: Multi-Objekt-Recompute (Opportunity → 3 neue Objekte), Manager-Ketten-Walk mit Zykusschutz, Async-Verarbeitung, Immutabilitäts-Guard. Flows haben in diesem Projekt wiederholt Deploy-/Schema-Probleme verursacht; kein vergleichbarer Flow im Repo. Alle house-Prezedenz für Aggregations-/Snapshot-Logik ist Apex.
2. **`Is_Committed__c` statt ForecastCategory** — Befund 2 (kein Commit-Wert in der Picklist, gemessen). Checkbox, Edit für Reps über PS.
3. **Async-Recompute (Batch, `without sharing`), kein synchroner Trigger-DML.** Grund: Trigger-/Service-DML läuft im FLS-Modus des agierenden Users (gemessen SCRUM-505/PR #234) — ein Rep mit nur Read-PS könnte so keine Systemwrites auslösen. Async + `without sharing` umgeht die FLS-Wand systematisch (house: `CaseOpenCountRebuilder`-Doku), ist bulk-sicher (200er-Chunks) und verhindert Trigger-Rekursion. Konsistenzverzögerung ≤ ein Batch-Lauf — von den ACs „ohne manuelle Aktion“ gedeckt.
4. **Sharing über OWD Private + Apex-verwaltete manuelle Shares entlang der Manager-Kette** (Wander über `User.ManagerId`, Zykusschutz, Max-Tiefe 10). Reports respektieren Record-Level-Sharing ⇒ Sichtbarkeits-ACs (7, 8) sind darstellerisch erfüllbar. Peer-Isolation per Konstruktion: Shares gehen nur aufwärts.
5. **Snapshot-Immutabilität per Trigger + transaktions-scopedem Bypass-Flag** (`ForecastGuard.bypass`), das ausschließlich der Korridor-Service setzt. Correction = einziger Schreibpfad nach dem Freeze, mit Trail-Objekt.
6. **Report-Typ im Repo** (Custom-Objekt-ReportType auf `Forecast_Snapshot__c`); Report-**Level**-Sharing („wer darf den Report öffnen“) ist **kein** Quell-Artefakt → Org-Schritt beim Release (house-Befund SCRUM-394).
7. **UI = schlanke LWC** (`forecastQuarterly`): Controller-Queries laufen im User-Mode ⇒ Sharing filtert automatisch (Rep: eigene Zeilen; Manager: eigener Subtree; Peer: nichts). Keine Kettenlogik im Controller nötig. Overrides werden über die LWC gepflegt (Trigger-Guard prüft Subtree-Mitgliedschaft serverseitig).

## Datenmodell

### 1. `Opportunity.Is_Committed__c` — Checkbox
Label „Committed“, `required=false`, default false. Der Committed-Marker des Reps (Befund 2).

### 2. `Forecast_Line__c` — berechnete Zeile je Subject × Quartal
| Feld | Typ | Hinweis |
|---|---|---|
| `Subject__c` | Lookup(User), required | Rep ODER Manager (bei Manager = Rollup-Zeile) |
| `Subject_Type__c` | Picklist (Rep, Manager), required | |
| `Quarter_Key__c` | Text(10), required | Format `2026-Q4` |
| `Quarter_Year__c` | Number(4,0) | house-Kompatibel zu `Rep_Quarterly_Target__c` |
| `Quarter_Number__c` | Number(2,0) | |
| `Unique_Key__c` | Text(255), **External ID** | `Subject__c + '|' + Quarter_Key__c` — Upsert-Pattern (house) |
| `Won_Amount__c` | Currency | Summe `Closed Won` mit CloseDate im Quartal |
| `Committed_Amount__c` | Currency | Summe `Is_Committed__c=true` **nicht** `Closed Lost` (offen oder won; lost per AC4 raus) |
| `Best_Case_Amount__c` | Currency | Summe aller **offenen** Deals (weder won noch lost) mit CloseDate im Quartal |
| `Override_Committed_Amount__c` | Currency, nullable | null = kein Override |
| `Override_Reason__c` | Text(255) | Pflicht, sobald Override gesetzt (Validation Rule) |
| `Override_By__c` | Lookup(User), system | |
| `Override_Date__c` | DateTime, system | |

`OwnerId` = Subject (wird im Service gesetzt). „Original bleibt neben dem Override sichtbar“: `Committed_Amount__c` (gerechnet) und `Override_Committed_Amount__c` koexistieren; Rollups nutzen `COALESCE(Override, Committed)`.

### 3. `Forecast_Snapshot__c` — eingefrorene Zeile je Subject × Quartal
`Subject__c` (Lookup User), `Subject_Type__c`, `Quarter_Key__c`, `Unique_Key__c` (External ID, `Subject|Quarter|SNAP`), `Won_Amount__c` (tatsächlich gewonnen zum Stichtag), `Committed_Effective__c` (erwartet **mit** Override zum Stichtag), `Best_Case_Amount__c`, `Frozen_On__c` (Date, Pflicht = letzter Tag des Quartals). `OwnerId` = Subject. Insert nur durch System (Freeze-Batch); Update/Delete nur über Korridor (Trigger-Guard).

### 4. `Forecast_Correction__c` — Änderungs-Trail
`Snapshot__c` (Lookup, required), `Field_Name__c` (Text(50): `Won_Amount` / `Committed_Effective` / `Best_Case_Amount`), `Old_Value__c` (Currency), `New_Value__c` (Currency), `Reason__c` (Text(255), required), `Corrected_By__c` (Lookup User, Service setzt = running user), `Corrected_Date__c` (DateTime). `OwnerId` = anlegender Sales-Ops-User; Read-Shares an alle Sales-Ops-Inhaber (siehe Sharing).

### 5. Validation Rule `Forecast_Override_Reason_Pflicht__c` (auf `Forecast_Line__c`)
`AND( NOT(ISBLANK(Override_Committed_Amount__c)), ISBLANK(TRIM(Override_Reason__c)) )` → Fehler „Override braucht einen Grund“ (AC10).

## Komponenten (Artefakte)

**Trigger** (`force-app/main/default/triggers/`)
- `OpportunityTrigger` — after insert/update/delete/undelete: sammelt betroffene `(OwnerId, Quarter_Key)`-Paare — bei Update **old UND new** (Owner-Wechsel ⇒ AC6; CloseDate-Wechsel ⇒ AC5; `Is_Committed__c`-Wechsel; Stage-Wechsel über won/lost-Grenze ⇒ AC3/AC4) — und enqueued den Re-Compute-Batch. Kein DML im Trigger (house: `CaseOpenCountTrigger`).
- `ForecastLineTrigger` — before update/delete: (a) berechnete Felder (`Won/Committed/Best_Case`) nur änderbar mit `ForecastGuard.bypass`; (b) Override-Felder nur wenn running user `SCRUM527_Forecast_Manager` hält **und** der Subject in dessen Manager-Subtree liegt **und** `Subject_Type__c='Rep'` — sonst `addError`; (c) Delete: für alle gesperrt („Delete: nobody“, PO).
- `ForecastSnapshotTrigger` — before update/delete: `addError('Snapshot eingefroren')` außer `ForecastGuard.bypass` (einziger Nutzer: `ForecastCorrectionService`). Insert nur per Batch.

**Klassen** (`force-app/main/default/classes/`, alle systemschreibenden `without sharing`)
- `ForecastGuard` — Utility: statisches `bypass`-Flag (transaktions-scoped), `ancestorsOf(UserId)` (Manager-Ketten-Walk, Zykusschutz via visited-Set, Max-Tiefe 10), `hasPermissionSet(userId, devName)` (gecacht, 1 SOQL/Transaktion).
- `ForecastRecalcService` — Kern: für betroffene (Rep, Quartal)-Paare **eine** GROUP-BY-Aggregations-SOQL über Opportunities (kein SOQL im Loop), drei Beträge je Pair, Upsert der Rep-Zeilen (`Unique_Key__c`), dann Manager-Rollups: je affected Rep-Zeile für jeden Vorfahren die drei Beträge (effective committed = coalesce) aufsummieren, Manager-Zeilen upserten; danach Share-Maintenance (diff gegen bestehende `Forecast_Line__Share`, nur fehlende einfügen).
- `ForecastRecalcBatch` — Database.Batchable über (Rep, Quartal)-Paare, 200er-Chunks, ruft Service; wird vom Trigger enqueued.
- `ForecastRebuilder` — house-Muster SCRUM-367: Vollkorrektur aller aktiven User × 8 Quartale des Scopes, idempotent, per Custom Button (`sforce.apex.execute`) und anonym Apex startbar; Erstbefüllung + Heilung; optional Run-Log-Zeile (house `*RebuildRun__c`-Muster — hier ohne eigenes Log-Objekt: `System.schedule`-Status genügt, scope-haltend).
- `ForecastFreezeBatch` — parameterisiert mit `Quarter_Key` (Testbarkeit!): liest alle Lines des Quartals (1 Query), erstellt Snapshot-Zeilen je Rep **und** je Manager mit `Frozen_On__c` = Quartalsende, Upsert über `Unique_Key__c`; überspringt ein bereits bestehendes Quartal (einmaliger Freeze); setzt Shares (Rep/Manager-Kette Read; Sales-Ops-Inhaber Edit).
- `ForecastFreezeScheduler` — nightly (house-Scheduler-Muster): wenn das letzte Quartalsende vor heute liegt **und** für dieses Quartal noch keine Snapshots existieren → `ForecastFreezeBatch` mit dem abgeschlossenen Quartal. Kein Retry-Loop; nächste Nacht heilt erneut (house-Entscheidung SCRUM-367).
- `ForecastCorrectionService` — `@AuraEnabled`: Parameter snapshotId + bis zu 3 Feldkorrekturen (je alt/neu + Grund, Grund Pflicht). Guard: running user hat `SCRUM527_SalesOps` (PSA-Query) sonst Exception; Snapshot muss eingefroren sein (`Frozen_On__c <= today`). Pro Korrektur: `Forecast_Correction__c`-Zeile (old/new/reason/user/timestamp) + `ForecastGuard.bypass = true` + Snapshot-Update + Read-Share an Sales-Ops-Inhaber. Eine Transaktion, Reihenfolge: erst Trail, dann Update.
- `ForecastQuarterlyController` — `@AuraEnabled` für die LWC: `getOwnForecast()` (eigene Zeilen), `getTeamForecast()` (Zeilen, auf die der running user Zugriff hat = Subtree-Rollups), `saveOverride(lineId, amount, reason)`. **User-Mode-Queries ohne Sharing-Bypass** — die Sichtbarkeit kommt aus den Shares (ADR 4/7).

**LWC**
- `forecastQuarterly` — Quartalsübersicht (8 Quartale des Scopes): Rep sieht eigene Zeilen (drei Beträge + Override-Anzeige); Manager sieht eigene Rollups + Subtree-Zeilen; Override-Dialog (Betrag + Grund) nur für Manager auf Rep-Zeilen im Subtree. Platzierung (App-Page/Tab) = Org-Schritt (App Builder), an Tester/DevOps zu übergeben.

**Report**
- ReportType `SCRUM527_Forecast_Vs_Actual` auf `Forecast_Snapshot__c` (Repo: `force-app/main/default/reportTypes/`, house-Muster `SCRUM417_OpportunityHistory`). Spalten Namen **erst nach Deploy des Typs** über die Analytics-API ermitteln (`sf api request rest /services/data/v62.0/analytics/reportTypes/SCRUM527_Forecast_Vs_Actual`) — nie ableiten (house-Befund SCRUM-394/414). `<scope>` aus `scopeInfo` des Typs ablesen (erwartet `org`/`allusers`; Sharing filtert zusätzlich). Gruppierung: `Subject_Type__c`, dann Subject; Filter: letzte vier Quartale (relativ, z. B. über `Frozen_On__c`-Filter — exakte Column/Filter-Namen via API). Report-Level-Sharing = Org-Schritt beim Release.

**Permission Sets** (`force-app/main/default/permissionsets/`, house-Naming)
- `SCRUM527_Forecast_Read` — Object-Read + Field-Read auf `Forecast_Line__c`, `Forecast_Snapshot__c` (alle Felder); Opportunity: Read+Edit auf `Is_Committed__c`. → an **alle Sales Reps**.
- `SCRUM527_Forecast_Manager` — included PS: `SCRUM527_Forecast_Read`; zusätzlich Edit auf `Override_Committed_Amount__c`, `Override_Reason__c`, `Override_By__c`, `Override_Date__c` (Service setzt By/Date im User-Mode ⇒ Edit nötig). → an **alle Manager**.
- `SCRUM527_SalesOps` — Read auf alle drei Objekte + alle Felder; Create auf `Forecast_Correction__c` (+ alle Felder); Edit auf `Forecast_Snapshot__c`: `Won_Amount__c`, `Committed_Effective__c`, `Best_Case_Amount__c`. → an **Sales-Ops/User mit Korrekturauftrag**.
- **Kein `_System`-PS nötig** und das ist eine Design-Entscheidung, nicht eine Lücke: alle Systemwrites laufen in `without sharing`-Batches/Queueables (System-Kontext, FLS-bypass) — Begründung in ADR 3 + house-Befund SCRUM-505. Der synchrone User-Mode-Pfad (Override-Edit, Korrektur) trägt seine eigenen PS (`_Manager`, `_SalesOps`).
- **Zuweisungs-Pflicht (house-Regel, 6× verletzt):** jedes PS wird nach dem Deploy assigned an (a) den CLI-Target-Org-User und (b) die menschlichen Test-Accounts, und die Zuweisung wird read-back-geprüft (`PermissionSetAssignment`-Query + ein Feld durch eine echte Session). Ohne Zuweisung ist die Feature live und unsichtbar.
- FLS-Quelle: die Standard-Quellfelder (`CloseDate`, `Amount`, `OwnerId`, `StageName`) laufen über die bestehende Profil-CRUD (Reps editieren Opportunities bereits; Rebuilder liest im System-Kontext). **Neu** ist nur `Is_Committed__c` — expliziter Grant im `_Read`-PS (fls-gate-konform).

## Sharing-Modell (explizit)

- OWD der drei neuen Objekte: **Private** (Objekt-Default, keine Org-Änderung). Bestehende OWD unverändert — „no impact“ auf OWD/Role-Hierarchy.
- **Rep-Zeile** (Owner = Rep): manuelle Shares **Edit** an jeden Vorfahren der Manager-Kette des Reps (Override-Fähigkeit + Rollup-Eingang).
- **Manager-Zeile** (Owner = Manager): manuelle Shares **Read** an jeden Vorfahren (Vorgesetzter sieht Rollup + damit Peerteams des Managers darunter — AC7).
- **Snapshot:** zum Freeze-Zeitpunkt dieselben Grants wie die entsprechende Line (Kette Read; Sales-Ops-Inhaber **Edit** für Korrektur).
- **Correction:** Read-Share an alle Inhaber des `_SalesOps`-PS bei der Korrektur.
- **Peer-Isolation:** Shares gehen ausschließlich aufwärts — ein Peer erhält von diesem Zweig keine Share (AC7).
- **Rep ohne Manager** (`ManagerId=null`, aktuell 0/8 Usern): nur eigene Zeile, keine Rollup (AC8).
- **Rep-Wechsel/Abgang (AC11):** Zeilen werden nur bei Opportunity-Änderungen neu gerechnet, nie bei User-Änderungen ⇒ Vergangenheitszahlen unverändert. **Pro-Zeilige Manager-Kette (User-Punkt 3):** jede Zeile friert ihre Vorfahrenkette bei Create in `Manager_Chain__c` ein (`;`-separiert, nearest-first); Shares folgen dieser **persistierten** Kette — nicht dem live `ManagerId`. Damit stehen Zahlen UND Shares alter Zeilen an der eingefrorenen Kette; ein Managerwechsel schreibt beides nicht um (Architekt: AC11 erst komplett, wenn beide an der eingefrorenen Kette stehen). Altdaten ohne Chain: Fallback auf die Live-Kette.
- **Verifikation:** Shares werden per Apex mit **benannten Apex-Sharing-Reasons** inserted (User-Punkt 3 ersetzt `RowCause Manual`): `Forecast_Hierarchy__c` (Forecast_Line__c + Forecast_Snapshot__c) und `Correction_Trail__c` (Forecast_Correction__c) — via `Schema.<Obj>.RowCause.<Reason>` + `Database.insert(..., AccessLevel.SYSTEM_MODE)`. Bewiesen im Testlauf (Insert + runAs-Leseprobe, AC7/AC11).

## Governor-Limits (Mitigation)

- Eine Aggregations-SOQL pro Batch-Chunk (GROUP BY OwnerId/Quartal), **kein SOQL im Loop**; User-Map (ManagerId) 1× je Transaktion; Share-Diff 1× je Chunk.
- Chunks à 200 Paare (house), Batchable ⇒ Import von 200 Opportunities skaliert; Rekursion unmöglich (Batch schreibt nur Forecast-Objekte, nie Opportunities).
- Freeze-Batch: 1 Query pro Quartal, Upsert chunked; Scheduler ist idempotent (Existenz-Check).
- Test-Strategie: Apex-Tests für AC1–6 (Recompute inkl. old+new Owner/Quartal), AC9/10 (Override + Grund), AC12/13 (Freeze-Immutabilität + Korrektur-Trail), Sharing-ACs 7/8 per `runAs` (positiv **und** negativ — house-Regel: kein Ticket ohne Negative-Access-Test), Rollup-nutzt-Override. E2E (Playwright) für LWC + Report beim Tester.

## Bekannte Einschränkungen / Offene Punkte (blocken die Implementierung NICHT)

- [ ] **Keine rückwirkenden Snapshots** für vor Deploy liegende Quartale (2026-Q1…Q3): „die Zahlen dieses Tages“ sind nicht rekonstruierbar. Erster Freeze: 2026-Q4 (Job-Lauf 2027-01-01). Der Report füllt sich ab dann quartalsweise; AC14 ist damit erst ab 2027-Q3-Ende vollständig füllbar. → PO-Kenntnisnahme; Tester beweist AC12/AC14 mit **parameterisiertem** Freeze-Batch über Testdaten (dafür ist `Quarter_Key` als Batch-Parameter spezifiziert).
- [ ] **Test-Org hat 0 User mit `ManagerId`** → Tester legt Hierarchie-Testdaten an (3-stufige Kette + Peer-Branch) vor AC7/AC11.
- [ ] **Report-Level-Sharing** (wer darf den Report öffnen) + **LWC-Platzierung** (App Builder) = Org-Schritte beim Release/Test → @devops-agent bzw. Tester-Umgebung, nicht im Quell-Code.
- [ ] **Fiscal-Offset-Annahme:** Kalenderquartal gilt, solange `FiscalYearSettings` Standard-Jahr ist (Befund 1). Bei späterem Wechsel: Quarter-Key-Ableitung revisited.

## Technische Akzeptanzkriterien (zusätzlich zu den 14 PO-ACs)

1. Alle Artefakte deployen clean gegen Test-Org (kein Profil-Edit, keine OWD-Änderung).
2. `fls-gate.py` grün: jedes neue/geänderte Feld nennt ein PS; jedes PS hat Zuweisung mit Read-Back.
3. Apex-Gate (`scripts/apex-gate.sh`) grün für alle neuen Testklassen; Negative-Access-Test gegen eingeschränkten User vorhanden.
4. Share-Insert-Verifikation als Testbeweis — Mechanik per User-Punkt 3 von `RowCause Manual` auf benannte Apex-Sharing-Reasons umgestellt (`Forecast_Hierarchy__c` / `Correction_Trail__c`), verifiziert über Insert + runAs-Leseprobe.
5. Rebuild idempotent: zweiter Lauf ändert keine Werte (Upsert über `Unique_Key__c`).
