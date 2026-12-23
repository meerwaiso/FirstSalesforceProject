# SCRUM-553 — Architekturbewertung: Demo-Geräte im Voraus reservieren

**Stand:** 23.12.2026, Architect-Agent. Repo-Basis: `origin/master` @ `8d700dc` (fetch vor Recherche).
**Org-Checks (Test-Org, read-only, 23.12.2026):** `Demo_Devic__c` = 0 Datensätze, `Loan_Record__c` = 0 Datensätze; `SCRUM468_Writeoff` zugewiesen an Meerwais Osmani + devops-agent (PermissionSetAssignment-Query); `Demo_Reservation__c` existiert nicht (Query INVALID_TYPE) — Name frei.
**Autoritative Spec:** dieses Dokument. Der Jira-Kommentar ist nur Zustellung.

## Ziel
Vertriebler reservieren ein Demo-Gerät für einen Kunden im Voraus; Doppelbelegungen werden beim Speichern sofort verhindert, die Abholung erzeugt automatisch den Loan, No-Shows und Überfälligkeiten werden gemeldet.

## Bestandsmuster (verifiziert, nicht geraten)
- `Demo_Devic__c`: AutoNumber `DEV-{0000}`, `Status__c` Picklist restricted (Available/Lent_Out/Written_Off), OWD ReadWrite, intern.
- `Loan_Record__c`: AutoNumber `LOAN-{0000}`, Felder `Loan_Devic__c`/`Loan_Customer__c`/`Loan_Colleague__c` (Lookups), `Loan_Start_Datum__c`/`Loan_Due_Datum__c`/`Loan_Return_Datum__c` (Date, alle `required=false`), `Loan_Is_Open__c` (Formel `ISBLANK(Return)`), `Loan_History_Facts__c` (Text, guard-geschrieben).
- Guards: `LoanRecordGuard` (beforeInsert: bulk-device-query, batch-local `openInBatch`, addError mit Name+bis wann), `DemoDevicWriteoffGuard` (Marker-PS `SCRUM468_Writeoff`, eine PSA-Query pro Save).
- Notification-Haus: **in-app = FeedItem** (`OpportunityOverdueNotification`), **E-Mail = inline `Messaging.SingleEmailMessage`** (`CampaignOverBudgetNotifier`/`KontingentNotifyJob`, kein EmailTemplate-Verzeichnis im Repo), E-Mail-Limit-Check vor Versand (Haus 428/537).
- Scheduling-Haus (SCRUM-550): Scheduler-Klasse im Repo, `System.schedule` ist **Org-Step** (Laufzeitobjekt). Cron-Slots: 03:00 (GroupRollupNightly) und 06:00 (OpportunityOverdue) house-reserviert, 04:00 = SCRUM-550-Vorschlag.
- Formula-Checkbox als Filter-Haus (`Demo_Devic__c.Overdue_Today__c` → ListView SCRUM468_Overdue).
- Layouts: nur Classic im Repo; `Account-Account Layout` ist das gepflegte Account-Layout (enthält custom related lists); flexipages-Verzeichnis enthält nur Util-Seiten (keine Record-Pages).

## Datenmodell

### Neues Objekt `Demo_Reservation__c` (Label "Demo Reservation")
- AutoNumber `RES-{0000}` (Haus DEV-/LOAN-), `sharingModel` ReadWrite, `externalSharingModel` Private, `enableSharing` true, **`enableReports` true** (AC11), `enableActivities` false, intern only (kein Experience Cloud).
- Alle Felder `required=false` — Haus-Pattern: Existenz/Logik per Guard mit friendlicher Meldung erzwungen (`Loan_Start_Datum__c` ist ebenfalls required=false; `required=true` würde fieldPermissions-Deploy blockieren, gemessen SCRUM-505, und fls-gate exemptet required-Felder).

