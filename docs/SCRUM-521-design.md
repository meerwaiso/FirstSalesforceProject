# SCRUM-521 — Design: Group Revenue Roll-up über Account-Hierarchien (Key Account Groups)

**Revision 2** (2026-12-10) — superseded: Revision 1. Autor: architect-agent.
Branch: `feature/SCRUM-521-group-revenue-rollup`.
Dieses Dokument ist die verbindliche Build-Spec. Jira-Kommentare sind Zustellung; bei Namensabweichung gilt HIER.

**Rev-2-Anlass:** User-Review (6 Punkte, 2026-12-10). Punkte 1–3 sind Semantik-/Verhaltensänderungen
mit Code-Wirkung, Punkt 4 korrigiert eine falsche Plattform-Annahme in Rev 1 (ADR-3), Punkte 5–6
präzisieren Limits und Test-Skala. Die APPROVED-Review auf PR #252 (Head 77f8f99) gilt für den
bestehenden Stand; das Rev-2-Delta muss implementiert und neu reviewt werden.
Die E2E-Spec des Testers (f0172b9) prüft Report-Root-Zeilen — unter Rev-2-Semantik bleiben Root-Zeilen
unverändert (Root-Teilbaum = Gruppensumme); ob die Spec Tochter-Werte assertet, prüft der Developer.

## Ziel

Jeder Account trägt automatisch (a) seine eigenen Kennzahlen (won 12 M, offene Pipeline) und
(b) die Kennzahlen SeINES TEILBAUMS (Account selbst + alle Nachkommen, beliebige Tiefe) plus
Descendant-Count. Nur die Key-Account-Markierung arbeitet mit der Gesamtsumme der obersten
Account-Ebene (Gruppensumme) und wird auf alle Gruppenmitglieder angewandt. Gruppen oberhalb eines
Sales-Ops-editierbaren Schwellenwerts werden automatisch markiert; ein nächtlicher Lauf hält die
12-Monats-Fenster aktuell, auch ohne Datensatz-Ereignis.

## ADR-1: Apex, kein Flow

- Erforderlich: Rekursion über beliebig tiefe Hierarchien, Cross-Objekt-Aggregation
  (Opportunity → Account → Ahnenkette), Zyklusverhinderung, asynchrone Bulk-Verarbeitung,
  Nightly-Scheduling. Flows rekurrieren nicht — Flow scheidet aus.
- Haus-Default Apex bei nicht-trivialer Logik; Muster: `LeadScoreConfigTrigger` + `LeadScoreRebuilder`
  (SCRUM-516), `CommissionStatementLineRollupHandler` (SCRUM-507), `AccountReactivationScheduler`
  (SCRUM-388, Nightly-Schedulable-Muster).
