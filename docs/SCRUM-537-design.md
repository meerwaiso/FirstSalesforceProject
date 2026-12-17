# SCRUM-537 — Campaign ROI: Authoritative Build Spec (Architect)

Stand: 17.12.2026, Architect-Agent. Gemessen gegen Test-Org (Alias `Test-Org`) und
`origin/master` @ 8528848. Recherchedetails + Org-Messwerte: `docs/SCRUM-537-notizen.md`.

## Ziel

Pro Kampagne sind Leads, konvertierte Leads, Won-Revenue, geplantes Budget, IST-Kosten,
ROI und Over-Budget-Status sofort sichtbar; die Zahlen halten sich bei Deal- und
Kostenänderungen selbstständig; ein Ranking-Report sortiert die Kampagnen des laufenden
Jahres nach ROI; Bestandskampagnen zeigen zum Go-Live fertige Zahlen.

## ADRs (Architektur-Entscheidungen)

1. **Apex, kein Flow.** Rollup über zwei Objekte, Transitlogik, Batch-Backfill,
   System-Kontext-Schreibpfade — nicht-triviale Logik, Haus-Default Apex. Flows haben
   wiederholt Deploy-/Schema-Probleme verursacht; kein Flow in diesem Ticket.
2. **Eigene Kosten-FLS-Felder statt Standard `BudgetedCost`/`ActualCost`.** Gemessen:
   das Sales-Profil (Standard Platform User) hat auf beide Standardfelder
   **readable+editable** — Zurverfügungstellung für Sales ließe sich nur per Profil-Edit
   drehen (verboten). Custom-Felder geben explizite FLS-Kontrolle. Die Standardfelder
   werden einmalig vom Backfill gelesen (Kopie), danach ist `Actual_Costs__c`/
   `Planned_Budget__c` System of Record. Die Standard-Statistikfelder (`NumberOfLeads`
   usw.) bleiben ungenutzt (zählen CampaignMembers; im Repo/Org ohne Pflegenden Prozess,
   0 Datensätze gemessen).
3. **Lead-Attribution über neues Lookup `Lead.Campaign__c`.** Gemessen: Lead hat kein
   CampaignId-Feld; CampaignMember hat 0 Datensätze und braucht einen nicht existenten
   Pflegeprozess. Ein Lookup spiegelt `Opportunity.CampaignId` ("Primärquelle") und ist
   bulk-freundlich. Wer Leads phant (Import/Integration/UI) ist eine Prozessfrage (offener
   Punkt für PO); FLS: nur Marketing.
4. **Rollup asynchron (Queueable), Trigger schreibt KEINE Kampagnen-Felder.** Haus-Lektion
   459/505: synchroner Trigger-/Service-DML läuft im FLS-Kontext des acting Users —
   Sales-Reps editieren Opportunities, dürfen aber die Rollup-/ROI-Felder nicht sehen oder
   schreiben. Async Apex (Queueable/Batch) läuft im System-Kontext → keine Write-PS nötig,
   kein FLS-Konflikt. Struktur folgt dem Haus-Template `OpenOpportunityRollupHandler`
   (SCRUM-416): GROUP-BY-Vollrecompute, Write-nur-bei-Änderung, idempotent, heilt Umhängen
   von selbst. Einziger bewusster Unterschied zu 416: async statt synchron.
5. **ROI/Over-Budget als Formel-Felder.** ROI__c und Over_Budget__c berechnen sich aus
   gespeicherten Rollup-Werten + Kosten — Formelfelder brauchen keinen Schreib-FLS-Eintrag
   für die Mechanik, sind reportbar und sortierbar und aktualisieren automatisch.
   Definition (PO kann umstimmen, nicht blockierend):
   ROI (%) = (Won_Revenue − IST-Kosten) / IST-Kosten × 100, bei IST-Kosten ≤ 0 → 0.
   Over-Budget = IST-Kosten > Budget, Budget leer/0 zählt als 0 (jede Kosten ohne Budget
   = über Budget).
6. **Over-Budget-Benachrichtigung als Task + E-Mail, both async.** Task = sichtbarer,
   in Apex testbarer Artefakt (E-Mails sind es in Test-Org nicht — EmailMessage 0 Zeilen,
   Deliverability); E-Mail = der wörtliche "told"-Channel (SPU-Profil: EmailSingle=true,
   gemessen). Nur beim Übergang in den Over-Budget-Zustand (kein Spam bei jedem Speichern).
   Beim Go-Live-Backfill feuert der Übergang für Bestandskampagnen automatisch mit —
   ein einziger Benachrichtigungspfad, keine Doppel-Mail aus finish().