| # | Feld | Typ | Rolle |
|---|------|-----|-------|
| 1 | `Reservation_Device__c` | Lookup(Demo_Devic__c) | gerät (Guard: Pflicht, nicht Written_Off) |
| 2 | `Reservation_Customer__c` | Lookup(Account) | kunde (Guard: Pflicht) |
| 3 | `Reservation_Colleague__c` | Lookup(User) | Guard-Default = Running User (Haus `Loan_Colleague__c`) |
| 4 | `Reservation_Start_Date__c` | Date | von (Guard: Start<=End) |
| 5 | `Reservation_End_Date__c` | Date | bis |
| 6 | `Reservation_Status__c` | Picklist restricted | `Reserved` (Default), `Picked_Up`, `Cancelled`, `Released` |
| 7 | `Reservation_Loan__c` | Lookup(Loan_Record__c) | verknüpfter Loan, nur Pickup-Flow schreibt |
| 8 | `Reservation_Upcoming_4W__c` | Formula(Checkbox) | AC11-Filter: `AND(ISPICKVAL(Reservation_Status__c,'Reserved'), NOT(ISBLANK(Reservation_Start_Date__c)), Reservation_Start_Date__c >= TODAY, Reservation_Start_Date__c <= TODAY + 28)` |

- Layout-Datei `Demo_Reservation__c-Demo Reservation Layout.layout-meta.xml` (Haus: jedes Custom-Object hat eine).

### Änderungen an Bestandsobjekten
- **Demo-Device-Layout:** neue Related List `Demo_Reservation__c.Reservation_Device__c` (Spalten: Start, End, Status, Customer, Colleague) — AC9. **Sortierung „nach Startdatum" ist nicht source-controllable** (kein Sort-Element im Layout-Metadata, Haus-Befund 432) → Org-Step.
  - **KORREKTUR (Developer-Agent, SCRUM-554, 23.12., gemessen):** Layout-Metadata trägt `sortField`/`sortOrder` pro Related List (official Layout-XSD, RelatedListItem-Sequence; Apex-Ref `Metadata.RelatedListItem`). Befund 432 betraf ListView-Metadaten, nicht Layouts — die Extrapolation war falsch. Fix ist source-implementiert (Commit 7d9f8b0: `sortField=Reservation_Start_Date__c`, `sortOrder=Asc`), Org-Readback bestätigt Persistenz. Details: docs/SCRUM-553-notizen.md, Abschnitt „SCRUM-554 Sortier-Fix AC9".
- **`Account-Account Layout`:** neue Related List `Demo_Reservation__c.Reservation_Customer__c` (Spalten: Device, Start, End, Status) — AC10. Die übrigen Account-Layouts (Marketing/Support/Sales) bleiben unberührt; Lightning-Record-Pages sind nicht im Repo → Org-Step.

## Komponenten (Dateien)
1. `objects/Demo_Reservation__c/**` — Objekt + 8 Feld-Dateien
2. `layouts/Demo_Reservation__c-Demo Reservation Layout.layout-meta.xml` (neu)
3. `triggers/DemoReservationGuard.trigger` + `classes/DemoReservationGuard.cls` (+meta)
4. `classes/LoanRecordGuard.cls` — **Erweiterung** von `handleBeforeInsert` (AC6), sonst unverändert
5. `classes/DemoReservationNoShowBatch.cls` (AC7), `classes/DemoReservationOverdueBatch.cls` (AC8), `classes/DemoReservationScheduler.cls` (global, startet beide Batches), `classes/DemoReservationNotifier.cls` (FeedItem + E-Mail)
6. `permissionsets/SCRUM553_Reservation.permissionset-meta.xml` (neu)
7. `permissionsets/SCRUM468_Read.permissionset-meta.xml` (Erweiterung, siehe FLS)
8. `layouts/Demo_Devic__c-Demo Device Layout.layout-meta.xml`, `layouts/Account-Account Layout.layout-meta.xml` (Related Lists)
9. `reportTypes/SCRUM553_Demo_Reservations.reportType-meta.xml` + `reports/Sales/SCRUM553_Reservierungen_Naechste_4_Wochen.report-meta.xml` (AC11)
10. Testklassen (Form scharf): `DemoReservationGuardTest` (AC1–4,6,13), `DemoReservationPickupTest` (AC5,8), `DemoReservationNoShowTest` (AC7), `DemoReservationOverdueTest` (AC8), `DemoReservationFlsTest` (runAs negativ/positiv)
11. `tests/e2e/SCRUM-553.spec.ts` (Tester; AC1/9/10/11 UI)

## Guard-Logik `DemoReservationGuard`

