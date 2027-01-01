# SCRUM-587 — Customer returns of delivered devices: record, track, decide

Authoritative build spec. Architect-Agent, 2027-01-01. Repo stand surveyed: `origin/master` @ `d7da1c0`.

## Ziel

Eine Rücksendung ausgelieferter Geräte wird als eigener Datensatz erfasst (Gerät, Grund, Meldedatum),
durchläuft vier starre Schritte bis zur Entscheidung und macht Spät-/Verzugskennzeichen,
Manager-Freigabepflicht und eine einmalige Erinnerungsaufgabe nachvollziehbar.

## ADR-1 — Apex, kein Flow

Statusmaschine (keine übersprungenen Schritte, Entschieden ist gesperrt), Cross-Record-Guard
(ein offenes Retoure pro Gerät), Rollen-Guard über Permission-Set-Mitgliedschaft und ein
Werktags-SLA-Batch sind Apex-Arbeit. Flows haben in diesem Repo wiederholt
Deploy-/Schema-Probleme verursacht und können die PSA-Guard-Abfrage nicht abbilden.
**Entschieden: Apex (Trigger + Handler + Batch + Scheduler). Kein Flow, keine Flow-API-Version nötig.**

## ADR-2 — Objekt und Name

`Device_Return__c` (Label „Geräterücksendung"), AutoNumber `RET-{0000}` — Haus-Naming
(`Delivered_Device__c`, `Demo_Devic__c`, `Loan_Record__c`: englischer API-Name, deutsches Label;
AutoNumber-Form wie `DLV-{0000}` aus SCRUM-564).
`sharingModel=Private` (Begründung Sharing-Modell), `enableReports=true`, `enableActivities=true`
(Reminder-Task zeigt auf die Retoure).

Basis: `Delivered_Device__c` aus SCRUM-564 (released 27.12.2026, Prod-Bündel) mit
`Customer__c` (Lookup Account, required) und `Delivery_Date__c` (Date, required) — gemessen in
Test-Org: 4 Datensätze, beide Felder gefüllt. `Feiertag__c` (`Datum__c`, OWD Read) wird für die
Werktagsrechnung wiederverwendet.

## ADR-3 — Arbeitstage: Mo–Fr OHNE `Feiertag__c`

Wie SCRUM-564 ADR-2 (User-Entscheidung 25.12.2026, assumption 3 des PO bestätigt):
Werktage = Montag–Freitag abzüglich der in `Feiertag__c.Datum__c` gepflegten Feiertage.
Die Feiertags-Menge wird **einmal pro Lauf** per SOQL `WITH SYSTEM_MODE` geladen (Haus-Pattern
`KontingentService.loadHolidays` / `RecallDeadlineService.holidays()`). Leere Tabelle =
reines Mo–Fr-Verhalten (saubere Degradation).

**Datenlücke (gemessen 2027-01-01): `Feiertag__c` hat 0 Datensätze in Test-Org.** Der
Feiertags-Anteil der Frist ist damit ohne gepflegte Feiertage nicht beobachtbar; der Test
braucht einen Feiertag-Fixture. Offener Punkt O-1.

Werktags-Mathematik: **`RecallDeadlineService.isWorkingDay(Date)` und
`RecallDeadlineService.deadlineFrom(DateTime, Integer)` werden direkt verwendet** (beide public
static, generisch, in Prod seit 27.12.2026). Keine dritte Kopie der Epoch-Anchor-Wochentagslogik,
keine Änderung an 564-Code. Neue Klasse `DeviceReturnDeadlineService` kapselt nur die
Retoure-spezifische Fristlogik und delegiert.

## ADR-4 — „Nur Geräte dieses Kunden": Apex-Guard, kein Lookup-Filter

Ein Lookup-Filter kann nicht gegen ein Feld des Ursprungssatzes prüfen (`Account__c` der Retoure
vs. `Delivered_Device__c.Customer__c`). Durchgesetzt wird die Regel deshalb im Apex-Guard
(`DeviceReturnGuard`, before insert/update): `Device__r.Customer__c != Account__c` ⇒ Exception mit
klarer Meldung. Die Erfassung läuft vom Kundenkontext (Related List auf Account / Kundenseite),
damit `Account__c` gesetzt ist.

⚠️ **Befund:** Die AC „the device picker offers only devices of this customer" ist damit als
**Save-Zeitpunkt-Guard** erfüllt, nicht als gefiltertes Dropdown. Ein tatsächlich gefilterter
Picker bräuchte eine LWC-Komponente (Haus-Pattern `caseRecallPanel`/`recallOverview` aus 564)
plus FlexiPage-Platzierung als Org-Step. Offener Punkt O-2 (PO/User-Entscheidung, blockiert
nicht: der Guard verhindert falsche Erfassung genauso).

## ADR-5 — Statusmaschine und Sperre

`Status__c` Picklist, Default `Angekuendigt`:

| von | erlaubt nach |
|---|---|
| `Angekuendigt` | `Eingetroffen`, `Storniert` |
| `Eingetroffen` | `Pruefung` |
| `Pruefung` | `Entschieden` |
| `Entschieden` | — (gesperrt, jede Änderung ⇒ Exception) |
| `Storniert` | — (terminal; kein Reopen verlangt) |

Keine übersprungenen Schritte, kein Rückschritt. `Storniert` nur aus `Angekuendigt`
(„cancelled as long as the device has not arrived"). Entschieden ⇒ Feldsperre für alle Felder.
Decided/Cancelled sind Endzustände — ein Reopen ist nicht verlangt und wird nicht gebaut
(widerspricht „a decided return can no longer be changed").

## ADR-6 — Rollen-Diskriminator: Permission-Set-Mitgliedschaft

„Refund/Replacement nur durch Serviceleitung, Ablehnung durch jeden Service-Mitarbeiter" ist
keine FLS-Frage (FLS kann „nur wenn spät/beschuldigt" nicht ausdrücken) sondern eine
Regel über den agierenden User → **PSA-Guard-Abfrage** im Apex (Haus-Pattern
`DiscountApprovalService` / SCRUM-564 Approval-Guard, und die 467-Lehre: ein Rollendiskriminator
muss existieren oder die AC ist unerfüllbar).

Der Diskriminator **wird mit designt**: `SCRUM587_Serviceleitung` ist ein neues, eigenständiges
Permission Set. Abgrenzung zu SCRUM-467 dort: damals bekam *beide* Gruppen dasselbe PS, hier
sind es zwei verschiedene PS mit unterschiedlichen Rechten — die AC ist damit testbar.

**Testbarkeit (wichtig für Tester/Developer):** In Test-Org existieren als echte User nur
Meerwais Osmani und devops-agent (gemessen 2027-01-01, 11 aktive User, davon 2 ohne
System-profil-Testdaten); nach Haus-Regel halten **beide** jedes ausgelieferte PS. Positive und
negative Rollen-ACs sind deshalb nur mit **Fixture-Usern** prüfbar: User + PermissionSetAssignment
in `@testSetup` (eigene Transaktion, Haus-Befund MIXED_DML 438/442/483), Business-DML/SOQL
**innerhalb** `System.runAs(businessUser)` (Haus-Shape 555/529/560, z. B. `AccountVisitInfoTest`).
Negativ-Nachweis über `getDescribe().isAccessible()/isUpdateable()` bzw. erwartete Exception —
**keine** try/catch-Flag-Proben (Haus-Befund 430/470: nicht falsifizierbar).

## ADR-7 — Sharing-Modell

`Device_Return__c`: **OWD Private**.

- **Service / Serviceleitung**: `viewAllRecords=true` im eigenen PS (Haus-Shape
  `SCRUM565_Einsatz_Service`) → sehen alle Retouren,_needed für die Manager-Übersicht.
- **Vertrieb**: PS nur Read, **kein** viewAll → Zeilenzugriff über Apex-Read-Shares auf den
  **Account-Owner** (Haus-Pattern `EinsatzSharingService` aus SCRUM-565/555/509:
  `buildShare`/`insertShares` mit `RowCause.Manual` + `Database.insert(..., false,
  System.AccessLevel.SYSTEM_MODE)`, eine Query pro Event, `allOrNone=false`).
  Owner der Retoure (anlegender Service-Mitarbeiter) braucht keinen Share.
- Kunde/Manager-Übersicht: keine Sharing-Regeln, keine OWD-Änderung an bestehenden Objekten.

⚠️ **Befund (gemessen 2027-01-01, erneut wie 25.12.2026): `AccountTeamMember` ist in dieser Org
NICHT supportet** (`sObject type 'AccountTeamMember' is not supported`). „Their customers" kann
daher nur = **Accounts, die der User besitzt** (oder die unter ihm in der Rollen-Hierarchie
liegen) bedeuten. Alle Test-Org-Accounts sind derzeit Meerwais Osmani zugeordnet (gemessen).
Offener Punkt O-3: wenn der PO einen weiteren Kundenbegriff erwartet (Team-Mitgliedschaft,
Territory, Zuständigkeitsfeld), ist das ein Follow-up — der Share-Mechanismus ist dafür
vorbereitet (eine Ziel-User-Liste pro Retoure).

## ADR-8 — FLS: jedes neue Feld in mindestens einem PS

Haus-Regel (SCRUM-550-Befund): auch `required=false`-Lookups brauchen einen
`fieldPermissions`-Eintrag, sonst wird der CI-Smoke-Job rot und überspringt den Apex-Gate-Step.
**Pflicht-Felder sind ausgenommen** (Plattform verweigert Entries auf required; `fls-gate.py`
exemptet sie likewise).

Zweiter Haus-Befund (459/505, in 564 verifiziert): **Trigger-/Service-DML läuft im FLS-Modus des
agierenden Users.** Jede PS, die einen Schreibpfad auslösen kann, braucht Edit-FLS auf jedem Feld,
das der Mechanismus schreibt — also auch auf system-geschriebenen Feldern im User-Kontext
(`Arrival_Date__c`, `Deadline_At__c`, `Decided_At__c`, `Decided_By__c`, `Account__c`-Snapshot).
Der Batch-Pfad bekommt ein eigenes `_System`-PS (Haus 436/437/438/442/555/564), zugewiesen an
Scheduler-User **und devops-agent und Meerwais Osmani** (Haus-FLS-Gate: beide Nutzer der Org).

## Datenmodell — `Device_Return__c`

| Feld | Typ | Pflicht | Wer schreibt |
|---|---|---|---|
| `Device__c` | Lookup(Delivered_Device__c) | ja | User (Picker im Kundenkontext) |
| `Account__c` | Lookup(Account) | ja | **System** bei Insert aus `Device__r.Customer__c`; immutabel |
| `Reason__c` | Picklist | ja | User — `Falsches_Modell`, `Beschaedigt`, `Passt_Nicht`, `Sonstiges` |
| `Reason_Detail__c` | Text(255) | bei `Sonstiges` | User (Validation Rule) |
| `Notification_Date__c` | Date | ja | User (Datum der Kundenmeldung) |
| `Status__c` | Picklist | ja (Default `Angekuendigt`) | User über Statusmaschine; System setzt Zeitstempel |
| `Arrival_Date__c` | Date | — | **System** beim Wechsel → `Eingetroffen` (`Date.today()`); danach read-only |
| `Customer_Fault__c` | Checkbox | — | User im Schritt `Pruefung` (Schaden durch Kundeneigenverschulden) |
| `Decision__c` | Picklist | bei `Entschieden` | User — `Erstattung`, `Austausch`, `Ablehnung` |
| `Decision_Reason__c` | Text(255) | bei `Ablehnung` | User (Validation Rule) |
| `Decided_At__c` | DateTime | — | **System** beim Wechsel → `Entschieden` |
| `Decided_By__c` | Lookup(User) | — | **System** (`UserInfo.getUserId()`) |
| `Deadline_At__c` | DateTime | — | **System** bei Ankunft: 5 Arbeitstage nach `Arrival_Date__c`, Tagesende 23:59 |
| `Late__c` | Formula (Checkbox) | — | Formula: `AND(NOT(ISBLANK(Device__r.Delivery_Date__c)), Device__r.Delivery_Date__c + 30 < Notification_Date__c)` |
| `Overdue__c` | Formula (Checkbox) | — | Formula: `AND(NOT(ISBLANK(Deadline_At__c)), Deadline_At__c < NOW(), NOT(ISPICKVAL(Status__c,"Entschieden")), NOT(ISPICKVAL(Status__c,"Storniert")))` |
| `Is_Open__c` | Formula (Checkbox) | — | Formula: `AND(NOT(ISPICKVAL(Status__c,"Entschieden")), NOT(ISPICKVAL(Status__c,"Storniert")))` — Report-Gate (Haus 467/520/531: Boolean-Gate-Feld `equals True` statt Datumsfilter) |
| `Reminder_Sent_At__c` | DateTime | — | **System** (Batch), „nie zweimal" |

**Kein `Waiting_Days__c`-Feld:** „längste Wartende zuerst" ist genau die Sortierung auf
`Notification_Date__c` **aufsteigend** (älteste Meldung = längste Wartezeit, PO-Assumption 2).
Ein Tage-Zählfeld würde diese Sortierung nur nachbauen und einen zusätzlichen FLS-Eintrag
kosten. Die Sortierung lebt im Report (Komponente 7), nicht im Datenmodell.

Formula-Fields sind read-only ⇒ kein Schreibpfad, keine Edit-FLS nötig, nur Field-Read.
Cross-Object-Formula auf einen Lookup ist Haus-Präzedenz (`Recall_Gefahr_Anzeige__c` aus 564
traversiert `Account`). `Late__c` hängt damit am Lieferdatum des Geräts — wird dieses korrigiert,
ändert sich das Kennzeichen (gewollt: keine veraltete Kopie).

**Kein `Delivery_Date`-Snapshot-Feld:** bewusst weggelassen, weil `Late__c` als Formula direkt auf
`Device__r.Delivery_Date__c` zeigt und ein Snapshot bei einer korrigierten delivery date still
falsch bliebe.

## Komponenten

1. **Objekt + Felder**: `objects/Device_Return__c/` (Object-Meta, 16 Feld-Dateien),
   `objects/Device_Return__c/validationRules/` (2 Rules, siehe 4).
2. **Trigger + Handler**: `triggers/DeviceReturnTrigger.trigger` (before insert, before update,
   after insert, after update) → `classes/DeviceReturnHandler.cls`:
   - before insert: `Account__c` aus `Device__r.Customer__c`; Guard Gerät↔Kunde; Guard
     „ein offenes Retoure pro Gerät"; Default-Status.
   - before update: Statusmaschine, Feldsperne bei `Entschieden`/`Storniert`,
     `Arrival_Date__c`/`Deadline_At__c` bei Ankunft, `Decided_At__c`/`Decided_By__c` bei
     Entscheidung, **Manager-Guard** (PSA-Abfrage) bei `Erstattung`/`Austausch` wenn
     `Late__c || Customer_Fault__c`.
   - after insert/update: `DeviceReturnSharingService.syncShares(...)` (ADR-7).
   Rekursionsschutz über statisches Boolean im Handler (Haus 565).
3. **Guards**: `classes/DeviceReturnGuard.cls` (Gerät↔Kunde, Ein-Offen-pro-Gerät,
   Statusmaschine, Feldsperre) und `classes/DeviceReturnApprovalGuard.cls` (Manager-Only via
   PSA-Query `PermissionSetAssignment` für `SCRUM587_Serviceleitung`). Getrennt, damit die
   Manager-Regel isoliert testbar ist (Haus: `RecallEntryGuard` / `RecallSystemGuard`).
4. **Validation Rules** (Haus-Shape `SCRUM576_Waiver_Reason_Rule`):
   - `SCRUM587_Reason_Detail_Pflicht`: `ISPICKVAL(Reason__c,"Sonstiges") && BLANKVALUE(Reason_Detail__c,"") == ""`
   - `SCRUM587_Decision_Reason_Pflicht`: `ISPICKVAL(Decision__c,"Ablehnung") && BLANKVALUE(Decision_Reason__c,"") == ""`
5. **SLA-Batch**: `classes/DeviceReturnDeadlineBatch.cls` (Schedulable, täglich) +
   `classes/DeviceReturnDeadlineService.cls`. Kandidaten: `Is_Open__c = true` AND
   `Deadline_At__c < now` AND `Reminder_Sent_At__c = null` ⇒ **ein** Task
   (`OwnerId = Record.OwnerId` — PO-Assumption 1, `WhatId = Retoure`, Fällig heute, Betreff
   „Retoure > 5 Arbeitstage ohne Entscheidung") und `Reminder_Sent_At__c = now()`.
   „Nie zweimal" über das Flag (Haus-Pattern `Recall_Customer__c.Reminder_Sent_At__c`).
   QueryLocator + 200er-Chunks, 0 SOQL pro Chunk (Haus 388/436).
   `classes/DeviceReturnDeadlineScheduler.cls` (Haus `RecallDeadlineScheduler`).
6. **Sharing**: `classes/DeviceReturnSharingService.cls` (ADR-7, Haus `EinsatzSharingService`).
7. **Reports** (Haus-Shape: eigener Report-Typ auf `Device_Return__c`, weil Standard-Typen
   Custom-Objekt-Felder nicht exposen — Haus-Befund 557; nested `<columns>`,
   `groupingsDown` FLAT, explizites `timeFrameFilter` INTERVAL_CUSTOM 2000-01-01..2099-12-31,
   sonst verblindet die Org das Current-FQ-Fenster und blendet Zeilen **stumm** aus):
   - `reportTypes/SCRUM587_Geraeteruecksendungen.reportType-meta.xml` (baseObject
     `Device_Return__c`; Spalten: Name, `Account__c.Name`, `Device__c.Serial_Number__c`,
     `Reason__c`, `Notification_Date__c`, `Status__c`, `Late__c`, `Overdue__c`,
     `Arrival_Date__c`, `Deadline_At__c`, `Decision__c`).
   - `reports/Service/SCRUM587_Offene_Ruecksendungen.report-meta.xml`: Filter
     `Device_Return__c$Is_Open__c equals True`, Sortierung „längste Wartende zuerst" =
     `Notification_Date__c` **Asc** (Assumption 2 des PO: Wartedauer = Tage seit Meldung).
     PO-Assumption-Nummerierung mittragen, damit Tester und Release-Notiz dieselbe Definition
     verwenden.
   - `reports/Service/SCRUM587_Ruecksendungen_nach_Grund.report-meta.xml`: Summary,
     `groupingsDown` Monat (`Notification_Date__c`, `dateGranularity=Month`) + `Reason__c`
     (Haus-Prezedenz `SCRUM550_Monatsreport_Servicestunden`: zwei flache `groupingsDown`,
     Datumsgruppierung mit `dateGranularity`). Zählung = Record-Anzahl (Summary zeigt Counts).
   - Gruppierungsfelder **nicht** in `<columns>` wiederholen (Org verweigert das, Haus-Befund
     467/520/550).
   - Report-Ordner-Sharing und Report-Tab-Sichtbarkeit sind **kein Source-Artefakt** (Haus-Befund
     394) ⇒ Org-Step.
8. **Kundenseite**: Related List auf den Account-Layouts (Repo, Classic):
   `<relatedList>Device_Return__c.Account__c</relatedList>` mit Feldern `Status__c`,
   `Notification_Date__c`, `Reason__c`, `Late__c`, `Overdue__c` — Haus-Shape aus
   `Account-Account Layout.layout-meta.xml` (`Monatsabschluss__c.Account__c`,
   `Realignment_Move__c.Account__c`). Alle vier Account-Layouts im Repo aktualisieren.
   Lightning-Platzierung = Org-Step (devops), s. Org-Steps.
9. **Layouts**: `layouts/Device_Return__c-…layout-meta.xml` mit allen Feldern.
   **Explizite Placement** (Haus-Befund 577/578 — stumm übersprungene Placement wird im Review
   abgelehnt): User-Aktionsfelder (`Device__c`, `Account__c`, `Reason__c`, `Reason_Detail__c`,
   `Notification_Date__c`, `Status__c`, `Customer_Fault__c`, `Decision__c`,
   `Decision_Reason__c`) in editable-Section; System-/Audit-Felder (`Arrival_Date__c`,
   `Deadline_At__c`, `Decided_At__c`, `Decided_By__c`, `Reminder_Sent_At__c`, `Late__c`,
   `Overdue__c`, `Is_Open__c`) in readonly/Audit-Section.
10. **Tab**: `tabs/Device_Return__c.tab-meta.xml` (Haus-Shape `Goodwill_Geste__c.tab-meta.xml`).

## Permission-Set-Design (5 PS, Haus-Naming `SCRUM587_*`, Nie-Profil-Edit)

| PS | Zugewiesen an | Inhalt |
|---|---|---|
| `SCRUM587_Return_Read` | ALLE Sales-, Service-, Management-User | Object-Read + Field-Read auf **allen** Feldern von `Device_Return__c` (Zeilenzugriff für Vertrieb kommt über Shares, ADR-7) |
| `SCRUM587_Service_Entry` | Service-Mitarbeiter | Create/Edit auf `Device_Return__c` (kein Delete); Edit-FLS auf allen vom Service-Pfad geschriebenen Feldern **inkl.** der im User-Kontext system-geschriebenen (`Account__c`, `Arrival_Date__c`, `Deadline_At__c`, `Decided_At__c`, `Decided_By__c`) — ADR-8 |
| `SCRUM587_Serviceleitung` | Serviceleitung | wie `Service_Entry` + `viewAllRecords`/`modifyAllRecords`; **gleichzeitig der Rollen-Diskriminator** für die Manager-Only-Regel (PSA-Guard, ADR-6) + Report-Zugriff (Ordner-Sharing = Org-Step) |
| `SCRUM587_Vertrieb_Read` | Vertrieb | nur Read auf `Device_Return__c`, **kein** viewAll/modifyAll; keine Edit-FLS (Zeile sichtbar via Share, Felder nur lesbar) |
| `SCRUM587_Return_System` | Scheduler-User + **devops-agent UND Meerwais Osmani** | Edit-FLS auf `Reminder_Sent_At__c` (Batch-Kontext) + Read auf allen Feldern; kein Object-Edit für User-Pfade |

**Jedes** der 16 neuen Felder muss in mindestens einer `fieldPermissions`-Liste stehen, außer den
Pflicht-Feldern (`Device__c`, `Account__c`, `Reason__c`, `Notification_Date__c`, `Status__c`) —
siehe ADR-8 und die 550-Lehre (fehlender Lookup-Eintrag macht den Smoke-Job rot).

Zuweisung: **jede** ausgelieferte PS wird in Test-Org an `devops-agent` **und** Meerwais Osmani
zugewiesen und per `PermissionSetAssignment` plus einem Feld-Read-back through a real session
belegt (Haus-Regel FLS-Gate Lücke B; SCRUM-382/386/388/390/394/398/421 ships jeweils一个 PS an
niemanden zugewiesen).

## Governor-Limit-Risiken

- Trigger: max. 3 SOQL pro Event (Devices+Customer, offene Retouren je Deviceset, PSA für den
  Manager-Guard nur bei `Entschieden` mit `Erstattung`/`Austausch`), alle auf Id-Sets gegrouped,
  **keine SOQL im Loop**, ein DML-Set.
- Sharing-Sync: eine Query (Account-Owner) + ein `Database.insert(..., SYSTEM_MODE)` pro Event.
- Batch: QueryLocator, 200er-Chunks, 0 SOQL pro Chunk; Feiertags-Menge einmal pro Lauf缓存.
- Volumen ~300 Retouren/Jahr ⇒ kein Chunking-Druck, aber Bulkification bleibt Pflicht
  (CI-Test mit 200 Datensätzen).
- **Mixed DML**: PSA-Query ist read-only, kein Setup-DML im Trigger-Kontext; User+PSA-Fixturen
  gehören in `@testSetup` (eigene Transaktion), Business-DML in den `runAs`-Block
  (Haus-Befund 438/442/483/550: Deploy/Validate erzwingt MIXED_DML **nicht**, ein grüner Deploy
  ist kein Beweis).

## Technische Akzeptanzkriterien / Test-Landkarte

1. `SCRUM587DeviceReturnCoreTest` — Erfassung (Default-Status `Angekuendigt`), Gerät↔Kunde-Guard,
   Ein-Offen-pro-Gerät-Guard mit klarer Meldung, Statusmaschine (kein Überspringen, kein
   Rückschritt), Storniert nur vor Ankunft, Feldsperne bei `Entschieden`.
2. `SCRUM587DeviceReturnRoleTest` — Fixture-User mit/ohne `SCRUM587_Serviceleitung`
   (`@testSetup` + `runAs`): späte Retoure oder `Customer_Fault__c` ⇒ `Erstattung`/`Austausch`
   nur mit PS, `Ablehnung` auch ohne; nicht-späte Retoure ⇒ ohne PS möglich.
   Negativ-Teil **falsifizierbar** gestaltete (erwartete Exception, keine Flag-Probe).
3. `SCRUM587DeviceReturnDeadlineTest` — 5 Arbeitstage nach Ankunft mit Feiertag-Fixture
   (`Feiertag__c`-Datensatz verschiebt die Frist), genau **ein** Task, zweiter Lauf erzeugt
   keinen zweiten Task (`Reminder_Sent_At__c` gesetzt), Owner = Record-Owner.
4. `SCRUM587DeviceReturnFlsTest` — Negativ-Zugriff: Vertrieb-User ohne Edit-PS ⇒
   `getDescribe().isUpdateable()=false`; Vertrieb fremder Account sieht die Retoure nicht
   (Share-Logik); `isAccessible()`-Asserts statt try/catch-Flags.
5. E2E-Spec `tests/e2e/SCRUM-587-device-returns.spec.ts` für die UI-ACs (Kundenseite,
   Manager-Übersicht) — Frontdoor-Exchange in globalSetup, **kein** `networkidle` auf Lightning.

## Org-Steps (devops-agent, nicht CI-gated)

1. OWD `Device_Return__c` = **Private** (OWD ist nicht source-persistierbar; Read-back benennen).
2. Lightning-Platzierung: Related List „Geräterücksendungen" auf der Account-Record-Seite
   (Haus-Befund 460: FlexiPage RecordPage ohne Record-ID tut nichts).
3. Report-Ordner-Sharing + Report-Tab-Sichtbarkeit für die beiden Reports.
4. PS-Zuweisung in Test-Org an devops-agent **und** Meerwais Osmani (alle 5 PS), Read-back.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] **O-1** (User/PO): `Feiertag__c` hat 0 Datensätze in Test-Org (gemessen 2027-01-01). Wer
  pflegt die Feiertage — Niedersachsen oder bundesweit? Bis dahin gilt Mo–Fr Degradation.
- [ ] **O-2** (User/PO): Gefilterter Device-Picker (LWC) statt Save-Guard? Siehe ADR-4/Befund.
- [ ] **O-3** (PO): „Their customers" = Accounts des Users (AccountTeamMember ist in dieser Org
  nicht supportet, gemessen). Falls ein weiterer Begriff gemeint ist: Follow-up.
- [ ] **O-4** (Tester): Negative-Access-Tests je Rolle mit Fixture-Usern (ADR-6) — die beiden
  echten Org-User halten beide PS und können die Rollen-ACs nicht gegeneinander prüfen.

## Carry-forward ausSCRUM-564/565 (gelesen auf origin/master @ d7da1c0)

- 564 ADR-2 (revidiert 25.12.2026): Arbeitstage = Mo–Fr ohne `Feiertag__c` — übernommen (ADR-3).
- 564 ADR-4: OWD ReadWrite wurde für die Recall-Register gewählt, weil Cross-Owner-Writes
  nötig waren. **Hier bewusst anders (Private)**: 587 braucht keine Cross-Owner-Writes im
  Business-Pfad, wohl aber die AC „Vertrieb fremder Account sieht nichts" — die 564-Begründung
  gilt therefore nicht für 587 und wird nicht still semantisiert.
- 565 D8 / `EinsatzSharingService`: Vertriebssicht über Apex-Read-Shares auf Account-Owner —
  übernommen (ADR-7), inkl. Befund `AccountTeamMember` unsupported.
