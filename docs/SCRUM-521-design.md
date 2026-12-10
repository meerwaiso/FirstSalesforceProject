# SCRUM-521 — Design: Group Revenue Roll-up über Account-Hierarchien (Key Account Groups)

Autor: architect-agent · Branch: `feature/SCRUM-521-group-revenue-rollup` · Basis: origin/master @ `8c76fcc`
Dieses Dokument ist die verbindliche Build-Spec. Jira-Kommentare sind Diezustellung; bei Namensabweichung gilt HIER.

## Ziel

Jeder Account trägt automatisch seine eigenen Umsatzkennzahlen (won 12 M, offene Pipeline) und die
gesamter Gruppen-Kennzahlen (inkl. Nachkommenzahl, beliebige Tiefe); Gruppen oberhalb eines
Sales-Ops-editierbaren Schwellenwerts werden automatisch als Key-Account-Gruppe-markiert.

## ADR-1: Apex, kein Flow

- Erforderlich: Rekursion über beliebig tiefe Hierarchies, Cross-Objekt-Aggregation
  (Opportunity → Account → Ahnenkette), Zyklusverhinderung, asynchrone Bulk-Verarbeitung.
  Flows rekurrieren nicht (Interview-Grenzen, keine Schleife über Vorfahrenketten) — Flow scheidet aus.
- Haus-Default Apex bei nicht-trivialer Logik; existierende Muster:
  `LeadScoreConfigTrigger` + `LeadScoreRebuilder` (SCRUM-516, Schwellenwert-Muster),
  `CommissionStatementLineRollupHandler` (SCRUM-507, Aggregat-Rollup-Muster).
- apiVersion 67.0 (`sfdx-project.json` sourceApiVersion).

## ADR-2: Schwellenwert = Custom-Object + Config-Trigger + Full-Scan-Batch (Haus 516, 1:1)

- Neues Objekt `Key_Account_Threshold__c` mit Feld `Threshold_Won_Revenue__c` (Currency,
  Precision wie Opportunity.Amount — Developer per Describe bestätigen).
- Single-Record-Konvention: After-Insert-Trigger blockiert einen zweiten Record per `addError`.
- After-Update-Trigger (nur bei Änderung von `Threshold_Won_Revenue__c`): **ein**
  `executeBatch` pro Trigger-Aufruf (Storm-Mitigation wie SCRUM-516), `try/catch` — ein
  fehlgeschlagener Rebuild darf das Speichern der Config nie sterßen lassen.
- `GroupThresholdReevalBatch` (Batchable): vollständiger Account-Scan in Chunks →
  `Percent_of_Threshold__c` NEU für alle Accounts, `Is_Key_Account_Group__c` flippt nur wo
  der Vergleich kippt. Damit „Threshold-Änderung von Sales Ops ohne IT" AC erfüllt.
- Warum kein Custom Metadata / `$Setup`-Formel: FLS auf Custom Metadata ist nicht pro
  Profil vergbar; PO verlangt „Edit nur Sales Ops" → Object + Permission Set ist das Hausmuster.

## ADR-3: Recalc = ereignisgesteuert, async (Queueable), dedupliziert

- **Opportunity-Trigger** (after insert/update/delete/undelete): relevante Accounts
  (Amount, StageName, CloseDate, AccountId geändert) dedupen → `GroupRollupJob` (Queueable)
  enqueuen; Payload in Chunks à 2000 Ids, Verkettung bei mehr.
- **Account-Trigger**:
  - before update: Zyklusprüfung bei `ParentAccountId`-Änderung (siehe unten);
  - after insert: wenn `ParentAccountId != null` → Vorfahren-Kette neu recalcen
    (Nachkommenzahl + Gruppen der Ahnen ändern sich);
  - after update: nur bei `ParentAccountId`-Änderung → alte UND neue Wurzel-Teilbaum neu;
  - after delete/undelete: Vorfahren des (ehemaligen) Parents neu recalcen.