### before insert (AC1, AC2, AC3)
- Ein Device-Bulk-Query pro Save (`Id, Name, Status__c, Current_Customer__c`) — Haus `LoanRecordGuard`.
- Gerät fehlt → addError. `Status__c == 'Written_Off'` → addError (AC3, Meldungsmuster 468).
- Start/Bis fehlen oder Start > End → addError.
- **Konfliktprüfung** (Overlap-Semantik Datum: A überlappt B ⟺ A.Start <= B.End && B.Start <= A.End):
  - Query 1 — Reservierungen: `WHERE Reservation_Device__c IN :ids AND Reservation_Status__c = 'Reserved' AND Reservation_Start_Date__c <= :maxEnd AND Reservation_End_Date__c >= :minStart`
  - Query 2 — offene Loans: `WHERE Loan_Devic__c IN :ids AND Loan_Is_Open__c = TRUE AND Loan_Start_Datum__c <= :maxEnd AND (Loan_Due_Datum__c >= :minStart OR Loan_Due_Datum__c = NULL)`
  - addError-Text nennt Gerät, Gegenpartei (Kollegen- bzw. Kundenname) und **bis wann** (dd.mm.yyyy) — AC2 verlangt „sofort sichtbar, wer das Gerät hat und bis wann".
- Batch-lokale Doppelbelegung: batch-local Map Gerät→Zeitraum für neue Datensätze (Haus `openInBatch`).
- `Reservation_Colleague__c == null` → `UserInfo.getUserId()`.

### before update (AC4)
- Geändert: Daten (Verschieben) oder Status → `Cancelled` / `Picked_Up`:
  - erlaubt wenn Running User == `Reservation_Colleague__c` **oder** Marker-PS `SCRUM468_Writeoff` (Team-Lead-Diskriminator, gemessen zugewiesen an User + devops-agent). Sonst addError.
  - Verschieben: AC2-Konfliktprüfung für den **neuen** Zeitraum, eigener Datensatz ausgeschlossen.