7. **Kein Scheduler.** Alle AC-Auslösungen (Deal won/lost/Amount/Relink, Kosten-Update,
   Lead-Änderung) sind Trigger-getrieben; der Backfill läuft einmalig. Kein nächtlicher
   Job nötig — weniger Laufzeit-Fläche. (Wenn später Drift beobachtet wird: Scheduler
   über `CampaignRollupService.recalculate(allIds)` nachrüsten, Haus-Muster 504/507.)
8. **Sharing: keine OWD-Änderung, keine Sharing Rule im Design.** Der AC verlangt von
   Sales nur, den Kampagnen-Namen AM DEAL zu sehen — `Opportunity.CampaignId` ist für
   Sales gemessen readable+editable. Das Sales-PS bekommt Campaign-Object-Read +
   Name-Feld-Read (für den Fall, dass OWD/public-Read-OWD den Datensatz öffnet).
   OWD(Campaign) ist per CLI nicht auslesbar → Org-Schritt S0 (Setup-Read-back).
   Fallback Plan B nur falls der E2E-Test zeigt, dass Sales den Kampagnennamen am Deal
   nicht sieht: OWD auf Public Read Only anheben (PO-Freigabe nötig, da Sharing-Modell-
   Änderung) — im Ticket dokumentieren, nicht selbst entscheiden.

## Datenmodell

### Campaign — 7 neue Felder (`force-app/main/default/objects/Campaign/fields/`)

| Feld | Typ | Notes |
|---|---|---|
| `Planned_Budget__c` | Currency 18,0 | Label „Geplantes Budget"; spiegelt BudgetedCost (gemessen 18,0) |
| `Actual_Costs__c` | Currency 18,0 | Label „IST-Kosten"; System of Record für Kosten |
| `Leads_Sourced__c` | Number 6,0, default 0 | Label „Leads aus Kampagne"; system-maintained |
| `Converted_Leads__c` | Number 6,0, default 0 | Label „Davon Kunden"; system-maintained |
| `Won_Revenue__c` | Currency 18,0, default 0 | Label „Won-Revenue"; system-maintained |
| `ROI__c` | Formula Number, percent | s.u. |
| `Over_Budget__c` | Formula Checkbox | s.u. |

Counter-House-Form (Beleg 453/416): `precision 6`, `scale 0`, `defaultValue 0`,
Description „System-maintained … von Hand nicht änderbar", `trackTrending=false`,
`trackHistory=false` wo im Haus üblich.