- **Warum async:** (a) Import-Transaktionen bleiben schlank (Bulk-AC: hunderte Accounts,
  tausende Deals — der Import-Transaction-Teil macht nur Zyklusprüfung + Enqueue);
  (b) async Apex läuft ohne Acting-User → die Rollup-Felder brauchen bei Benutzern nur
  READ-FLS, kein Edit (entspricht der PO-CRUD-Matrix „system-calculated, no manual
  Create/Edit/Delete"). Haus-Befund SCRUM-505: synchroner Trigger-/Service-DML läuft im
  FLS-Modus des Acting Users — daher KEIN synchroner DML auf Rollup-Feldern.
  Developer verifiziert das mit einem Probe: als User mit nur Read-PS eine Opportunity
  ändern, Job läuft, Felder geschrieben, kein FLS-Fehler.
- **Rekursions-Schutz:** Recalc-DML ändert ausschließlich Rollup-Felder; der Trigger
  reagiert nur auf `ParentAccountId`-Änderungen → kein Re-Enqueue. Zusätzlich statisches
  `hasFired`-Flag wie `AccountLockClearHandler`.
- Latenz: Sekunden (Queueable-Start). AC „ohne manuelle Aktion" erfüllt.

## Recalc-Algorithmus (`GroupRollupService.recalc(Set<Id> affectedAccountIds)`)

1. **Eigene Kennzahlen:** genau 2 Aggregat-SOQL pro Job-Aufruf (nicht pro Account):
   - `SELECT AccountId, SUM(Amount) FROM Opportunity WHERE AccountId IN :ids AND IsWon = true AND CloseDate >= LAST_N_MONTHS:12 GROUP BY AccountId`
   - `SELECT AccountId, SUM(Amount) FROM Opportunity WHERE AccountId IN :ids AND IsClosed = false GROUP BY AccountId`
   (Feldnamen IsWon/IsClosed/Amount/CloseDate/AccountId sind Standard — Developer per
   Describe gegen das Org bestätigen.)
2. **Betroffene Wurzeln:** für jeden affected Account die Ahnenkette hochlaufen
   (Level-weise Queries `WHERE Id IN :levelIds`, `Map<Id,Id>` parentOf, besuchte-Ids-Set
   gegen Endlosschleife bei Alt-Bestand, Depth-Cap 100). Bei Parent-Move: Kette vom ALTN
   und vom NEUEN Parent. Menge der zu behandelnden Wurzeln dedupen.
3. **Teilbaum-Summen:** pro Wurzel R: Level-weise BFS über `ParentAccountId IN :level`
   (ebenfalls Depth-Cap + visited-Set), Teilbaum-Summen aus den eigenen Kennzahlen →
   `Group_Won_Revenue_12M__c`, `Group_Open_Pipeline__c`, `Descendant_Count__c` für ALLE
   Accounts des Teilbaums (identischer Wert pro Gruppe — „topmost shows whole-group total").
4. **Markierung:** pro Account aus Schritt 3: `Percent_of_Threshold__c =
   Group_Won / Threshold * 100` (Number(5,1); Threshold null/0 → Feld leer),
   `Is_Key_Account_Group__c = (Group_Won > Threshold)`.
5. **DML:** Chunks à 200, `Database.update(..., false)`; Fehler einzeln loggen und
   Fortsetzen (ein kaputter Record stoppt keine Gruppe), Endergebnis per System.debug-WARN.
6. **Merge-Abdeckung:** Merge = Detail-Account Delete (after delete → Ahnen) +
   Re-Parenting der Kinder (after update → alte+neue Wurzel) + Opportunity-Umhängung
   (Opportunity-Trigger). Alle Pfade greifen; kein Sonderfall nötig.

## Zyklusverhinderung (`GroupRollupTrigger`, before update)

- Direkt: `ParentAccountId == Id` → `addError('Eine Account-Gruppe darf nicht ihr eigener
  Vorfahre sein (Zyklus).')` — Wortlaut final im Code, deutlich, deutsch.
- Mehrstufig, bulkifiziert: aller Changes `ParentAccountId`-Werte sammeln → Level-weise
  Ahnen-Queries (max. Depth-Cap 100 Queries, `Map<Id,Id>`) → für jeden geänderten Account
  von seinem neuen Parent hochlaufen; erreicht der Weg die eigene Id → `addError` mit
  Account-Name. Kein SOQL in Schleifen.
- Der Guard läuft immer (kein Feature-Flag) → Zyklen können nie entstehen; Alt-Bestand
  (falls Org einen hat) bricht die Abwärts traversal nicht (visited-Set).

## Felder (Account) — exakte Namen

| API-Name | Typ | Zweck |
|---|---|---|
| `Own_Won_Revenue_12M__c` | Currency | eigene won-Umsätze letzte 12 Monate |
| `Own_Open_Pipeline__c` | Currency | eigene offene Pipeline |
| `Group_Won_Revenue_12M__c` | Currency | Gruppen-Summe won 12 M |
| `Group_Open_Pipeline__c` | Currency | Gruppen-Summe offene Pipeline |
| `Descendant_Count__c` | Number(10,0) | Anzahl Nachkommen-Accounts (alle Ebenen) |
| `Is_Key_Account_Group__c` | Checkbox (default false) | automatische Gruppen-Markierung |
| `Percent_of_Threshold__c` | Number(5,1) | Nähe zum Schwellenwert — NUR Sales Mgmt/Sales Ops (FLS) |
| `Is_Group_Root__c` | Checkbox, Formula `ISBLANK(ParentAccountId)` | Report-Filter „eine Zeile pro Gruppe" |

- Currency-Precision an `Opportunity.Amount` angleichen (Developer per Describe).
- **Kollisionsbefund:** `Is_Key_Account__c` existiert bereits (SCRUM-471, manuell,
  „No scoring, no revenue rule, no automatic assignment"). NICHT umwidmen — neues Feld
  heißt `Is_Key_Account_Group__c`, beide Koexistenz ist beabsichtigt.
- Layout-Delta: die 5 Kennzahlen + Markierung auf das Classic `Account-Account Layout`
  (NUR Delta auf master-Datei, niemals org-retrieved Layout committen — Befund 468/469).
  `Percent_of_Threshold__c` und `Is_Group_Root__c` nicht ins Layout.

## Permission Sets (nur PS, nie Profil — Hausmuster SCRUM321/327/329)

1. `SCRUM521_GroupFigures_Read` — Lese-FLS: alle 6 sichtbaren Account-Felder
   (ohne `Percent_of_Threshold__c`). Zielgruppe: alle Sales Users inkl. Reps.
2. `SCRUM521_GroupInsights_Read` — Lese-FLS: `Percent_of_Threshold__c` (+ dieselben
   Basis-Felder wie Read-PS). Zielgruppe: Sales Management, Sales Operations.
3. `SCRUM521_Threshold_Admin` — Object-CRUD + Feld-Lese-/Edit-FLS auf
   `Key_Account_Threshold__c`. Zielgruppe: Sales Operations ONLY.
- Keinerlei Edit-Recht auf Rollup-Felder für Menschen (System schreibt async).
- `scripts/fls-gate.py`: jedes neue Feld muss in mindestens einer PS vorkommen —
  Formula-Checkboxen ebenso wie Currency/Number/Checkbox.
- **Zuweisung ist Pflicht, nicht optional** (Befund 382/386/388/390/398/421): Test-Org →
  an CLI-Target-User + menschlichen Test-Account zuweisen und EIN Feld über eine echte
  Session read-back; Prod → Org-Step beim Release (Read-PS an alle Sales Users, z. B. über
  Public Group falls vorhanden), Owner @devops-agent.

## Report

- Neuer Report im bestehenden Ordner `Sales`: `Schluesselkunden_Gruppen`
  (deutsche Haus-Nomenklatur).
- Report-Type: Standard-Accounts-Report-Type — Developer ermittelt den exakten API-Namen
  und ALLE Spaltennamen über die Analytics API
  (`sf api request rest /services/data/v62.0/analytics/reportTypes/<typeDevName>`),
  niemals raten (Hausregel; 404 = abgelaufenes Token, `sf api request rest` erneuert selbst).
  Fehlende Custom-Felder im Standard-Typ → eigener Report-Type nach Hausmuster
  (`SCRUM417`/`SCRUM483` in `reportTypes/`).
- Filter: `Is_Key_Account_Group__c = TRUE` UND `Is_Group_Root__c = TRUE` → eine Zeile pro Gruppe.
- Spalten: Account-Name, `Group_Won_Revenue_12M__c`, `Group_Open_Pipeline__c`,
  `Descendant_Count__c`. Sortierung: Group-Won absteigend („largest first").
- `<scope>org</scope>` (source-persistable, Befund 394) — Sales Management sieht alle.
- Report-Level-Sharing („wer darf öffnen") ist NICHT in der Quelle → Org-Step,
  Owner @devops-agent beim Release.

## Sharing-Modell

Keine Auswirkung: Account-OWD unverändert, keine Sharing Rules, keine Rollen-Änderung.
Restriktion erfolgt ausschließlich über FLS (Feld, nicht Satz) — Betrachter sehen die
Werte auf Accounts, die sie ohnehin lesen dürfen (PO-Notiz).

## Governor-Limits & Bulk

- Kein SOQL in Schleifen: Ahnen-Walk und Teilbaum-BFS level-weise mit IN-Bind-Sets.
- Exact 2 Aggregat-SOQL pro Recalc-Job-Aufruf.
- Queueable-Payload Chunks à 2000 Ids + Verkettung; DML Chunks à 200.
- Bulk-Import-AC: Import-Transaktion = Zyklusprüfung (≤ Depth-Cap Queries) + Enqueue;
  die schwere Arbeit liegt im Job.
- Config-Trigger-Storm: ein `executeBatch` pro Trigger-Aufruf (Haus 516).
- Depth-Cap 100 mit visited-Set; Grenzüberschreitung → System.debug-WARN.
- Test-Org: nur EIN breiter Apex-Test-Run gleichzeitig (Befund 394) — Developer deployt
  mit `--test-level RunSpecifiedTests --tests <eigene Klassen>`; volle Suite = CI.

## Technische Acceptance Criteria (Developer/Tester)

1. Zyklus: direkter Self-Parent UND indirekter 3-stufiger Zyklus werden mit deutscher
   `addError`-Meldung abgelehnt; legitimes Re-Parenting succeeds (positiver Gegenproof).
2. Gruppe Holding → Tochter → Verzweigung: Holding zeigt Summe über alle Ebenen und
   `Descendant_Count__c` = Anzahl aller Nachkommen.
3. Move Tochter aus Gruppe A → B: beide Gruppenupdated (Test ruft Service synchron;
   Trigger-Test prüft Enqueue für alte + neue Wurzel).
4. Deal won/lost/deleted/undelete → Kennzahlen korrekt (Aggregat-Filter: won nur
   `IsWon=true AND CloseDate >= LAST_N_MONTHS:12`; pipeline alle `IsClosed=false`).
5. Account-Delete → Kennzahlen der Ahnenaktualisiert.
6. Threshold: Gruppe oberhalb → ALLE Mitglieder `Is_Key_Account_Group__c = true`;
   Threshold-Erhöhung durch Sales Ops → Markierungen verschwinden ohne IT
   (Batch im Test via `Database.executeBatch` synchron ausführbar).
7. Restricted User (`System.runAs`): `getDescribe().isAccessible() == false` für
   `Percent_of_Threshold__c` (Haus-Regel 430/470: Describe-Assert, kein try/catch-SELECT-
   Probe; im Try nur das SELECT, Flag im Catch). Positiv: Sales-Mgmt-User sieht es.
8. Bulk: 250 Accounts + 2500 Opportunities über den Trigger-/Service-Pfad, Test-Governor
   gilt — Summen korrekt, kein Limit-Verstoß.
9. FLS-Test-Paar nach Hausmuster (z. B. `SCRUM382...Test` / `...FlsTest`, v67.0-Manifest
   `scrum521-phase3-apextests.xml`-Form).
10. Playwright-E2E für Report-AC (Haus-Spec-Form `SCRUM-378_lead-nachfassliste.spec.ts`):
    Report öffnet, nur Root-Zeilen von Key-Gruppen, Sortierung absteigend. frontdoor.jsp,
    kein `networkidle`.
11. Negativ-Zugriffstest gegen restricted User ist Teil der Test-Evidenz (AC #9 im Ticket).
12. Regression: bestehende Account-/Opportunity-Trigger laufen weiter
    (betroffene Testklassen mitlaufen lassen).

## Testklassen (Developer)

- `GroupRollupServiceTest` — Logik: eigene/Gruppen-Kennzahlen, Tiefe, Move, Delete,
  Markierung, Threshold-Reeval, Bulk (AC 2–6, 8).
- `GroupRollupTriggerTest` — Zyklus-Meldungen, Enqueue-Verhalten bei Insert/Update-Parent/
  Delete (AC 1, 3-Enqueue, 5).
- `SCRUM521_GroupFiguresFlsTest` — FLS-Paar, Describe-basierter Negativproof (AC 7, 11).

## Manifest-/Deploy-Phasen (Hausmuster scrum516)

- `manifest/scrum521-phase1-fields.xml` — Objekt, Felder, Layout-Delta.
- `manifest/scrum521-phase2-ui.xml` — Report (+ ggf. Report-Type).
- `manifest/scrum521-phase3-apex-ps.xml` — Klassen, Trigger, Permission Sets.

## Befunde aus der Repo-Analyse (origin/master @ 8c76fcc)

1. `Is_Key_Account__c` existiert bereits (SCRUM-471, manuell) → neues Feld
   `Is_Key_Account_Group__c`, keine Umwidmung.
2. Account hat aktuell genau einen Trigger (`AccountLockGuard`, before update, leert nur
   `Lock_Reason__c` bei Unlock — blockiert keine Updates). Der neue `GroupRollupTrigger`
   ist der zweite before-update-Account-Trigger: Abweichung vom Kommentar „Ein Trigger pro
   Objekt"; Begründung: Trennung der Belange, unterschiedliche Felder, alphabetische
   Trigger-Reihenfolge irrelevant. Developer bestätigt In-Test-Interferenzfreiheit.
3. Opportunity trägt bereits ~10 Trigger — Mehrfach-Trigger pro Objekt ist dort
   de-facto-Muster.
4. Haus-Threshold-Muster existiert: `LeadScoreConfigTrigger` (SCRUM-516) — 1:1 spiegeln
   (ein Batch pro Trigger-Aufruf, Rebuild-Fehler darf Config-Save nicht sterben).
5. Haus-Rollup-Muster existiert: `CommissionStatementLineRollupHandler` (SCRUM-507) —
   Aggregat-SOQL + Chunk-Update.
6. Multi-Currency im Test-Org: UNBESTÄTIGT (PO-Annahme „currency handling to be
   confirmed"). Design summt `Amount` ohne Umrechnung (Single-Currency-Annahme, konsistent
   mit bestehenden Reports z. B. `Groesste_Einbrueche`). Falls das Org Multi-Currency ist,
   ist eine PO-Entscheidung nötig — offener Punkt, nicht blockierend unter der Annahme.
7. Repo trackt nur Classic-Layouts; Lightning-Sichtbarkeit der neuen Felder =
   FLS (Repo) + App-Builder-Placement (Org-Step, @devops-agent).

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Currency-Konversion: PO bestätigt Single-Currency (Owner @po-agent).
- [ ] Prod-Zuweisung der Read-PS an alle Sales Users: Org-Step beim Release (@devops-agent).
- [ ] Report-Level-Sharing (Öffnungsberechtigung): Org-Step (@devops-agent).
- [ ] Lightning-Record-Page-Placement der Felder: Org-Step (@devops-agent).

---

Übergabe: Story geht an @developer-agent, Spalte „In Bearbeitung".
Build-Spec: dieses Dokument (Commit-SHA im Jira-Kommentar).