- Erlaubte Transitionen: nur `Reserved → {Picked_Up, Cancelled}`; `Reserved → Released` ausschließlich über Batch-Flag (`DemoReservationGuard.batchContext`, package-visible, vom No-Show-Batch gesetzt — Haus-Muster „Engine-Space"); `Picked_Up`/`Cancelled`/`Released` sind terminal.

### after update (AC5 — Pickup)
- Transition `Reserved → Picked_Up`: Loan `Loan_Record__c` anlegen mit `{Device, Customer, Colleague = Reservation_Colleague__c, Start = Date.today(), Due = Reservation_End_Date__c}`, danach Reservierung mit `Reservation_Loan__c = loan.Id` updaten.
- **Reihenfolge ist kritisch:** das Reservierungs-Update muss vor dem Loan-Insert im selben Transaction laufen — dann sieht die AC6-Overlap-Query (Filter `Status = 'Reserved'`) den eigenen Reservierungsdatensatz bereits als `Picked_Up` und blockiert den aus der Reservierung entstehenden Loan nicht.
- Gerät → `Lent_Out` + `Current_*`-Felder schreibt der **bestehende** `LoanRecordGuard` (unverändert — AC12).
- Entscheidungsgrund Loan-Start: Abholtag (`Date.today()`), nicht Reservierungsstart — die leihe beginnt physikalisch mit der Abholung; Fälligkeit = Reservierungsende. Wirde die Reservierung nach Ende unterschritten (No-Show-Frist +2 Tage > Ende), ist der Loan sofort überfällig → AC8-Warnung greift.

## AC6 — Erweiterung `LoanRecordGuard`
- In `handleBeforeInsert` ergänzen: Overlap-Query gegen `Reserved`-Reservierungen desselben Geräts → addError mit Namen des reservierenden Kollegen + bis wann.
- Ein Bulk-Query pro Save (Haus-Pattern). Bestehende 468-Prüfungen bleiben unverändert.
- **AC12-Sicherheit:** Reservierungen sind neu — kein bestehender Loan-Insert kann diese Prüfung treffen; offene Bestands-Loans bleiben unverändert (kein Daten-, kein Verhaltenswechsel).
- Scope: nur before insert (Entstehungsmoment). Bearbeitung bestehender Loan-Daten ist bewusst nicht Teil (AC12-Schutz).

## AC7/AC8 — Batches, Scheduler, Notifier
- `DemoReservationNoShowBatch` (AC7): QueryLocator `Status = 'Reserved' AND Start <= TODAY - 2` (Interpretation: zwei volle Tage nach Beginn sind vergangen; Konstante `@TestVisible`). Setzt `Released` über das Batch-Flag. Benachrichtigt `Reservation_Colleague__c`.
- `DemoReservationOverdueBatch` (AC8): offene Loans (`Loan_Is_Open__c = TRUE`, `Loan_Due_Datum__c < TODAY`) deren Gerät eine `Reserved`-Reservierung mit Start in **[TODAY, TODAY + 2]** hat („startet in unter 48 h" bei Tagesgranularität und 04:30-Lauf; Konstante `@TestVisible`, PO-Vorschlag, justierbar). Benachrichtigt `Loan_Colleague__c` **und** `Reservation_Colleague__c`.
- `DemoReservationScheduler` (global Schedulable): `execute()` startet beide Batches. CRON `0 30 4 * * ?` (täglich 04:30 — 03:00/06:00 house-reserviert, 04:00 = SCRUM-550-Vorschlag).
- `DemoReservationNotifier`: FeedItem auf den Feed des Empfängers (in-app — Haus `OpportunityOverdueNotification`) + inline `Messaging.SingleEmailMessage` (Haus `CampaignOverBudgetNotifier`, kein EmailTemplate), E-Mail-Limit-Check vor Versand (Haus 428/537), bulk-Empfängersammlung.
- **Org-Step:** `System.schedule('SCRUM-553 DemoReservationWatch', '0 30 4 * * ?', new DemoReservationScheduler())` — Laufzeitobjekt, kein Deploy. Developer in Test-Org, DevOps bei Prod-Release. Ohne diesen Schritt läuft der Code deployed, aber nie (Haus 550).

## Permission Set / FLS
- **`SCRUM553_Reservation` (neu)** — Zielgruppe alle Vertriebler (dieselbe Audience wie `SCRUM468_Loan`; gemessen in Test-Org: Meerwais Osmani + devops-agent):
  - objectPermissions `Demo_Reservation__c`: create/read/edit TRUE, **delete FALSE** (Storno = Statuswechsel, PO-Kommentar).
  - fieldPermissions: alle 8 Felder readable TRUE; editable TRUE: Device, Customer, Start, End, Status; editable FALSE: Colleague (System-Default), Loan (System-write), Upcoming_4W (Formel).
  - Keine Einträge für `Demo_Devic__c`/Account (Device-Read kommt aus `SCRUM468_Loan`/`SCRUM468_Read`, Audience-Überlappung).
- **`SCRUM468_Read` (Erweiterung):** objectPermissions `Demo_Reservation__c` read only; fieldPermissions alle Felder readable (AC2: jeder Kollege sieht, wer das Gerät hat und bis wann — „Read für alle internen Nutzer"). Bestehende Inhaber erhalten Zugriff automatisch — kein neuer Zuweisungsschritt.
- **`SCRUM468_Writeoff`: unverändert**, wiederverwendet als Team-Lead-Diskriminator (ADR-4).
- fls-gate: alle 8 Felder haben explizite Einträge (alle required=false → keine Exemption; Formel-Felder zählt der Gate mit — Haus `SCRUM468_Loan` grantet Formel-Felder readable/editable=false).
- **Zuweisung ist Org-Step** (Deploy ≠ Assign, Haus SCRUM-382/386/388/390/394/398): Test-Org → developer, Prod → devops bei Release; Read-back nach Zuweisung (PermissionSetAssignment + ein Feld über echte Session).

## Sharing-Modell
- OWD `ReadWrite` auf `Demo_Reservation__c` (wie `Demo_Devic__c`/`Loan_Record__c`) → alle internen Nutzer sehen alle Reservierungen (AC2-Sichtbarkeit).
- Keine Sharing Rules, keine Role-Hierarchy-Änderung, keine OWD-Änderung an Bestandsobjekten.
- AC4 (wer darf verschieben/stornieren) wird **im Guard** erzwungen, nicht im Sharing-Modell — FLS ist feldbasiert und bildet Per-Record-Beschränkungen nicht ab (PO-Kommentar).

## Governor Limits
- Guard: max. 4 SOQL pro Save (Devices, Reservierungen, Loans, Namen) — bulk, kein SOQL in Loops.
- Batches: QueryLocator, Chunking; Notifier sammelt Empfänger, E-Mail-Limit-Check.
- Trigger nur auf dem neuen Custom-Object + Erweiterung eines bestehenden Guards — keine Standard-Object-Trigger.

## Architektur-Entscheidungen (ADR)
1. **Apex, kein Flow.** Konflikt-Engine (Overlap über zwei Objekten + batch-local), geplante Jobs, Guard-integrierter Pickup-Flow = nicht-triviale Branching-Logik + Bulkverarbeitung → Apex (Haus-Default; 468-Präzedenz komplett Apex). Keine Flow-apiVersion zu spezifizieren.
2. **Eigenes Objekt mit Lookups, kein Master-Detail.** Reservierungshistorie muss das Gerät überleben (wie bei Loans); OWD ReadWrite; AutoNumber-Haus.
3. **Konfliktdauer semantics:** Overlap ⟺ A.Start <= B.End && B.Start <= A.End (Tagesgranularität); „belegt" = Status `Reserved` bzw. offener Loan.
4. **Team-Lead-Diskriminator: Wiederverwendung `SCRUM468_Writeoff`** (Marker-PS ohne Rechte, Haus `DemoDevicWriteoffGuard`). Gemessene Zuweisung existiert (User + devops-agent) → AC4 in Test-Org testbar ohne neuen Zuweisungs-Step. PO-Kommentar: „gleiches Muster prüfen statt neu erfinden". Guard-Konstante bleibt austauschbar, falls die PO später einen aktionsspezifischen Marker will.
5. **Pickup = Statuswechsel auf `Picked_Up`** (kein LWC/Quick Action — 468 hat keins; House hat für dieses Objekt keine UI-Ebene). Loan-Auto-Erzeugung im afterUpdate, Reihenfolge gegen Selbst-Blockierung (siehe oben).
6. **Notification-Kanäle:** FeedItem (in-app, Haus `OpportunityOverdueNotification`) + inline E-Mail (Haus `CampaignOverBudgetNotifier`). PO-Annahme „in-app + E-Mail" ist damit erfüllt — „in-app" = Chatter-Feed-Post, kein Custom-Notification-Type (keine Haus-Präzedenz, siehe Offene Punkte).
7. **Scheduling:** ein Scheduler, zwei Batches, täglich 04:30; `System.schedule` = Org-Step.
8. **AC11 = Report** (nicht ListView): „pro Gerät aufgeschlüsselt" + Einkaufsentscheidung braucht Gruppierung/Zählung; Formula-Checkbox-Filter ist das Haus-Muster (`Overdue_Today__c`); scope `org` (PO will alle Reservierungen) ist source-persistiert; Report-Level-Sharing („all users") = Org-Step.
9. **No-Show-Schwelle:** Freigabe bei `Start <= TODAY - 2` (zwei volle Tage nach Beginn); Konstante justierbar.
10. **AC8-Fenster:** nächste `Reserved`-Reservierung mit Start ∈ [TODAY, TODAY+2]; Konstante justierbar (48 h = PO-Vorschlag).

## ⚠️ Befunde (Repo-/Org-Analyse)
- **Test-Org hat 0 `Demo_Devic__c`- und 0 `Loan_Record__c`-Datensätze** (gemessen 23.12.) — Tests müssen eigene Fixtures anlegen; jede „0 Datensätze"-Beobachtung ist unbelegter Zustand, kein Beweis (Handoff-Regel).
- **Related-List-Sortierung (AC9) und Lightning-Placement (AC9/AC10) sind nicht source-controllable** → Org-Steps; Repo deckt Classic ab.
- **Scheduled Job ist ein Laufzeitobjekt** → Org-Step `System.schedule`, sonst“deployed aber nie" (Haus 550).
- **`LoanRecordGuard`-Erweiterung berührt 468-Code** → 468-Tests müssen grün bleiben (technisches AC T13).
- **Prod-Zuweisung von `SCRUM553_Reservation` + `SCRUM468_Writeoff`-Präsenz bei Team Leads** = Release-Org-Step (devops); Test-Org-Zuweisung = Developer-Step.

## Org-Steps (nicht source-controllable)
| Schritt | Wann | Wer | Read-back |
|---|---|---|---|
| `System.schedule` 04:30 | Test-Org nach Deploy | developer | `System.schedule` akzeptiert + `AsyncApexJob` nach erstem Lauf |
| `SCRUM553_Reservation` zuweisen | Test-Org | developer | `PermissionSetAssignment` + Feldeinlesung über echte Session |
| Related-List-Sortierung (AC9) | Test-Org UI | developer/tester | UI-Check — **erledigt via Source-Fix SCRUM-554** (`sortField`/`sortOrder` im Layout, Commit 7d9f8b0; Org-Retrieve-Readback zeigt Persistenz; UI-Monotonie = Tester-E2E) |
| `System.schedule` 04:30 | Prod-Release | devops | wie oben |
| `SCRUM553_Reservation` zuweisen | Prod | devops bei Release | wie oben |
| Lightning-Record-Page-Placement (AC9/AC10) | Org | devops (Prod) / tester verifiziert | UI |
| Report-Sharing „all users" | Org | devops | Report-Settings |

## Technische Akzeptanzkriterien (für Tester)
- **T1** Reservierung auf Available-Gerät ohne Konflikt → gespeichert, sichtbar auf Gerät + Kunde (Related Lists).
- **T2** überlappende Reservierung → addError mit Kollegenname + bis wann.
- **T3** überlappender offener Loan → addError mit Kundenname + bis wann.
- **T4** `Written_Off`-Gerät → addError.
- **T5** Stornieren/Verschieben durch fremden Nutzer (ohne Marker) → addError; durch reservierenden Kollegen → OK; durch Marker-Inhaber → OK.
- **T6** Verschieben → AC2-erneute Prüfung für neuen Zeitraum.
- **T7** `Picked_Up` → Loan auto-erzeugt (Gerät, Kunde, Kollege, Start=heute, Due=Ende), `Reservation_Loan__c` gesetzt, Gerät `Lent_Out`.
- **T8** Loan-Insert überlappend eine `Reserved`-Reservierung → addError (AC6); Loan aus Pickup wird **nicht** blockiert (Reihenfolge).
- **T9** No-Show (`Start <= TODAY-2`, noch `Reserved`) → `Released` + Benachrichtigung an Kollegen.
- **T10** überfälliger Loan + Reservierung startet <= TODAY+2 → Benachrichtigung an beide Kollegen.
- **T11** Geräte-Layout: Reservierungen sichtbar (Sortierung = Org-Step, UI verifizieren); Account-Layout: geplante Geräte sichtbar.
- **T12** Report: nächste 4 Wochen, nach Gerät groupiert, scope org.
- **T13** Regression: 468-Loan-Tests grün nach `LoanRecordGuard`-Erweiterung.
- **T14** FLS negativ: Nutzer ohne PS kann nicht editieren/anlegen (runAs); Read-only-Nutzer sieht Felder.
- Fixturen-Hinweis: Test-Org hat 0 Device-/Loan-Datensätze — Fixtures anlegen, „0" ist kein Nachweis.

## Offene Punkte (blockieren die Implementierung NICHT)
- [ ] „In-app"-Kanal: Design nimmt Haus-Präzedenz FeedItem (Chatter-Post) + E-Mail. Falls der User echte Custom Notifications (Notification Type) will, ist das ein Follow-up → @po-agent
- [ ] Schwellen (48-h-Fenster, 2-Tage-No-Show) als `@TestVisible`-Konstanten, PO-justierbar → @po-agent
- [ ] Account-Layout-Wahl: `Account-Account Layout` ist das gepflegte Haus-Layout; falls die Org ein anderes Account-Layout nutzt, Related List dort nachziehen → @tester-agent verifiziert in Test-Org

---
*Design: Architect-Agent, 23.12.2026. Build-out: developer-agent auf Branch `feature/SCRUM-553-demo-reservation`.*</parameter>
</function >