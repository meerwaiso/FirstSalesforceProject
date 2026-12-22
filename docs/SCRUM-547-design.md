# SCRUM-547 — Sales-Regionsumplanung: Bestandskunden bei Regionswechsel zum neuen Verantwortlichen ziehen

Architect-Agent · Design-Stand 2026-12-20 (Revision R1 2026-12-20) · surveyed `origin/master` @ `1076ca6`
**Revision R1:** ADR-2 revidiert — Executor/Completion von Batchable auf gekettete Queueable-Jobs
umgestellt (SCRUM-527-Trigger-Konflikt, Entscheidung im Ticket vom 20.12.2026). Das
Atomizitäts-Modell (Savepoint pro Zeile) bleibt unverändert.
Dieses Dokument ist die autoritative Build-Spec — bei Namens-Exaktheit gilt die
Datei, nicht der Jira-Kommentar (Jira rendert `__c`/XML kaputt). Repo-Dateien sind
die Quelle der Wahrheit.

## Ziel

Ein Sales-Manager plant eine Regionsumplanung im Voraus (PLZ-Bereiche → Region →
zuständlicher Verantwortlicher + Wirksamkeitsdatum), sieht den vollen Effekt
(betroffene Kunden mit offenen Deals/Fällen/Aufgaben), schließt Einzulkunden aus,
gibt die Planung frei — und zum Wirksamkeitsdatum ziehen Kunde plus offene Arbeit
automatisch zum neuen Verantwortlichen; pro Kunde atomar, mit Fehlerliste,
Key-Account-Entscheidung, Stellvertretung und Benachrichtigung.

## Bestand — was bereits existiert und NICHT neu gebaut wird

Alle Zeilen gegen `origin/master@1076ca6` verifiziert (Befehle in
`docs/SCRUM-547-notizen.md`).