- apiVersion 67.0 (`sfdx-project.json`). **ACHTUNG API 67 (User-Default):** Database-Operationen
  laufen ab API 67.0 standardmäßig im USER MODE (Versioned Behavior Change; Release Note
  „Database Operations Run in User Mode by Default"). Siehe ADR-3.

## ADR-2: Schwellenwert = Custom-Object + Config-Trigger + Full-Scan-Batch (Haus 516, 1:1)

Unverändert zu Rev 1:
- Objekt `Key_Account_Threshold__c` mit Feld `Threshold_Won_Revenue__c` (Currency, Precision wie
  Opportunity.Amount = 18,2 — im Test-Org per Describe bestätigt, developer-notizen).
- Single-Record-Konvention: After-Insert-Trigger blockiert einen zweiten Record per `addError`.
- After-Update-Trigger (nur bei Threshold-Änderung): **ein** `executeBatch` pro Trigger-Aufruf
  (Storm-Mitigation wie SCRUM-516), `try/catch` — Rebuild-Fehler darf Config-Save nie sterben lassen.
- `GroupThresholdReevalBatch`: Full-Scan → `Percent_of_Threshold__c` neu, `Is_Key_Account_Group__c`
  flippt nur wo der Vergleich kippt.
- Kein Custom Metadata / `$Setup`: FLS dort nicht pro Profil vergbar; „Edit nur Sales Ops" → Object + PS.

## ADR-3: Recalc = ereignisgesteuert async (Queueable) — MIT explizitem SYSTEM_MODE (Rev-2-Korrektur)

**Korrektur zu Rev 1:** Rev 1 behauptete „async Apex läuft ohne Acting-User → System-Kontext
automatisch". Das ist ab API 67.0 FALSCH: Database-Operationen laufen im User Mode des
enqueueenden/ausführenden Users, FLS wird erzwungen. User-Anweisung (2026-12-10):
**Alle Rollup-Schreibpfade und -Queries laufen explizit im SYSTEM_MODE.**

- **DML:** `Database.update(records, false, AccessLevel.SYSTEM_MODE)` — Enum-Member ist
  `SYSTEM_MODE`, NICHT `SYSTEM` (Probe 2026-12-10: `AccessLevel.SYSTEM` compilet nicht,
  „Variable does not exist: SYSTEM"). Haus-Präzedenz: `DecisionMakerBackfillBatch.cls`
  (`Database.getQueryLocator(sObject[], AccessLevel.SYSTEM_MODE)`) und `DecisionMakerService.cls`
  (`WITH SYSTEM_MODE` in SOQL, gemessen 2026-12-05, Validate 0AfWU00000dhdFl0AI).
- **SOQL im Service/Batch/Nightly:** `WITH SYSTEM_MODE`-Klausel (Hinter der WHERE-Clause — der
  Compiler rejectet andere Positionen, Hauskommentar DecisionMakerService:93).
- **QueryLocator:** `Database.getQueryLocator(query, AccessLevel.SYSTEM_MODE)`.
- **Klassen-Sharing:** `without sharing` (Haus 507) — im SYSTEM_MODE steuert das Klassensharing,
  ob Record-Level-Sharing greift; der Rollup muss hierarchieweit sehen.
- **Folge für die CRUD-Matrix:** Nutzer brauchen weiterhin nur READ-FLS auf die Rollup-Felder
  (PO-Matrix „system-calculated"), weil alle Writes SYSTEM_MODE sind. Die PO-Zuweisung
  (Test-Org: an CLI-User UND menschlichen Test-Account; fls-gate.py) bleibt Pflicht.
- **Verifikations-Probe (Developer, Teil der Test-Evidenz):** als User NUR mit Read-PS eine
  Opportunity ändern → Job läuft → Rollup-Felder geschrieben, kein FLS-Fehler. (Unter API 67
  würde dieser Probe ohne SYSTEM_MODE fehlschlagen — genau der regressionsfeste Beweis.)
- Trigger-Seite unverändert zu Rev 1: Opportunity-Trigger dedupliziert relevante AccountIds →
  `GroupRollupJob` (Queueable, Chunks à 2000 Ids, Verkettung); Account-Trigger: before update =
  Zyklusprüfung, after insert/update/delete/undelete = Enqueue (Detail unten).
- **Rekursionsschutz:** Recalc-DML ändert nur Rollup-Felder; Trigger reagiert nur auf
  ParentId-Änderungen → kein Re-Enqueue. Statisches `hasFired` nur auf dem Account-after-update-Pfad
  (Merge = delete+update in einer Transaktion, beide müssen enqueuen — bewusst NICHT global).

## ADR-4 (NEU in Rev 2): Nightly-Recalc für das gleitende 12-Monats-Fenster

„Last twelve months" verschiebt sich täglich OHNE Datensatz-Ereignis: ein Deal, der heute aus dem
Fenster fällt, würde ereignisgetrieben nie neu berechnet. User-Anweisung Punkt 2.

- `GroupRollupNightlyScheduler` (`global`, `Schedulable`) — Hausmuster `AccountReactivationScheduler`
  (SCRUM-388): startet nur den Batch, keine eigene Logik.
- `GroupRollupNightlyBatch` (`Database.Batchable`): Full-Scan aller Accounts
  (QueryLocator mit `AccessLevel.SYSTEM_MODE`), ruft `GroupRollupService.recalc` pro Chunk auf —
  Neuberechnung own + Teilbaum + Descendant-Count + Markierung/Percent. Idempotent; mehrfache
  Teilbaumberechnung über Chunk-Grenzen hinweg ist korrekt (write-only-on-change, Haus 507).
- CRON: `0 0 3 * * ?` (03:00) — 02:00 ist SCRUM-388 reserviert (AccountReactivation),
  06:00 OpportunityOverdue. Konfliktfrei.
- **Scheduled Jobs sind Laufzeit-Objekte, KEINE Metadata** (Hauskommentar AccountReactivationScheduler):
  `System.schedule('SCRUM-521 GroupRollupNightly', '0 0 3 * * ?', new GroupRollupNightlyScheduler())`
  ist ein ORG-SCHRITT — Developer in Test-Org, DevOps beim Prod-Release. Evidence: Schedule akzeptiert
  + AsyncApexJob-Zeile nach dem ersten Lauf (CronTrigger/ScheduledJob in Test-Org nicht queryable).
- Markierungen DÜRFEN verschwinden: ein aus dem Fenster gefallener Deal senkt die Gruppensumme;
  `applyUpdates` schreibt `Is_Key_Account_Group__c = false`, wenn sie unter den Schwellenwert fällt.

## Recalc-Algorithmus (`GroupRollupService.recalc(Set<Id> affectedAccountIds)`) — Rev-2-Semantik

**Semantikänderung (User Punkt 1):** `Group_Won_Revenue_12M__c` / `Group_Open_Pipeline__c` /
`Descendant_Count__c` sind **Per-Account-Teilbaum-Werte** (Account + alle Nachkommen), NICHT die
gruppenweite Summe auf allen Mitgliedern. Die oberste Account-Ebene (Root) zeigt damit die
Gruppensumme (ihr Teilbaum = die Gruppe). Nur Markierung + Percent arbeiten mit der Root-Summe.

1. **Eigene Kennzahlen:** genau 2 Aggregat-SOQL pro Job-Aufruf (`WITH SYSTEM_MODE`):
   - `SELECT AccountId, SUM(Amount) FROM Opportunity WHERE AccountId IN :ids AND IsWon = true AND CloseDate >= :cutoff WITH SYSTEM_MODE GROUP BY AccountId`
   - `SELECT AccountId, SUM(Amount) FROM Opportunity WHERE AccountId IN :ids AND IsClosed = false WITH SYSTEM_MODE GROUP BY AccountId`
   - `cutoff = Date.today().addMonths(-12)` (Boundary: Deals GENAU 12 Monate zurück zählen noch
     hinein — `>=`; Fixture ac1_twelveMonthWindow beweist das).
2. **Struktur:** Ahnenketten der affected Accounts level-weise auflösen (`Map<Id,Id>`, visited-Set,
   Depth-Cap **20** — siehe Zyklusverhinderung); Teilbäume der affected Roots level-weise BFS.
3. **Teilbaum-Summen BOTTOM-UP:** für jeden affected Root den Teilbaum gesammelt erfassen
   (Level-BFS), dann bottom-up aggregieren: Wert(Account) = own + Summe(Werte der Kinder).
   Jeder Account erhält SEINEN Teilbaumwert (nicht den des Roots). `Descendant_Count__c` =
   Teilbaumgröße − 1 (pro Account).
4. **Root-Summe = Gruppensumme:** der Wert des Roots dieses Teilbaums ist die Gruppensumme.
5. **Markierung (nur auf Root-Basis, User Punkt 1):** `Is_Key_Account_Group__c` und
   `Percent_of_Threshold__c` werden für ALLE Mitglieder des Teilbaums auf Basis der ROOT-Summe
   gesetzt: `Percent = RootWon / Threshold * 100` (Number(5,1); Threshold null/0 → leer),
   `Markierung = RootWon > Threshold`. Interpretationsnotiz: Das Ticket-AC spricht von
   „how close GROUP is to the threshold" — Percent folgt der Markierung (Gruppensumme), nicht dem
   eigenen Teilbaum. Falls PO/User das anders will: offene Punkte.
6. **DML:** Chunks à 50 (`DML_CHUNK = 50`, House-SCRUM-497-Guard),
   `Database.update(chunk, false, AccessLevel.SYSTEM_MODE)`; Fehler einzeln loggen, fortsetzen.
7. **Write-only-on-change** (Haus 507 setScale-Vergleich) — wiederholte Läufe bleiben still.
8. **Merge-Abdeckung (KORREKTUR zu Rev 1, User Punkt 3):** Rev 1 behauptete „Merge = delete +
   re-parent update + opportunity re-hang, alle Pfade greifen". FALSCH lt. User: **Ein Account-Merge
   feuert keine Trigger auf den reparented Opportunities und Child-Accounts.** Compensation im
   Account-after-delete-Handler: für jede gelöschte Account-ID D query
   `Account WHERE MasterRecordId IN :deletedIds` und `Opportunity WHERE MasterRecordId IN :deletedIds`
   (`WITH SYSTEM_MODE`) → die Treffer sind die reparented Records → deren neuen Parent bzw. neue
   Account-ID + Ahnenkette enqueuen. Developer verifiziert mit echtem Merge in Test-Org
   (Merge-Test = technische AC 5b): Detail Account mit Kind + Opportunity in Master mergen,
   Master-Teilbaum und alte Gruppe müssen aktualisiert sein.

## Zyklusverhinderung (`GroupRollupTrigger`, before update)

- Direkt: `ParentId == Id` → `addError('Eine Account-Gruppe darf nicht ihr eigener Vorfahre sein
  (Zyklus): <Name>')` — deutsch, deutlich.
- Mehrstufig, bulkifiziert: alle geänderten `ParentId`-Werte sammeln → level-weise Ahnen-Queries
  (`Map<Id,Id>`, Proposed-Parent-Override für Accounts geändert in derselben Transaktion — ein
  Batch, der zwei Parents gleichzeitig tauscht, darf nicht nur den stale DB-Stand sehen) → für jeden
  geänderten Account vom NEUEN Parent aus hochlaufen; erreicht der Weg die eigene Id → `addError`.
  Kein SOQL in Schleifen. Alt-Bestand mit Zyklus bricht nicht durch (visited-Set).
- **Depth-Cap 20 (User Punkt 5, Revision von 100):** Die synchrone SOQL-Budget-Grenze pro
  Transaktion ist 100 Queries — sie wird mit ALLEN anderen Trigger/Handlern der Transaktion geteilt
  (Account trägt AccountLockGuard + weitere; Merge-Transaktionen laufen mehrfach). Ein Cap von 100
  Alleine könnte das Budget erschöpfen. Firmenhierarchien tiefer als 20 Ebenen existieren nicht
  (real < 10); Cap 20 bleibt als Sicherheitsnetz, Grenzüberschreitung → System.debug-WARN.
  Der async Service nutzt Cap 50 (eigenes Transaktions-Budget, Sicherheitsnetz statt Zielwert).

## Felder (Account) — exakte Namen, Rev-2-Semantik

| API-Name | Typ | Zweck (Rev 2) |
|---|---|---|
| `Own_Won_Revenue_12M__c` | Currency | eigene won-Umsätze letzte 12 Monate |
| `Own_Open_Pipeline__c` | Currency | eigene offene Pipeline |
| `Group_Won_Revenue_12M__c` | Currency | **eigener Teilbaum** (Account + Nachkommen), won 12 M |
| `Group_Open_Pipeline__c` | Currency | **eigener Teilbaum**, offene Pipeline |
| `Descendant_Count__c` | Number(10,0) | **eigene** Nachkommenzahl (Teilbaumgröße − 1) |
| `Is_Key_Account_Group__c` | Checkbox (default false) | Markierung — Basis: ROOT-Summe vs. Threshold, auf alle Mitglieder |
| `Percent_of_Threshold__c` | Number(5,1) | Root-Summe / Threshold × 100 — NUR Sales Mgmt/Sales Ops (FLS) |
| `Is_Group_Root__c` | Checkbox, Formula `ISBLANK(ParentId)` | Report-Filter „eine Zeile pro Gruppe" |

- **Org-Fakt (verifiziert 2026-12-10, zwei Routen):** Das Hierarchie-Feld heißt in diesem Org
  `ParentId`, NICHT `ParentAccountId` — Describe Account listet nur `ParentId`;
  `SELECT ParentAccountId` → „No such column". Rev 1 sagt ParentAccountId — Org-Wirklichkeit
  schlägt Design. ALLE SOQL/Trigger/Formeln verwenden `ParentId`.
- API-Namen bleiben (bereits deployed, referenziert von PS/Report/Tests); `<description>` der
  Group_*-Felder wird auf Teilbaum-Semantik aktualisiert. Label-Überlegung („Teilbaum" statt
  „Gruppe"?) = offene Punkte für PO/User — kein Rename (Deploy-Kosten + Referenzbruch).
- **Kollisionsbefund:** `Is_Key_Account__c` existiert bereits (SCRUM-471, manuell) — NICHT umwidmen.
- Layout-Delta: 5 Kennzahlen + Markierung auf Classic `Account-Account Layout` (nur Delta auf
  master-Datei, niemals org-retrieved Layout — Befund 468/469). Percent + Is_Group_Root nicht ins Layout.

## Permission Sets (nur PS, nie Profil — Hausmuster SCRUM321/327/329)

Unverändert zu Rev 1 (verifiziert deployed + zugewiesen, 6 PSA-Zeilen):
1. `SCRUM521_GroupFigures_Read` — Read-FLS: die 6 sichtbaren Account-Felder (ohne Percent). Alle Sales Users.
2. `SCRUM521_GroupInsights_Read` — Read-FLS: Percent + Basis-Felder. Sales Mgmt + Sales Ops.
3. `SCRUM521_Threshold_Admin` — Object-CRUD (ohne Delete, Haus 516) + Feld-FLS auf `Key_Account_Threshold__c`. Sales Ops only.
- Zuweisung Pflicht an CLI-User UND menschlichen Test-Account (fls-gate.py; Befund 382/386/388/390/398/421).
- Prod: Org-Step beim Release (@devops-agent): Read-PS an alle Sales Users, Admin-PS an Sales Ops.

## Report

- `Sales/Schluesselkunden_Gruppen` — unverändert zu Rev 1/Deploy-Stand: Filter
  `Is_Key_Account_Group__c = 1` UND `Is_Group_Root__c = 1` (eine Zeile pro Gruppe),
  Spalten `Account$Name`, `Account$Group_Won_Revenue_12M__c`, `Account$Group_Open_Pipeline__c`,
  `Account$Descendant_Count__c` (Table$Field-Schema des eigenen Typs), Sortierung Group_Won Desc,
  `<scope>organization</scope>` (Haus-Metadata-API-Wert, nicht „org" — deviated korrekt),
  KEIN timeFrameFilter (Fiskaljahr-Würfe alte Records sonst stumm — Hausbefund).
- **Eigener Report-Type `SCRUM521_Schluesselkunden_Gruppen__c`** nötig: der Standard-Typ
  `AccountList` exposet die Gruppen-Felder nicht (Analytics-API-Describe: alle 5 Felder MISSING).
- Root-Zeilen zeigen unter Rev-2-Semantik weiterhin die Gruppensumme (Root-Teilbaum = Gruppe) →
  Report-Logik unverändert. Die E2E-Spec (f0172b9) wird vom Developer gegen die neue Semantik
  geprüft (assertet sie Tochter-Werte, müssen sie aktualisiert werden).
- Report-Level-Sharing (Öffnungsberechtigung) NICHT in der Quelle → Org-Step (@devops-agent).

## Sharing-Modell

Keine Auswirkung: Account-OWD unverändert, keine Sharing Rules, keine Rollen. Restriktion nur über
FLS. (Account/Opportunity OWD = Public Read/Write, gemessen SCRUM-457 — der Rollup sieht hierarchieweit.)

## Governor-Limits & Bulk (Rev 2)

- Kein SOQL in Schleifen: Ahnen-Walk und Teilbaum-BFS level-weise mit IN-Bind-Sets.
- Exact 2 Aggregat-SOQL pro Recalc-Aufruf.
- Queueable-Payload Chunks à 2000 Ids + Verkettung; **DML Chunks à 50** (Haus-SCRUM-497-Guard:
  `CustomerDuplicateGuardTrigger` pair-checkt O(n²) — bei ~200-Account-Updates explodiert die CPU IM GUARD).
- **Depth-Caps:** Zyklus-Guard 20 (sync), Service 50 (async) — jeweils „well below the 100-query
  transaction limit" (User Punkt 5), weil das SOQL-Budget mit allen anderen Triggern geteilt wird.
- **Bulk-AC (User Punkt 6 + PO-Amendment 24536):** Der Test läuft mit **50 Accounts / 400 Deals**
  (`ac8_bulk50Accounts400Opportunities`) — das ist die unter SCRUM-497 gemessene Obergrenze, nicht
  eine willkürliche Verkleinerung. Die Import-Anforderung wird durch **Chunking ≤ 50 Accounts pro
  Batch** bedient (Guidance für Sales Ops, muss in die Release-Notes). One-shot „hunderte Accounts
  auf einmal" = **SCRUM-523** (Guard-Performance-Fix, High, mit mir triagiert) — kein Merge-Item
  dieses PRs. Bis SCRUM-523 fix ist, würde ein Prod-Einmal-Import an derselben Guard-Schanke laufen.
- Config-Trigger-Storm: ein `executeBatch` pro Trigger-Aufruf (Haus 516).
- Test-Org: nur EIN breiter Apex-Test-Run gleichzeitig (Befund 394) — `--test-level RunSpecifiedTests`.

## Technische Acceptance Criteria (Developer/Tester) — Rev 2

1. Zyklus: direkter Self-Parent UND indirekter 3-stufiger Zyklus abgelehnt mit deutscher `addError`;
   legitimes Re-Parenting succeeds (Gegenproof).
2. Tiefe: Holding → Tochter → Verzweigung: **Tochter zeigt IHREN Teilbaum** (nicht die Gruppensumme),
   Holding (Root) zeigt Gruppensumme + Descendant-Count = alle Nachkommen. (Rev-2-Semantik!)
3. Move Tochter aus Gruppe A → B: beide Gruppen aktualisiert (Service synchron; Trigger-Test prüft
   Enqueue alte + neue Wurzel).
4. Deal won/lost/deleted/undelete → Kennzahlen korrekt; 12-Monats-Boundary: −12M zählt (>=),
   −13M excluded, alter OPEN deal zählt als Pipeline (Fixture ac1).
5. Account-Delete → Ahnen aktualisiert.
   **5b (NEU, Merge):** Merge Detail→Master (Kind-Accounts + Opportunities) aktualisiert
   Master-Teilbaum UND alte Gruppe — über den MasterRecordId-Pfad im after-delete-Handler
   (User Punkt 3: Trigger feuern dort NICHT). Echter Merge in Test-Org als Evidenz.
6. Threshold: Gruppe oberhalb → ALLE Mitglieder markiert (Basis: Root-Summe); Threshold-Erhöhung →
   Markierungen verschwinden ohne IT (Reeval-Batch synchron im Test).
   **6b (NEU, Nightly):** Deal fällt aus dem 12-Monats-Fenster → nächster Nightly-Lauf senkt
   Root-Summe, Markierung kann verschwinden (Scheduler/Batch im Test via `Test.startTest`/
   direkten Batch-Call; Cron-Auslösung selbst ist Org-Step, Evidence = AsyncApexJob-Zeile).
7. Restricted User (`System.runAs`): `getDescribe().isAccessible() == false` für Percent
   (Haus-Regel 430/470: Describe-Assert, nicht try/catch-SELECT). Positiv: Sales-Mgmt sieht es.
8. **SYSTEM_MODE-Probe (NEU, User Punkt 4):** User NUR mit Read-PS ändert eine Opportunity →
   Queueable läuft, Rollup-Felder geschrieben, kein FLS-Fehler. Ohne SYSTEM_MODE würde diese
   Probe unter API 67 fehlschlagen (regressionsfest).
9. Bulk: 50 Accounts / 400 Deals über Trigger-/Service-Pfad, Test-Governor gilt — Summen korrekt,
   kein Limit-Verstoß (Skala begründet: SCRUM-497-Guard-Obergrenze; Import-Chunking ≤ 50).
10. FLS-Test-Paar nach Hausmuster (v67.0-Manifest `scrum521-phase3-apextests.xml`-Form).
11. Playwright-E2E Report (Spec liegt auf dem Branch, f0172b9): Report öffnet, nur Root-Zeilen von
    Key-Gruppen, Sortierung absteigend. frontdoor.jsp, kein `networkidle`. Spec gegen Rev-2-Semantik
    prüfen (Tochter-Werte).
12. Negativ-Zugriffstest gegen restricted User ist Teil der Test-Evidenz (Ticket-AC 9).
13. Regression: bestehende Account-/Opportunity-Trigger laufen weiter (betroffene Testklassen mitlaufen).
14. **Nightly-Schedule Org-Step:** `System.schedule` in Test-Org ausgeführt + Evidence (Schedule
    akzeptiert; AsyncApexJob nach erstem Lauf). Prod = Release-Step @devops-agent.

## Testklassen (Developer)

- `GroupRollupServiceTest` — Logik Rev 2: eigene/Teilbaum-Kennzahlen, Tiefe (Tochter ≠ Gruppensumme),
  Move, Delete, Merge (5b), Markierung (Root-Basis), Threshold-Reeval, Nightly-Recalc (6b), Bulk 50/400.
- `GroupRollupTriggerTest` — Zyklus-Meldungen, Enqueue bei Insert/Update-Parent/Delete, MasterRecordId-
  Compensation bei Merge-Delete.
- `SCRUM521_GroupFiguresFlsTest` — FLS-Paar, Describe-Negativproof, SYSTEM_MODE-Probe (8).

## Manifest-/Deploy-Phasen (Hausmuster scrum516)

- `manifest/scrum521-phase1-fields.xml` — Objekt, Felder (Description-Updates Rev 2), Layout-Delta.
- `manifest/scrum521-phase2-ui.xml` — Report + Report-Type.
- `manifest/scrum521-phase3-apex-ps.xml` — Klassen, Trigger, PS (+ Rev-2: Scheduler/Batch).

## Befunde aus der Repo-/Org-Analyse

1. `Is_Key_Account__c` existiert bereits (SCRUM-471, manuell) → `Is_Key_Account_Group__c` koexistiert.
2. Account trägt jetzt ZWEI before-update-Trigger (AccountLockGuard + GroupRollupTrigger) —
   Abweichung vom „Ein Trigger pro Objekt"-Kommentar, begründet (Trennung der Belange);
   Interferenzfreiheit in Tests bestätigt (Smoke grün).
3. Opportunity trägt ~10 Trigger — Mehrfach-Trigger dort de-facto-Muster.
4. Haus-Threshold-Muster (SCRUM-516) und Haus-Rollup-Muster (SCRUM-507) 1:1 gespiegelt.
5. **Multi-Currency im Test-Org: DEAKTIVIERT** (Developer, zwei Routen: DatedConversionRate
   INVALID_TYPE; kein Currency-Feld im Describe) → PO-Bedingung 24532 erfüllt, Plain-Summe von
   Amount steht. Offener Punkt in Rev 1 ist damit erledigt.
6. **API 67 User-Mode-Default** (Release Note + Haus-Präzedenz DecisionMaker*): Rev-1-Annahme
   „async = automatisch System-Kontext" war falsch; SYSTEM_MODE explizit everywhere (ADR-3).
7. **ParentId statt ParentAccountId** in diesem Org (zwei Routen verifiziert, 2026-12-10).
8. **SCRUM-497-Guard = O(n²)-CPU-Bombe** bei Bulk-Fixtures (gemessen, Stacks im Guard) → DML-Chunk
   50, Test-Skala 50/400, Import-Chunking ≤ 50, One-shot-Fix = SCRUM-523.
9. Standard-Report-Type `AccountList` exposet Custom-Felder nicht (Analytics-API-Describe) →
   eigener Report-Type (Hausmuster SCRUM417/483).

## Offene Punkte (blockieren die Implementierung NICHT)

- [x] Currency-Konversion: erledigt — Multi-Currency AUS (Befund 5).
- [ ] Label-Überlegung Group_*-Felder („Teilbaum" vs. „Gruppe") — PO/User-Entscheidung, API-Name bleibt.
- [ ] Percent-Basis: Root-Summe (Annahme aus „how close GROUP is") — PO/User kann auf eigene
      Teilbaum-Basis umstellen, dann ist nur Schritt 5 der Semantik anzupassen.
- [ ] Prod-Zuweisung der PS an alle Sales Users / Sales Ops: Org-Step beim Release (@devops-agent).
- [ ] Report-Level-Sharing (Öffnungsberechtigung): Org-Step (@devops-agent).
- [ ] Lightning-Record-Page-Placement: Org-Step (@devops-agent).
- [ ] Nightly-Schedule Prod: `System.schedule` als Release-Step (@devops-agent), Evidence AsyncApexJob.

---

**Changelog Rev 1 → Rev 2 (User-Review 6 Punkte, 2026-12-10):**
1. Teilbaum-Semantik statt gruppenweiter Summe auf allen Mitgliedern; nur Markierung/Percent auf
   Root-Summe (Ziel, ADR-3, Algorithmus, Felder, AC 2).
2. Nightly-Recalc ergänzt (ADR-4, AC 6b, AC 14) — gleitendes Fenster ohne Record-Event.
3. Merge-Compensation über MasterRecordId im after-delete (Algorithmus 8, AC 5b) — Rev-1-Annahme
   „alle Trigger-Pfade greifen" war falsch (User-Plattform-Fakt).
4. SYSTEM_MODE explizit für alle Rollup-DML/-Queries (ADR-3) — Rev-1-Annahme „async = System
   automatisch" falsch unter API 67; Enum-Member `SYSTEM_MODE` per Probe + Haus-Präzedenz verifiziert.
5. Depth-Caps gesenkt: Zyklus-Guard 20, Service 50 (vor 100) — Begründung: geteiltes sync SOQL-Budget.
6. Bulk-Test 50/400 benannt + Import-Chunking ≤ 50 + SCRUM-523 für One-shot (Governor/Bulk, AC 9).
Zusätzlich eingearbeitet: bereits akzeptierte Developer-Deviations (ParentId, scope organization,
eigener Report-Type, DML-Chunk 50, Admin-PS ohne Delete) sind jetzt Teil der Spec.

Übergabe Rev 2: Story geht an @developer-agent, Spalte „In Bearbeitung".
Build-Spec: dieses Dokument (Commit-SHA im Jira-Kommentar).