ROI__c-Formel (Number, precision 10, scale 1 — Label „ROI (%)"):

```
IF(BLANKVALUE(Actual_Costs__c, 0) > 0,
   ROUND((BLANKVALUE(Won_Revenue__c, 0) - BLANKVALUE(Actual_Costs__c, 0))
         / Actual_Costs__c * 100, 1),
   0)
```

Over_Budget__c-Formel (Checkbox):

```
AND(BLANKVALUE(Actual_Costs__c, 0) > 0,
    BLANKVALUE(Actual_Costs__c, 0) > BLANKVALUE(Planned_Budget__c, 0))
```

### Lead — 1 neues Feld

`Lead.Campaign__c` — Lookup(Campaign), Label „Kampagne (Primärquelle)", required=false.
Delta auf das bestehende `Lead-Lead Layout.layout-meta.xml` (Repo-Datei = master + Delta,
Haus-Regel 468/469).

### Opportunity / CampaignMember

Unverändert. `Opportunity.CampaignId` ist die gemessene Primärquelle des Deals.

## Komponenten (Dateien)

### Trigger + Handler + Services (`force-app/main/default/triggers|classes/`)

1. `LeadCampaignRollupTrigger` (after insert, update, delete, undelete)
   → `CampaignRollupHandler.onLead*(…)`. Relevance-Filter (Update): `Campaign__c` oder
   `IsConverted` geändert → alte UND neue Kampagnen-Ids (Umhängen heilen, Beleg 416).
2. `OpportunityCampaignRollupTrigger` (after insert, update, delete, undelete)
   → `CampaignRollupHandler.onOpportunity*(…)`. Relevance-Filter (Update): `CampaignId`,
   `IsWon` oder `Amount` geändert → alte UND neue Kampagnen-Ids.
3. `CampaignOverBudgetTrigger` (after update)
   → `CampaignOverBudgetHandler.onUpdate(…)`. Relevance: `Actual_Costs__c` oder
   `Planned_Budget__c` geändert UND `!old.Over_Budget__c && new.Over_Budget__c`
   (Formelwert im Trigger-Kontext — eine Quelle der Wahrheit, keine parallele Logik).
4. `CampaignRollupHandler` — sammelt dedupizierte Kampagnen-Ids, `enqueueJob`.
   Kein DML auf Campaign im Trigger-Kontext (ADR-4).
5. `CampaignRollupJob` (Queueable) → `CampaignRollupService.recalculate(Set<Id>)`.
6. `CampaignRollupService` (`without sharing`, System-Kontext):
   - 1 SELECT der aktuellen Rollup-Werte + 2 GROUP-BY-SOQLs, unabhängig von der Anzahl
     der Kampagnen (kein SOQL in Loop):
     `SELECT Campaign__c, IsConverted, COUNT() FROM Lead WHERE Campaign__c IN :ids GROUP BY Campaign__c, IsConverted`
     `SELECT CampaignId, IsWon, COUNT(), SUM(Amount) FROM Opportunity WHERE CampaignId IN :ids GROUP BY CampaignId, IsWon`
   - Write nur wenn sich ein Wert tatsächlich ändert (Beleg 416); fehlende Zeilen = 0.
   - Kampagnen-Update feuert `CampaignOverBudgetTrigger`, dessen Relevance-Filter
     (Kosten unverändert) → keine Rekursion.
7. `CampaignOverBudgetNotifyJob` (Queueable) → `CampaignOverBudgetNotifier.notify(campaigns)`:
   - Task an `OwnerId`: Subject „Kampagne über Budget: <Name>", ActivityDate = heute,
     Priority High, Description mit Budget/IST/ROI-Zahlen.
   - E-Mail via `Messaging.SingleEmailMessage` — `buildMessage` PUR und ohne SOQL
     (Haus-Pattern SCRUM428CaseConfirmation: Empfänger/Name/Zahlen als Parameter),
     Versand mit E-Mail-Limit-Check vor dem Senden (Beleg 428).
8. `CampaignRollupBackfill` (Batchable, chunk 200, `without sharing`) — Einmal-Lauf zum
   Go-Live (AC „Bestandskampagnen zeigen Zahlen sofort"):
   - Start: `SELECT Id FROM Campaign` (QueryLocator).
   - Execute: (a) kopiere `BudgetedCost`→`Planned_Budget__c` und `ActualCost`→
     `Actual_Costs__c` NUR wo das Custom-Feld null ist (Idempotenz: zweiter Lauf kopiert
     nichts → kein Übergang → keine Doppel-Benachrichtigung); (b) `recalculate` für den
     Batch über `CampaignRollupService`.
   - Der Over-Budget-Übergang (a)→(b) feuert `CampaignOverBudgetTrigger` automatisch →
     Benachrichtigung für Bestandskampagnen ohne separaten Pfad (ADR-6). Gemessen:
     genau 1 Bestandskampagne wird über Budget sein (GC Product Webinar, 11400 > 10000).
   - `runOnce()`-Helper (Haus-Form CommissionStatementRebuilder): returns Batch-Id oder
     null wenn keine Kampagnen. Aufruf per `sf apex run` — Org-/Release-Schritt, NICHT
     per Deploy (Scheduled/Batch-Läufe sind Laufzeit).
9. Tests (Apex, `force-app/main/default/classes/`):
   - `CampaignRollupServiceTest` — Fixtures (Kampagnen, Leads mit/ohne Campaign__c,
     konvertierte Leads, won/lost Opportunities mit Amounts); Relink auf zweite Kampagne
     → beide korrigiert (AC); Test.stopTest() führt die Queueables aus.
   - `CampaignOverBudgetNotifyTest` — Übergang false→true erzeugt Task + buildMessage
     korrekt; reines Speichern ohne Übergang erzeugt nichts; `shouldNotify`-Logik pur testbar.
   - `CampaignRollupBackfillTest` — Kopie nur bei null, Rollup-Werte nach Backfill,
     Idempotenz zweiter Lauf.
   - `SCRUM537_FlsTest` (Haus-Form …FlsTest, Beleg 416/382) — runAs mit NUR Sales-PS:
     `getDescribe().isAccessible() == false` für alle 7 Kampagnen-Felder +
     `Lead.Campaign__c`; runAs mit Marketing-PS: accessible+editable (Formelfelder:
     accessible, editable=false). Kein try/catch-SELECT-Probe — nur Describe-Asserts
     (Haus-Lektion 430/470: ein try/catch-Probe kann nie fehlschlagen).

### Permission Sets (`force-app/main/default/permissionsets/`)

10. `SCRUM537_Marketing_Campaigns`:
    - objectPermissions: Campaign read/create/edit = true, delete = false;
      Lead read = true.
    - fieldPermissions (readable+editable=true): alle 5 editierbaren/rollup-Campaign-
      felder; ROI__c und Over_Budget__c: readable=true, **editable=false** (Formeln);
      `Lead.Campaign__c` readable+editable.
11. `SCRUM537_Sales_Campaign_Read`:
    - objectPermissions: Campaign read=true, create/edit/delete=false.
    - fieldPermissions: `Campaign.Name` readable=true. **Keine Einträge** auf
      Budget/Kosten/ROI/Over-Budget/Rollup-Felder und `Lead.Campaign__c` — denies
      erfolgen über fehlende Grants (Profile kann nicht per PS widerrufen werden;
      Negativ-AC wird über den runAs-Probe in `SCRUM537_FlsTest` bewiesen, nicht über
      eine Deny-Entry).
    - Hinweis im PS-Description-Feld: Standard-BudgetedCost/ActualCost bleiben wie
      (Profil-Entscheidung außerhalb dieses Tickets — siehe ADR-2).

### Report (`force-app/main/default/reports/Marketing/`)

12. `SCRUM537_Kampagnen_ROI_Ranking.report-meta.xml` — Haus-Form SCRUM-529
    (`Sales/Kunden_Datenqualitaet.report-meta.xml`):
    - `<reportType>CampaignList</reportType>` (gemessen via analytics/reportTypes).
    - Columns: `CAMPAIGN_NAME`, `Campaign.ROI__c`, `Campaign.Planned_Budget__c`,
      `Campaign.Actual_Costs__c`, `Campaign.Won_Revenue__c` — Custom-Field-Token-Form
      `Object.Field__c` ist am AccountList-Beleg verifiziert; **Developer verifiziert
      die Tokens nach Deploy** gegen
      `sf api request rest /services/data/v62.0/analytics/report-types/CampaignList`
      (detailColumnInfo) — niemals aus dem Kommentar kopieren.
    - Filter: StartDate im laufenden Jahr. Zwei Kandidaten, der Developer verifiziert
      per Deploy-Oracle + Report-Ausführung (eine 2026-kalendrische Fixture-Kampagne
      muss erscheinen): (1) criteriaItems auf dem Start-Date-Spalten-Token mit
      Operator `within` / Wert `THIS_YEAR`; (2) `timeFrameFilter` mit
      dateColumn=<Start-Date-Token> + `INTERVAL_CURRENT` — ABER INTERVAL_CURRENT ist das
      **Fiscal-Year**-Fenster; weicht die Org-Fiscal-Year vom Kalenderjahr ab, ist
      Kandidat (1) richtig. Tokens für die Spalte erst aus der Analytics-API lesen.
    - `<sortColumn>Campaign.ROI__c</sortColumn>` + `<sortOrder>Desc</sortOrder>`
      (Source-persistable, Beleg 529).
    - `<scope>organization</scope>` (Deploy-Wert; „org" wird verworfen, Beleg 529).
    - `<format>Summary</format>`, showGrandTotal/showDetails true (Haus-Default).
    - `params` co=1 + timeFrameFilter-Mantel wie im Haus mitführen (Drift-Gate-Parität,
      Beleg 529) — Developer gegen die von der Org automatisch hinzugefügten Elements
      der Test-Org-Kopie abgleichen.
    - Report-Ordner: Marketing (existiert im Repo). **Report-Level-Sharing („wer darf
      öffnen") ist nicht in der Quelle** → Org-Schritt (Developer Test-Org, DevOps Prod).

### Layouts

13. `Lead-Lead Layout.layout-meta.xml`: `Campaign__c` hinzufügen (Repo-Delta auf
    master-Datei).
14. **Campaign-Layout/Lightning-Record-Page: Org-Schritt** — im Repo gibt es kein
    Campaign-Layout (gemessen); ein Org-Retrieve würde fremden Org-Stand committen
    (Drift-Gefahr, Haus-Regel 468/469). Developer legt die 7 Felder in Test-Org per
    Layout-Editor/App Builder an; DevOps wiederholt im Prod-Release. Tester prüft
    Classic UND Lightning (Haus-Regel: Repo deckt nur Classic).

## Org-/Release-Schritte (keine Deploy-Artefakte)

| # | Wer | Wo | Schritt | Read-back |
|---|---|---|---|---|
| S0 | Developer | Test-Org | OWD(Campaign) auslesen (Setup → Object Manager → Campaign → Sharing Settings) + Wert im Ticket kommentieren; Weiche gemäß ADR-8 | Kommentierter OWD-Wert |
| S1 | Developer | Test-Org | PS zuweisen: `SCRUM537_Marketing_Campaigns` an einen Marketing-Proxy (Vorschlag: Test527 RepA1 oder ManagerB — additive Zuweisung, Tester kann widersprechen), `SCRUM537_Sales_Campaign_Read` an Test527 RepB1; **und an den CLI-Target-User** (Haus-Regel: Deploy ≠ Assign) | `PermissionSetAssignment`-Query + ein Feld über eine echte Session (runAs-Probe/Playwright) read-back |
| S2 | Developer | Test-Org | Campaign-Layout + Lightning-Record-Page: 7 Felder platzieren; Report-Ordner-Sharing setzen; **Backfill einmalig ausführen**: `sf apex run` → `CampaignRollupBackfill.runOnce()` | Kampagnen-Zahlen im Org (4 Bestandskampagnen: 0/0/0 + kopierte Kosten; genau 1 over budget + 1 Owner-Task) |
| S3 | DevOps | Prod-Release | S1+S2 wiederholen (PS-Zuweisung, Layout, Report-Sharing, Backfill-Lauf) | gleiche Read-backs in Prod |

## Governor-Limits & Bulkification

- Recalculate: 3 SOQL + 1 DML **pro Aufruf**, unabhängig von der Kampagnenzahl
  (GROUP BY, kein SOQL in Loop). Trigger-Batch bis 200 → ein Queueable-Enqueue pro
  Trigger-Kontext, dedupliziert.
- E-Mail-Limit-Check vor Versand (Beleg 428) — kein Hard-Fail bei erschöpftem Limit.
- Backfill: Batch 200, Aggregat-SOQLs pro Chunk (eigene Transaktion) — kein Limit-Konflikt.
- Queueable: mehrtreffernde Deals → mehrere Jobs, jeder recomputet idempotent die
  betroffenen Kampagnen (Konvergenz statt Sperre).

## Technische Acceptance Criteria (zusätzlich zu den PO-ACs)

- T1 `SCRUM537_FlsTest`: Negativ-Probe (runAs nur Sales-PS) — alle neuen Felder
  `isAccessible()==false`; Positiv-Probe (Marketing-PS) — accessible+editable bzw.
  Formeln accessible.
- T2 Rollup-Korrektheit: won/lost/Amount-Änderung/Relink aktualisiert **beide**
  betroffenen Kampagnen; Lead-Änderung (einschl. Konvertierung) ebenso.
- T3 Over-Budget: nur beim Übergang Task+E-Mail; normales Speichern nichts.
- T4 Backfill: kopiert nur bei null, zweiter Lauf ist No-op (keine Doppel-Notification).
- T5 Report-E2E (Tester, Playwright): Fixture-Kampagnen mit 2026er StartDate erscheinen
  im Report, ROI-Sortierung absteigend verifiziert; die 4 Bestandskampagnen
  (2019/2020) erscheinen NICHT (Filter). **Zum Go-Live matcht der Report 0 Records —
  AC ist nur mit Fixtures testbar (Zero-Record-Regel, im Ticket vermerkt).**
- T6 Sales-UI-E2E (Tester): Deal-Seite zeigt Kampagnenname; Budget/Kosten/ROI-Felder
  weder sichtbar noch editierbar (Negativ-Test Pflicht, PO-AC).

## Erwartungswerte aus der gemessenen Test-Org-Datenlage (für Tester/PO)

- 4 Bestandskampagnen, StartDates 2019/2020 → **0 Kampagnen im laufenden Jahr 2026**;
  Report bei Go-Live = 0 Zeilen (Fixtures nötig).
- Nach Backfill: Leads_Sourced/Converted/Won_Revenue = 0/0/0 für alle 4 (gemessen:
  0 CampaignMember, 0 Opportunities mit CampaignId, 1 konvertierter Lead ohne
  Kampagnenbezug). Kosten kopiert: 25000/23500, 10000/11400, 50000/–, 10000/–.
- Genau **1** over-budget-Kampagne nach Backfill (GC Product Webinar 11400 > 10000)
  → genau 1 Owner-Benachrichtigung zum Go-Live.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] ROI-Definition (Gain−Cost)/Cost in %, bei Kosten 0 → 0 — PO kann vor Dev-Ende
      umstimmen (Formel steht zentral in ROI__c, isoliert änderbar).
- [ ] Over-Budget bei leerem Budget: jede Kosten > 0 flaggt — PO kann nachschärfen.
- [ ] Wer taggt Leads mit `Campaign__c` (Import/Integration/UI-Prozess)? — PO.
- [ ] Marketing-Proxy-Benutzer für S1: Vorschlag RepA1/ManagerB (additiv) — Tester
      kann eigene Testbenutzer preferred.
- [ ] OWD-Read-back S0 → falls Private und E2E zeigt „Name am Deal unsichtbar":
      Plan B = OWD Public Read Only (PO-Freigabe), nicht selbst entscheiden.

---
Autorenschaft: architect-agent. Build-Artefakte (Feld-XML, Klassen, PS, Report) sind die
wahre Quelle — dieser Doc ist die Spec, keine Kopierquelle für Namen (Jira-Markdown
korrumpiert `__c`; Haus-Regel). Developer: Branch `feature/SCRUM-537-campaign-roi` (dieser Doc liegt darauf) — die
gesamte Feature-Arbeit entsteht auf diesem Branch.

---

## Developer-Addendum (2026-12-17, nach User-Anweisung — Korrekturen und Org-Schritte)

1. **ADR-4 korrekturbedürftig (Plattform-Faktum ab API 67.0):** „Async Apex
   läuft im System-Kontext" ist FALSCH — Database-Operationen laufen im
   User Mode des enqueueenden/ausführenden Users, FLS wird erzwungen;
   `without sharing` umgeht FLS NICHT (Beleg: `docs/SCRUM-521-design.md`
   ADR-3, User-Anweisung 2026-12-10/17). Umsetzung in 537: alle Queries in
   Rollup/Notifier/Backfill mit `WITH SYSTEM_MODE` (hinter der WHERE-
   Clause), alle Writes mit `Database.update/insert(...,
   AccessLevel.SYSTEM_MODE)`, QueryLocator mit `AccessLevel.SYSTEM_MODE`.
   Verifikations-Probe T2g: User nur mit Sales-PS ändert einen Deal →
   Rollup-Zahlen trotzdem korrekt.
2. **Komponente 3 (Trigger) erweitert — nach User-Anweisung Item 2:**
   `CampaignOverBudgetTrigger` läuft jetzt `(after insert, after update)`.
   Wird eine Kampagne schon über Budget angelegt, wird der Owner
   benachrichtigt (Test T3g; T3d/T3e angepasst). ADR-6 bleibt sinngemäß:
   ein Benachrichtigungspfad (async Notifier), kein Spam bei jedem Speichern.
3. **S0 ERLEDIGT (gemessen):** OWD Campaign = **FullAccess** (Tooling:
   `EntityDefinition.InternalSharingModel`). **Plan B (ADR-8) entfällt** —
   die Sales-PS-Grants (Campaign-Read + Name) bleiben wie designed.
4. **Test-User-Flag (Item 3):** Test-User in `runAs`, die (mittelbar über
   den async Job) Kampagnen schreiben, brauchen
   `UserPermissionsMarketingUser=true` — in `mkSalesUser` (T2g) gesetzt.
5. **Neuer Org-Schritt S4 (Item 5 — Prod-Release, DevOps):** Den
   „Marketing User"-Haken (`UserPermissionsMarketingUser`) setzen für
   (a) den User, der den Backfill startet (`CampaignRollupBackfill.runOnce`
   via `sf apex run`), (b) den CI-/Prod-Validate-User (RunLocalTests fährt
   Kampagnen-Fixtures ein — ohne Flag rot), (c) alle Marketing-Benutzer,
   die Kampagnen/Kosten pflegen. **Beleg:** Campaign-DML ist ohne das
   Flag user-seitig blockiert (537-Blocker 17.12.: CANNOT_INSERT_UPDATE_
   ACTIVATE_ENTITY / „entity type cannot be inserted" — Fix via User-Flag,
   Read-back True).