| Artefakt | Pfad | Rolle für SCRUM-547 |
|---|---|---|
| `SalesRegionAssignment__c` | `objects/SalesRegionAssignment__c/` | Live-PLZ→Region-Mechanismus (SCRUM-487/536): `Postal_Areas__c` Text(255), kommagetrennte PLZ-Präfixe („20,21,22"), längster Präfix gewinnt; `Countries__c` (SCRUM-536); `Region_Name__c` Text(40). **Nur als Semantik-Vorbild** — die Planung hält eigene Zuordnungszeilen (ADR-5), Live-Tabelle bleibt unangetastet. |
| PLZ-Matching-Semantik | `classes/LeadOwnerDistributionService.cls` (`resolveRegion`, `?!`-Kollisionsmarker) | Matching-Regeln der Planung **identisch**: Länder-first (wenn gesetzt), sonst längster PLZ-Präfix auf Account-Postleitzahl. |
| `Absence__c` (Org-Objekt, NICHT im Repo!) | Referenziert von `classes/AbsenceSyncHandler.cls` | Abwesenheit + Stellvertreter: `Absent_User__c`, `Start__c`, `End__c`, `Deputy__c`. SCRUM-457 (Prod-Release 29.11.2026, `docs/RELEASE-NOTES.md`). Winner-Regel aus `AbsenceSyncHandler.consider`: jüngstes `End__c` mit `End__c >= today`, Gleichstand → höheres Id. **Wiederverwenden als Lese-Logik, Komponente selbst NICHT ändern** (deren AC7-Hardrule: dort wird nie ein Owner geschrieben). |
| `Account.Is_Key_Account__c` | `objects/Account/fields/` | Key-Account-Flag: manuelle Markierung (SCRUM-471: „set by hand … No scoring, no revenue rule"). Discriminator für die Entscheidungsliste. |
| `CustomerTransferJob` / `CustomerTransferController` / LWC `betreuungsuebergabe` | `classes/`, `lwc/` | House-Patterns: Ownership-Wechsel `without sharing`, Vorschau+Launch-Controller (`@AuraEnabled`), LWC als `lightning__RecordAction` (apiVersion 67.0), Audit-Objekt `sharingModel=Private` + AutoNumber (`TRANSFER-{0000}`). |
| `SalesDepartureHandoverService` | `classes/` | House-Pattern Ziel-Resolution + Audit-Spur, Bulk-Reads mit statischem Cache, `Error_Detail__c` Text(255) deutscher Satz (SCRUM-483). |
| Scheduler | `classes/LeadRedistributionScheduler.cls` u. a. | House-Form `implements Schedulable`; Nightly-Muster etabliert. |
| WebLink-Button | `objects/Forecast_Line__c/webLinks/Rebuild_Forecast.webLink-meta.xml` | House-Form für „Aktion-Button" (`onClickJavaScript` + `sforce.apex.execute`) — für SCRUM-547 bewusst NICHT gewählt (ADR-6): per-Record-Aktion = LWC-RecordAction wie `betreuungsuebergabe`. |
| PS-Namensraum | `permissionsets/SCRUM487_Config_Set / Config_Read / Trace_System / …` | House-Form: Write-PS / Read-PS / System-PS getrennt (SCRUM-436 `CaseReminder`+`CaseReminderSystem`, SCRUM-459/505-Regel: `_Write`-PS für alle Pfade, die Maschinenfelder schreiben). |

## Befund (vorab, decision-relevant)

- **B1 — `Absence__c`-Objektmetadaten stehen nicht im Repo.** Nur Klassen/Trigger/Tests
  referenzieren das Objekt (`git ls-tree origin/master | grep -i absence` → 8 Dateien,
  kein `objects/Absence__c/`). Das Objekt wurde org-seitig deployed (SCRUM-457 Prod-Release
  29.11.2026; Test-Org hielt 2 Zeilen, gemessen 2026-12-16 in SCRUM-536-B2).
  **Konsequenz:** Neue Klassen, die `Absence__c` referenzieren, kompilieren gegen
  Prod-Metadaten im **Prod-Org Drift Gate**. Fehlt das Objekt in Prod-Org, läuft der
  Gate rot — dann ist das ein Eskalationsbefund an PO/user (Objekt-Deployment nachziehen),
  nicht ein Grund, das Objekt als Nebenwirkung dieses Tickets ins Repo zu kopieren.
- **B2 — Test-Org-Konfiguration ist leer.** `SalesRegionAssignment__c` = 0 Zeilen (gemessen
  2026-12-16, SCRUM-536 B2; Prod ebenfalls 0 bis SCRUM-486 gepflegt wird —
  `docs/RELEASE-NOTES.md` 30.11.2026). Die Planungs-Zuordnungen liegen ohnehin auf
  `Realignment_Mapping__c` (ADR-5), aber **Abwesenheits-Fixtures** muss der Developer
  selbst anlegen (Test-Kontext reicht: `Absence__c`-Records im `@isTest`). PO-Regel
  „0 Records = UNTESTED" → der Tester zählt Fixtures mit.
- **B3 — AC-Wortlautlücke bei offenen Cases.** AC „Move" nennt Account-Owner + offene
  Opportunities + offene Aufgaben; AC „Closed work stays" nennt abgeschlossene Cases.
  Die Anwender-Anforderung zählt offene Service-Cases als „travel with" und lässt nur
  **abgeschlossene** Cases beim Bearbeiter. **Design-Entscheidung D-2: offene Cases
  ziehen mit** (nur `OwnerId` geändert). PO bitte AC-Wortlaut angleichen — nicht
  blockierend, Ein-_clause-Delta falls PO anders entscheidet.
- **B4 — Keine Owner-Leseoberfläche.** Alle drei neuen Objekte `sharingModel=Private`
  (House: `CustomerTransfer__c`), Zeilen werden systemgeschrieben. Die Benachrichtigung
  per E-Mail ist die Zustellung an alt/neu Owner (D-4); eine Owner-Listenansicht
  bräuchte ein Sharing-Redesign und ist Scope-Fremd.
- **B5 — Repo trackt nur Classic-Layouts.** Die Account-Related-List „Umzugszeilen"
  = Classic-Layout-Edit im Repo (Branch-Datei = master + dieses Ticket-Delta, nie ein
  Org-retrieved Layout — House 468/469). Lightning-Placement (LWC auf Record Page,
  Related-List-Sichtbarkeit) = Org-Schritt.

## Komponenten (Build-Plan)

### 1. Objekte (alle `sharingModel=Private`, `deploymentStatus=Deployed`)

**`SalesRegionRealignment__c`** — Plan/Kopf. Label „Sales-Regionsumplanung",
Plural „Sales-Regionsumplanungen". `nameField`: AutoNumber `REALIGNMENT-{0000}`,
Label „Plan-Nr." (House: `TRANSFER-{0000}`).

| Feld | Typ | Spec |
|---|---|---|
| `Effective_Date__c` | Date | Label „Wirksam ab", `required=false` (Pflicht erst bei Freigabe via VR-1) |
| `Status__c` | Picklist | Label „Status": `Entwurf` (default), `Freigegeben`, `Abgeschlossen` |
| `Released_By__c` | User-Lookup | Label „Freigegeben von", systemgestempelt |
| `Released_At__c` | DateTime | Label „Freigegeben am", systemgestempelt |
| `Executed_At__c` | DateTime | Label „Ausgeführt am", systemgestempelt |

VR-1 `Release_Effective_Date_Pflicht`: `AND(ISCHANGED(Status__c), ISPICKVAL(Status__c,"Freigegeben"), ISBLANK(Effective_Date__c))` → „Freigegeben braucht ein Wirksamkeitsdatum." (House-Form: `LockReason_PflichtBeiGesperrt`.)

**`Realignment_Mapping__c`** — Zuordnungszeile. Master-Detail → `SalesRegionRealignment__c`
(Feld `Realignment__c`, Label „Plan"; MD ⇒ Cascade-Delete — Plan wird nie gelöscht,
nur Statuswechsel; Zeilen leben mit dem Plan).

| Feld | Typ | Spec |
|---|---|---|
| `Region_Name__c` | Text(40) | Label „Region", `required=true` |
| `Countries__c` | Text(255) | Label „Länder", kommagetrennte LänderNamen — **identische Semantik wie `SalesRegionAssignment__c.Countries__c`** (SCRUM-536: Parser trimt+uppered) |
| `Postal_Prefixes__c` | Text(255) | Label „PLZ-Präfixe", kommagetrennt („20,21,22") — **identische Semantik wie `Postal_Areas__c`** (längster Präfix gewinnt) |
| `Target_Owner__c` | User-Lookup | Label „Zuständlicher Verantwortlicher", `required=true` |

VR-2 `Mapping_Mergebiet_Pflicht`: `AND(ISBLANK(Postal_Prefixes__c), ISBLANK(Countries__c))` → „Je Zeile PLZ-Präfixe oder Länder nötig."
Hinweis FLS (gemessen SCRUM-505): `required=true`-Felder **dürfen keinen `fieldPermissions`-Eintrag** bekommen (Deploy verweigert); sie sind über Objekt-CRUD abgedeckt.

**`Realignment_Move__c`** — Zeile pro affected Kunde: Vorschau + exclusion +
Key-Account-Entscheidung + Fehlerliste + Traceability in EINEM Objekt (ADR-3).
Master-Detail → `SalesRegionRealignment__c` (`Realignment__c`, Label „Plan").
Label „Betroffener Kunde", Plural „Betroffene Kunden".

| Feld | Typ | Spec |
|---|---|---|
| `Account__c` | Account-Lookup | Label „Kunde", `required=true` |
| `Previous_Owner__c` | User-Lookup | Label „Bisheriger Verantwortlicher" (Vorschau-Zeit) |
| `Target_Owner__c` | User-Lookup | Label „Zielverantwortlicher" (Vorschau-Zeit) |
| `Final_Owner__c` | User-Lookup | Label „Tatsächlicher Owner nach Umzug" (Execution; = Stellvertreter bei `Stellvertretung`) |
| `Deputy__c` | User-Lookup | Label „Stellvertreter" |
| `Open_Opportunities__c` | Number(4,0) | Label „Offene Deals (Vorschau)" |
| `Open_Cases__c` | Number(4,0) | Label „Offene Fälle (Vorschau)" |
| `Open_Tasks__c` | Number(4,0) | Label „Offene Aufgaben (Vorschau)" |
| `Is_Key_Account__c` | Checkbox (default false) | Label „Key Account" — **Snapshot** von `Account.Is_Key_Account__c` zum Vorschau-Zeitpunkt |
| `Decision__c` | Picklist | Label „Entscheidung": `Offen` (default), `Übertragen`, `Behalten` — nur für Key Accounts relevant |
| `Status__c` | Picklist | Label „Status": `Vorgesehen` (default), `Ausgeschlossen`, `Verschoben`, `Stellvertretung`, `Fehler` |
| `Error_Detail__c` | Text(255) | Label „Fehlerdetail" — deutscher Satz (House: SCRUM-483 `Error_Detail__c`) |
| `Moved_At__c` | DateTime | Label „Umgezogen am" |

Status-Übergänge (Engine allein schreibt `Status__c` außer `Ausgeschlossen`/`Decision__c` durch den Manager):

- `Vorgesehen` → (Execution) `Verschoben` | `Stellvertretung` | `Fehler`; Key Account `Decision=Offen` → **bleibt** `Vorgesehen` (moved nicht automatisch)
- Manager: `Vorgesehen` → `Ausgeschlossen` (exclusion); `Decision__c`: `Offen` → `Übertragen`|`Behalten` (`Behalten` ⇒ Engine setzt `Status=Ausgeschlossen` bei nächstem Lauf)
- `Stellvertretung` → (Nightly-Completion, Abwesenheit beendet) `Verschoben` | `Fehler`
- `Fehler` → (Manager „Wiederholen") `Vorgesehen` + `Error_Detail` geleert

List Views (House-Form: `objects/SalesRegionAssignment__c/listViews/Regions.listView-meta.xml`):
1. `Betroffene_Kunden` — Filter `Realignment__c` (je Plan), Spalten: Status, Previous/Target/Final Owner, die drei Zähl-Felder.
2. `Key_Account_Entscheidungen` — Filter: `Is_Key_Account__c` = true AND `Decision__c` = Offen.
3. `Fehler_Liste` — Filter: `Status__c` = Fehler.

**Account-Integration:** Related-List „Umzugszeilen" (`Realignment_Move__c` nach `Account__c`)
auf dem **Classic**-Account-Layout (Repo-File = master + Delta, House 468/469: nie
Org-retrieved Layout committen). Lightning = Org-Schritt.

### 2. Apex (`classes/`, apiVersion 67.0 wie Haus)

1. **`RealignmentService.cls`** — zustandslose Pure-Funktionen (House: `LeadOwnerDistributionService`):
   - `resolveTargetOwner(SObject account, List<Realignment_Mapping__c> rows)` → User-Id:
     Länder-first (`Countries__c` enthält `BillingCountry`, parse trim+upper wie SCRUM-536),
     sonst längster PLZ-Präfix auf `BillingPostalCode` gegen `Postal_Prefixes__c`;
     kein Match ⇒ `null` (Kunde bleibt, keine Zeile).
   - `absenceState(Id userId)` → (absent, deputyId, endDate): Winner-Regel über
     `Absence__c` **identisch zu `AbsenceSyncHandler.consider`** (jüngstes `End__c`
     mit `End__c >= Date.today()`; Gleichstand → höheres Id als String).
   - `buildNotificationBodies(...)` — E-Mail-Body je Owner (Verlust-/Gewinn-Liste
     mit offenen Deals: Name + Amount).
2. **`RealignmentPreviewBatch.cls`** — `Database.Batchable` über Account, **Scope 25**,
   Input = Plan-Id. Pro Charge: 1 Account-SELECT (alle Accounts mit
     `BillingPostalCode != null`), 3 Aggregate-SELECTs (`Opportunity`/`Case` je
     `AccountId IN :charge AND IsClosed=false GROUP BY AccountId`; `Task` je
     `WhatId IN :charge AND IsClosed=false` — Task hat kein AccountId, Was-Beziehung
     über `WhatId`), Resolve pro Account, Zeilen-Insert/Update.
   **Re-Preview-Erhalt:** bestehende Zeilen mit `Status=Ausgeschlossen` ODER
   `Decision__c != Offen` überleben (Match über `Account__c`); alle anderen werden
   neu aufgebaut. Vorschau nur bei `Status=Entwurf` (Controller-Guard).
3. **`RealignmentExecutorJob.cls`** — gekettete Queueable-Jobs (Revision R1, ADR-2):
   ein Job = eine Transaktion = **ein Chunk von 20 Zeilen** (`Realignment_Move__c`;
   Input = Plan-Id + Chunk-Start; nur `Status=Vorgesehen`-Zeilen +
   `Decision=Übertragen`-Key-Account-Zeilen; `Ausgeschlossen`/`Offen`/`Fehler`/
   `Stellvertretung`/`Verschoben` werden nicht angefasst — nächtlicher Wiederauflauf
   kann keine Zeile doppelt ziehen). Pro Chunk: Child-Records (offene
   Opps/Tasks/Cases) vorab in Maps gruppieren (**keine SOQL im Loop**). Bleibt
   Restliste, enqueuet der Job den nächsten Chunk (`System.enqueueJob`,
   Queueable→Queueable).
   Pro Zeile: `Database.setSavepoint()` → Ziel-Owner-Abwesenheit prüfen
   (`RealignmentService.absenceState(Target_Owner__c)`):
   - abwesend + `Deputy__c` gesetzt ⇒ Owner = Stellvertreter, Zeile `Stellvertretung`,
     `Deputy__c`/`Final_Owner__c` = Stellvertreter;
   - abwesend + **kein** Stellvertreter ⇒ Zeile bleibt `Fehler` mit Detail
     „Zielverantwortlicher abwesend, kein Stellvertreter hinterlegt" (retryable:
     Manager hinterlegt Deputy oder wartet, „Wiederholen" prüft neu) — D-6;
   - anwesend ⇒ Owner = `Target_Owner__c`.
   DML pro Zeile: Account-Owner-Update + je 1 Bulk-Update der offenen
   Opps/Tasks/Cases der Zeile + Zeilen-Update ⇒ ≤ 4 DML-Statements/Zeile.
   Exception ⇒ `Database.rollback(savepoint)` + Zeile `Fehler` + `Error_Detail__c`
   (deutscher Satz, 255 gezeichnet). **Nur `OwnerId` wird geschrieben** (House
   SCRUM-410/483: keine Status-/Frist-Felder — Construct-by-Construction).
   Letzter Chunk (Restliste leer): Plan-`Status=Abgeschlossen` wenn keine Zeile in
   (`Vorgesehen`,`Fehler`) mehr; Stempel `Executed_At__c`; dann
   `RealignmentNotify` (Chunking siehe Governor).
4. **`RealignmentDeputyCompletionJob.cls`** — gekettete Queueable-Jobs à 20 Zeilen
   (Revision R1, gleicher Grund wie ADR-2) über Zeilen `Status=Stellvertretung`
   (alle Pläne): `absenceState(Target_Owner__c)` erneut
   (stateless — wie `AbsenceSyncHandler`: Storno/Länger/weniger folgt aus Neulesen):
   - Fenster geschlossen ⇒ Umzug auf `Target_Owner__c` (savepoint je Zeile, gleiches
     Fehlerhandling) ⇒ `Verschoben`;
   - Fenster noch offen ⇒ Zeile unverändert (Warten).
   Ein Wechsel des Stellvertreters mitten im Fenster ändert die bereits zugewiesene
   Zeile nicht (bewusst einfach; notiert in D-6).
5. **`RealignmentScheduler.cls`** — `implements Schedulable` (House-Form), nightly:
   (a) Pläne `Status=Freigegeben AND Effective_Date__c <= TODAY` ⇒ je Plan der erste
   `RealignmentExecutorJob` (`System.enqueueJob` — aus Schedulable-Kontext erlaubt,
   Haus-Beleg: fünf released Scheduler rufen dort `Database.executeBatch` auf);
   (b) `RealignmentDeputyCompletionJob`.
   Evidence-Regel House: `System.schedule` akzeptiert + `AsyncApexJob` nach erstem
   Feuer — `CronTrigger` ist im Test-Org nicht querybar (gemessenes Haus-Faktum).
6. **`RealignmentController.cls`** — `@AuraEnabled`, `without sharing` (House 410-Präzedenz),
   für die LWC:
   - `startPreview(Id planId)`: Guard `Status=Entwurf` sonst Exception (deutsche
     Meldung); enqueue `RealignmentPreviewBatch`; gibt Job-Id zurück.
   - `retryErrors(Id planId)`: setzt `Fehler`-Zeilen des Plans auf `Vorgesehen`
     + leert `Error_Detail__c`; enqueue den ersten `RealignmentExecutorJob`
     (`System.enqueueJob`); gibt Job-Id zurück.
   Freigabe bewusst **kein** Apex-Pfad: Manager pflegt `Status__c` = `Freigegeben`
   über den Standard-Record (VR-1 erzwingt das Datum).
7. **`SalesRegionRealignmentTrigger.trigger`** (before update, auf Plan — House
   „ein Trigger pro Objekt"): bei Wechsel → `Freigegeben`: `Released_By__c =
   UserInfo.getUserId()`, `Released_At__c = Datetime.now()`.
8. **`RealignmentNotify.cls`** — E-Mail-Versand je betroffenem Owner
   (`Messaging.SingleEmailMessage`, House: `CampaignOverBudgetNotifier`):
   alt-Owner = „Verlust"-Liste, Ziel-Owner = „Gewinn"-Liste, bei `Stellvertretung`
   zusätzlich der Stellvertreter (D-5). Je E-Mail: Kunde + offene Deals (Name+Amount)
   als HTML-Liste. **Chunking:** > 10 Owner ⇒ mehrere Async-Jobs (E-Mail-Limit je
   Transaktion — Zahl beim Build gegen offizielle Doku prüfen, Skill
   `fetching-salesforce-docs`; nicht aus dem Kopf davon ausgehen).
9. **LWC `salesRegionRealignment`** — `lightning__RecordAction` (ScreenAction) auf
   `SalesRegionRealignment__c`, apiVersion **67.0**, Targets wie
   `betreuungsuebergabe.js-meta.xml`; Buttons „Vorschau berechnen" +
   „Fehler wiederholen" → Controller. Placement auf Record Page = **Org-Schritt**
   (Repo trackt nur Classic; House-Befund).

### 3. Permission Sets (nie Profile; House SCRUM487-Namensraum)

| PS | Inhalt | Zugewiesen an |
|---|---|---|
| `SCRUM547_Realignment_Manager` | Objekt-CRUD: Plan C/R/U/D, Mapping C/R/U/D, Move- Zeile R/U; `fieldPermissions` auf **alle** Felder der drei Objekte **except** `required=true`-Felder (`Region_Name__c`, `Target_Owner__c`, `Account__c` — Deploy verweigert Einträge auf Pflichtfeldern, gemessen SCRUM-505) | Sales-Manager-Persona (Test-Org: CLI-Target-User + menschliches Testkonto) |
| `SCRUM547_Realignment_Read` | R auf alle drei Objekte + alle Feld-Reads | Sales-Management/Audit (House: `SCRUM487_Config_Read`) |
| `SCRUM547_Realignment_Write` | `editable=true` auf genau die Maschinen-Felder: Plan (`Status__c`, `Released_By__c`, `Released_At__c`, `Executed_At__c`), Move-Zeile (`Status__c`, `Error_Detail__c`, `Moved_At__c`, `Final_Owner__c`, `Deputy__c`, `Open_*__c`, `Is_Key_Account__c`, `Previous_Owner__c`, `Target_Owner__c`) | **Alle Pfade, die Maschinen-Felder schreiben** (Haus-Regel SCRUM-459/505, gemessen): Scheduler-Runner-User (Test-Org: CLI-User; Prod: DevOps-Release-Schritt), synchronous Trigger-Kontexte, Batch-Runner |

**Deploy ≠ Assign (Haus-Regel, sechsfach gemessen: SCRUM-382/386/388/390/398/421):**
Der Developer weist jede PS im Test-Org zu (CLI-Target-User + menschliches Testkonto),
liest die `PermissionSetAssignment`-Zeilen zurück und liest **ein** Feld durch eine
echte Session, die die PS trägt — die Read-back gehört in den Developer-Handoff-Kommentar.

### 4. Sharing

- Drei neue Objekte: `sharingModel=Private` (House: `CustomerTransfer__c`).
  **Keine** Sharing-Regeln, **keine** OWD-Änderungen an Standard-Objekten.
- Owner-Wechsel ⇒ Standard-Sharing-Recalculation; SCRUM-410 ADR-3 verifiziert
  (Test-Org, 2026-09-11): keine Owner-Default-Sharing-Regeln für
  Account/Contact/Case/Opportunity ⇒ neuer Owner hat über Ownership immer Zugriff.
- Stellvertreter-Szenario: Stellvertreter sieht nur die ihm zugewiesenen Kunden
  (Owner-Zugriff) — „no data beyond the deputy's need" erfüllt (PO-Kommentar 24903).
- Abgeschlossene Deals/Fälle bleiben beim Bearbeiter ⇒ dessen Zugriff bleibt.

### 5. Governor-Limits (Entwurfs-Mathematik)

- **Preview** (Scope 25): ~4 SELECT/Charge (1 Account + 3 Aggregate), 1 Insert/Update
  — konstant je Charge, keine SOQL im Loop.
- **Execution** (Queueable-Job = 1 Transaktion = 20 Zeilen): 4 SELECT/Chunk +
  ≤ 4 DML-Statements/Zeile × 20 = ≤ 80 DML-Statements/Chunk + Savepoints — unter
  150 (DML-Statement-Limit) mit Margin; Limits zählen Versuche, Rollback setzt sie
  **nicht** zurück. Die 10-Minuten-Grenze gilt pro Chunk-Transaktion, nicht über
  die Kette; jeder Chunk ist eine frische Transaktion mit frischen Limits.
- **Volumen:** „mehrere tausend Kunden" ⇒ 3.000/20 = 150 gekettete Jobs — keine
  Plattform-Grenze für Kettenlänge; House-Präzedenz SCRUM-410 (300 Kunden,
  „einige tausend Child-Records") dokumentiert denselben Rahmen im Queueable.
- **E-Mail:** Chunking je 10 Owner (siehe `RealignmentNotify`).
- **Trigger-Nebenwirkungen:** viele Account-Trigger lauschen auf Owner-Wechsel
  (Data-Quality/Group-Rollups) — Recomputes sind Bulk-fähig (Haus);
  `AccountLockGuard` blockiert keinen Owner-Wechsel (er auto-cleart nur
  `Lock_Reason__c`; Sperre blockiert nur Neuanlage von Opportunities —
  `OpportunityLockedAccountGuard`). Gesperrte Accounts lassen sich umziehen;
  falls ein fremder Guard doch wirft, landet die Zeile als `Fehler` in der
  Retry-Liste (gewünschtes Verhalten).

## Architektur-Entscheidungen (ADRs)

1. **ADR-1 — Apex statt Flow** (Haus-Default-Regel): Batchable mit Savepoint-Atomizität,
   Scheduler, Async-E-Mail, zustandslose Abwesenheits-Auflösung über Tausende Kunden —
   Flow kann Kernpunkte (per-record Savepoint-Isolation, Async-Orchestrierung,
   Fehlerlisten-Retry) nicht sauber.
2. **ADR-2 — Atomizität pro Kunde via Savepoint, orchestriert über GECKETTETE
   QUEUEABLE-JOBS (Revision R1).** Das Ticket verlangt explizit: „either a customer
   moves completely … or it stays exactly as it was and shows up in an error list" —
   ein alles-oder-nichts-Queueable (House 410) kann eine Fehlerliste pro Kunde nicht
   produzieren. `Database.setSavepoint()`/`rollback` je Zeile gibt genau diese
   Halb-Atomizität; die Zeile selbst ist der FehlerEintrag.
   **Ursprünglich Batchable — in R1 verworfen, gemessen (Developer, Ticket 20.12.):**
   `OpportunityForecastTrigger` (SCRUM-527) ruft bei Owner-Wechsel von Opportunities
   `ForecastRecalcBatch.enqueue` → `Database.executeBatch` auf; aus Batch-Execute-
   Kontext verboten (`System.AsyncException`, zweimal in Test-Org gemessen: Validate
   + Org nach echtem Deploy). Die Engine wird zu geketteten Queueable-Jobs (ein Job
   = eine Transaktion = ein Chunk; Savepoint je Zeile bleibt — Atomizität unverändert),
   der Scheduler enqueuet den ersten Job. Queueable-Kontext erlaubt den Trigger-Enqueue:
   die Plattform-Exception enumeriert die verbotenen Kontexte (batch start / batch
   execute / future) — Queueable fehlt; Haus-Beleg für Schedulable→executeBatch:
   fünf released Scheduler (u. a. `AccountLastContactScheduler` L25).
   **Vorbedingung-Beweis bleibt Pflicht:** erster konvertierter Chunk-Lauf gegen das
   T4c-Fixture; erscheint dort AsyncException in Queueable-Kontext → STOP und
   Eskalation an den Architekten, nicht blind auf den Trigger-Guard wechseln.
3. **ADR-3 — Materialisierte Vorschau-Zeilen statt Live-Berechnung.** Ein Objekt
   (`Realignment_Move__c`) trägt Vorschau, Exclusion, Key-Account-Entscheidung,
   Fehlerliste und Traceability; Standard-List-Views genügen dem Manager; Re-Preview
   erhält Exclusions/Entscheidungen. Live-Berechnung müsste Exclusions woanders
   speichern und könnte keine Entscheidungs-/Fehlerzeilen tragen.
4. **ADR-4 — Stellvertreter-Kompletion über Nightly-Scheduler (stateless), nicht
   via `AbsenceSyncTrigger`.** SCRUM-457-Komponente hat eine AC7-Hardrule („the owner
   is NEVER written here") — sie wird **nicht** geändert. Der Completion-Batch liest
   `Absence__c` bei jedem Lauf neu (Winner-Regel wie der Handler): Storno,
   Verlängerung und „eine von mehreren Abwesenheiten fiel weg" folgen ohne zweiten
   Schreibpfad (House-Argument aus `AbsenceSyncHandler`-Header).
5. **ADR-5 — Plan-lokale Zuordnungszeilen, Live-`SalesRegionAssignment__c` unangetastet.**
   „Nothing happens until the manager releases" schließt editing der Live-Tabelle aus
   (Lead-Routing würde sofort wirken; es gibt kein Draft-Konzept). Die Planung hält
   eigene Zeilen mit **identischer Matching-Semantik** (SCRUM-487/536). Ob und wann
   die neue Karte auch das Lead-Routing übernimmt, ist eine separate Entscheidung
   (PO) — nicht Scope dieses Tickets.
6. **ADR-6 — UI-Oberfläche: LWC-RecordAction (House `betreuungsuebergabe`) +
   Standard-Objektseiten + List Views.** Alles Standard-Editierbare (Plan-Fields,
   Mapping-Zeilen, Exclusion via Status, Entscheidung via `Decision__c`, Freigabe via
   Status) bleibt Standard-CRUD; nur die zwei Aktionen (Vorschau, Wiederholen)
   brauchen Code. WebLink-`onClickJavaScript`-Alternative (House `Rebuild_Forecast`)
   verworfen: per-Record-Kontext in Lightning unzuverlässig, LWC-Muster etabliert.
7. **ADR-7 — Benachrichtigung zum Ausführungszeitpunkt, nicht zum Freigabezeitpunkt.**
   Die Liste muss dem, was tatsächlich passierte, entsprechen (Exclusions,
   Key-Account-Offene Entscheidungen, Stellvertretung, Fehler ändern sie). AC-Wortlaut
   („Given a released realignment") deckt das:released-but-not-yet-due-Pläne werden
   nicht vor Execution notified. PO-Bestätigung erbeten (D-5).

## Design-Entscheidungen (PO-Bestätigung erbeten — alle nicht blockierend)

- **D-2 Offene Cases ziehen mit** (Begründung B3: Anwender-Formulierung „travel with" +
  AC „Closed work stays" nennt nur **abgeschlossene** Cases).
- **D-3 Kunden-Population = alle Accounts**, deren PLZ auf eine Zuordnungszeile mit
  abweichendem Ziel-Owner trifft (kein Sales-Mitgliedschafts-Filter — der
  `DiscountApprovalManager__c`-Roster ist Lead-Rotation und in Test-Org/Prod unbesetzt
  gemessen, SCRUM-536 B2).
- **D-4 Owner-Zustellung = E-Mail** (B4); keine Owner-Listenansicht in diesem Scope.
- **D-5 Benachrichtigung timing = Execution** (ADR-7); Stellvertreter erhält
  zusätzlich die ihm zugewiesene Liste.
- **D-6 Kein Stellvertreter bei Abwesenheit ⇒ Zeile `Fehler` (retryable)**, Kunde
  bleibt beim alt-Owner; ein Deputy-Wechsel mitten im Fenster ändert die zugewiesene
  Zeile nicht.

## Technische Acceptance Criteria (jede PO-AC ⇒ benanntes Artefakt)

| PO-AC | Artefakt / Test |
|---|---|
| Prepare (Draft-Plan, keine Datenänderung) | Objekt 1+2; `SCRUM547RealignmentTest.testPrepareCreatesNoMoves` |
| Preview (alle affected Kunden, Owner von→nach, 3 Zähl-Felder) | `RealignmentPreviewBatch`; `testPreviewCountsMatchFixtures` (Fixtures zählen, B2/PO-Regel 0=UNTESTED) |
| Exclusion | `Status=Ausgeschlossen` + Re-Preview-Erhalt; `testExclusionSurvivesRepreview` |
| Release gate | Executor nur bei `Freigegeben`; `testUnreleasedPlanMovesNothing` |
| Move (Owner + offene Opps + offene Aufgaben + D-2: offene Cases) | `RealignmentExecutorBatch`; `testMoveTakesOpenWorkOnly` |
| Closed work stays | `testClosedOppsAndCasesKeepPreviousOwner` |
| Key accounts (Separate Liste, keine Auto-Moves, Entscheidung pro Kunde) | `Is_Key_Account__c`-Snapshot + `Decision__c` + List View 2; `testKeyAccountDecisionPaths` (Offen/Übertragen/Behalten) |
| Deputy (vorübergehend → zurück bei Ende) | `absenceState` + `Stellvertretung` + Completion-Batch; `testDeputyHoldAndCompletion` |
| Notification (alt+neu Owner, offene Deals gelistet) | `RealignmentNotify`; `SCRUM547RealignmentNotifyTest` (Capture-Pattern aus `CampaignOverBudgetNotifyTest` lesen) |
| Traceability (vorheriger Owner, Welche-Planung, wann) | Zeilen-Felder + Account-Related-List; `testTraceabilityFieldsRecorded` |
| Atomicity (pro Kunde alles-oder-nichts + retryable Fehlerliste) | Savepoint-Muster; `testAtomicityForcedFailure` (eine Zeile wirft → `Fehler`, übrige `Verschoben`, fehlgeschlagener Kunde unverändert) + `testRetryAfterFailure` |
| FLS (Haus-Paar) | `SCRUM547RealignmentFlsTest` (Form `SCRUM382CustomerSinceDaysFlsTest`/SCRUM487): mit PS lesbar/editierbar, ohne PS kein Zugriff; **Negativ-Zugriffstest gegen eingeschränkten User ist Pflicht** |
| Bulk | `testBulkTwoThousandAccounts` (Factory im Test-Kontext; Test-Org hält nur 268 Accounts, gemessen SCRUM-483) |

Test-Deploy-Hausregel: `RunSpecifiedTests --tests` für die eigenen Klassen; die volle
Suite gehört CI. Mixed-DML-Regel (Haus 438/442/483): Setup-DML (PSA, User,
Absence-Fixtures) nicht in derselben Transaktion wie Business-DML der Beweise —
Beweise splitten.
**Ketten-Test-Pattern:** Queueable-Ketten deterministisch fahren (`Test.startTest()`/
`stopTest()` pro Ketten-Glied, bis die Restliste leer ist); `SCRUM410CustomerTransferTest`
ist die Referenz für einen einzelnen Queueable-Job, nicht für eine Kette.
**FLS-Gate-Note (gemessen, `OpportunityForecastTrigger` L22-31):** Der Trigger enqueued
den Forecast-Recompute NUR, wenn der agierende User FLS auf `Is_Committed__c` hat —
sonst ist er ein stiller No-op (Haus-Kommentar dort: Konvergenz über den
Rebuilder-WebLink). Damit der Recompute aus der Engine tatsächlich feuert, muss der
Engine-Runner (Test-Org: CLI-/Scheduler-User; Prod: Automation-User beim Release)
das `SCRUM527_Forecast_Read`-PS tragen — gehört in die PS-Zuweisungs-Org-Schritte.
Ohne: Moves funktionieren, Recompute wird übersprungen, Konvergenz manuell.
**Latenter Befund 483 (Code-Lesung 20.12.2026, UNVERIFIZIERT im Org):**
`SalesDepartureHandoverBatch.moveOpenOpportunitiesChunk` (L100-127) bewegt Owner
offener Opportunities in Batch-Kontext — der 527-Trigger würde dort auf denselben
AsyncException-Pfad laufen, sofern der Runner FLS auf `Is_Committed__c` trägt
(heute vermutlich nicht → Gate-Skip). Falls ein Prod-Runner dieses FLS trägt, ist
SCRUM-483 auf diesem Pfad latent defekt — dann eigener Bug-Ticket (Haus-Regel),
nicht Scope von 547.

## Org-Schritte

**Developer (Test-Org):**
1. `RealignmentScheduler` nightly scheduln (`System.schedule`; Evidence: akzeptiert +
   `AsyncApexJob` nach erstem Feuer).
2. Alle drei PS zuweisen (CLI-Target-User + menschliches Testkonto) + Read-back
   (PSA-Query + ein Feld durch echte Session) in den Handoff-Kommentar.
3. Fixtures für Tests (B2) — Test-Kontext genügt.

**DevOps (Prod, beim Release — nicht jetzt):**
1. Scheduler scheduln; `SCRUM547_Realignment_Write` dem Automation-User zuweisen.
2. LWC-Placement auf Record Page (Lightning = Org; Repo Classic only, B5).
3. **B1-Check:** `Absence__c` in Prod-Org vorhanden? (Drift Gate kompiliert gegen
   Prod-Metadaten.) Fehlt es: Eskalation an PO/user — Objekt-Deployment nachziehen,
   nicht als Nebenwirkung dieses Tickets vendor'n.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] B3/D-2: PO bitte AC-Wortlaut „Move" angleichen (offene Cases ziehen mit).
- [ ] D-3/D-4/D-5/D-6: PO-Bestätigung der Design-Defaults.
- [ ] User-Antworten auf die zwei PO-Fragen sind eingetroffen? **Vorab beantwortet
      durch Repo-Evidenz:** Key-Accounts = `Account.Is_Key_Account__c` (manuell,
      SCRUM-471); Abwesenheit/Stellvertreter = `Absence__c` (SCRUM-457, Prod seit
      29.11.2026). User-Bestätigung willkommen, ändert am Design nichts.
- [ ] Lead-Routing-Übernahme der neuen Karte nach Release: separates Ticket (ADR-5).

## Build-Reihenfolge für den Developer

1. Drei Objekte + Felder + VRs + List Views — Form-first gegen Org prüfen
   (Skill `metadata-shape-oracle`: check-only `deploy validate --async` + `deploy
   report`, nie `RunLocalTests` — 24-h-Budget).
2. PS-Files + Test-Org-Zuweisung + Read-back.
3. Apex (Service → Jobs → Trigger → Controller → Notify) + LWC + Classic-Layout-Delta.
4. Tests (drei Klassen oben) + `RunSpecifiedTests`-Deploy.
5. Scheduler scheduln, Fixtures, Read-backs.
6. PR (ein PR pro Ticket, Branch `feature/SCRUM-547-…` frisch von master, Ticket-Nummer
   im Namen) + Manifest (House-Form `manifest/scr547-phase*.xml`).

## Entscheidung 24912 (Architect, 2026-12-21) — T10-Beweisträger-Aufteilung (nachtragend)

Die technische AC „Bulk ~2000 Zeilen je Schicht" wird durch die Entscheidung
**Option (a)(c)** (Ticket-Kommentar 24912, final) getragen — Maßstab bleibt
voll, der Beweisträger teilt sich:

- **T10 (Apex, CI-stabil)**: volle 2001 Zeilen (Fixture unverändert: 2001
  Accounts + 2001 Move-Zeilen je EIN Bulk-Insert, offener Deal auf Zeile 2001,
  Plan-Freigabe unter runAs(mgr)) — **ohne Executor-Fenster** (startTest/
  stopTest, job.execute, AsyncException-Catch entfallen). Begründung: über 6
  CI-Heads kombinations-scope instabil (4x LimitException im Fensterbereich,
  2x Internal Salesforce Error 1294117465); das Fixture-Segment durchlief
  alle 6 Läufe. Asserts: 2001 Zeilen „Vorgesehen", 0 „Verschoben", 0 „Fehler",
  alle Kunden auf Alt-Owner, Deal Zeile 2001 auf Alt-Owner, Plan
  „Freigegeben", Executed_At__c == null.
- **Chunk-Semantik**: T2 (Drive), T9 (Atomarität/Savepoint), T11 (Ketten-Ende)
  — kombinations-scope-grün.
- **Drive bei Maßstab, Arbeits-Posten, volle Kette**: **E2E in der Test-Phase**
  (echte 101-Job-Kette in echten Async-Transaktionen: 2000 Kunden seeden,
  davon 50 mit offenen Arbeits-Posten gemäß D-2; echter Pfad anlegen +
  freigeben; asynchrones Polling auf Abschluss, Minutenbereich; Verifizierung:
  Plan „Abgeschlossen" + Executed_At__c, alle Zeilen rechnungsfähig, Kunden
  auf Ziel-Owner, offene Arbeit nach D-2, keine Governor-Fehler; danach
  Löschplan für die geseedeten Kunden).
- **Plattform-Grenze (gemessen, Haus-Register)**: ein startTest/stopTest-Paar
  pro Methode; async→async-Enqueue im Test-Kontext = Maximum stack depth;
  geflushter Job kann nicht erneut enqueuen ⇒ die volle 101er-Kette ist im
  Apex-Test prinzipbedingt nicht darstellbar — das Design hatte ihr den
  E2E-Beweis bereits zugewiesen (§Test-Strategie).
- **Ehrliche Grenze**: die Internal-Error-Läufe nennen keine Fehlerposition;
  sollte der Internal-Fehler jeden Segment treffen (nicht nur das Fenster),
  ist T10 ohne Fenster nicht mathematisch grün garantiert — Abhilfe CI-Rerun;
  die Evidenz-Träger bleiben Einzel-Lauf grün + E2E.

### Nachtrag 24914 (Architect, 2026-12-21) — T10@500 ersetzt T10@2001

Die obige T10-Zuweisung („volle 2001 Zeilen") ist durch **Entscheidung 24914
final superseded**: 2001 Accounts in EINER Test-Methode ist plattformseitig
eine Münzwurf-Entscheidung (7 Messungen: 1× grün byL3p 36,6 s; rot via
Duplicate-Guard-Stack byOpj; rot am ersten Assert CI #1259/Run 50747101111
und Sync-Lauf). Der Fixture-Segment sitzt selbst am CPU-Budget-Rand — die
24912-Prämisse („nur das Fenster instabil") ist falsifiziert, die 24913-O(n²)-
Lesart war falsch (523-Bucketing: `pairsFor` O(n) bei eindeutigen Namen).

**Geltende Aufteilung (24914):**

- **T10 (Apex)**: **500 Accounts / 500 Move-Zeilen**, ohne Fenster — die
  haus-probierte Zahl (SCRUM523DuplicateGuardPerfTest T2: 500-Account-
  One-Shot-Insert gegen live 400er-Pool innerhalb des CPU-Limits, beide Modi,
  gleiche Trigger-Kombi Guard+Scoring). `Database.insert(recs,
  allowSaveOptions())` PFLICHT (Prod-Drift-Gate fährt die Klasse gegen Prod,
  Fuzzy-Regel aktiv; 544-Präzedenz DUPLICATES_DETECTED row 200). Fixture-
  Namen 'TEST-SCRUM547-…' (Token-Familie → fixtureFamily 'scrum',
  CustomerDuplicateService L491-493 — Listen-Hygiene). Asserts: 500
  „Vorgesehen" / 0 „Verschoben" / 0 „Fehler" (eine GROUP-BY-Query), Deal
  Zeile 500 auf Alt-Owner, Plan „Freigegeben", Executed_At__c == null.
  Methode: `testBulkFiveHundredAccountsMaterialize`.
- **E2E (Test-Phase)**: unverändert der **2000er-Maßstabs-Träger** (Spec
  oben, Zeilen 433–439 — 2000 Kunden, ~50 mit Arbeits-Posten, echte 101er-
  Kette, Polling, Verifikation, Löschplan). Der Maßstab des Beweises ist
  NICHT geschrumpft, nur der Ort wechselt dorthin, wo die Plattform ihn
  stabil trägt (echte Async-Transaktionen).
- **Stopp-Regel**: falls T10@500 in CI flipped → STOP + Eskalation mit Stack;
  kein Weiter-Kürzen ohne Architekt-Entscheidung.
