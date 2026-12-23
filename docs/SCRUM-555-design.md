# SCRUM-555 — Referenzkunden für Vertriebsgespräche: Design (Architect)

Stand: 2026-12-23. Repo-Survey: `origin/master` @ `ea35171` (fetch 2026-12-23, Worktree `wt-555`).
Org-Messungen: Test-Org via `sf` (CLI, target-org Test-Org), 2026-12-23.
Authoritative Build-Spec dieses Dokuments — der Jira-Kommentar ist nur Zustellung.

## Ziel

Vertriebsmitarbeiter finden auf der Opportunity Referenzkunden mit gültiger Zustimmung
(gleiche Branche zuerst), fordern sie an, der Kontoinhaber entscheidet, und der Zyklus
(Ablauf, Widerruf, Quartalslimit, Beschwerdesperre, Eskalation, Protokoll, Auswertung)
läuft automatisiert.

## Komponenten (Dateien)

| # | Artefakt | Pfad |
|---|----------|------|
| 1 | Account-Felder (13) | `force-app/main/default/objects/Account/fields/*.field-meta.xml` |
| 2 | Neues Objekt `Referenzanfrage__c` (+12 Felder) | `force-app/main/default/objects/Referenzanfrage__c/` |
| 3 | Trigger | `force-app/main/default/triggers/AccountReferenzTrigger.trigger`, `ReferenzanfrageTrigger.trigger` |
| 4 | Service/Handler | `classes/ReferenzanfrageService.cls` (public **without** sharing, Haus 449/505), `classes/ReferenzanfrageHandler.cls` |
| 5 | Notify (Queueable) | `classes/ReferenzanfrageNotify.cls` (Haus `DiscountApprovalNotification`) |
| 6 | Batches + Scheduler | `classes/ReferenzEscalationBatch.cls`, `ReferenzEscalationScheduler.cls`, `ReferenzErneuerungBatch.cls`, `ReferenzErneuerungScheduler.cls` |
| 7 | LWC + Controller | `lwc/referenzKundenPanel/`, `classes/ReferenzAnfrageController.cls` (public without sharing, statische @AuraEnabled, Haus `CustomerTransferController`) |
| 8 | Permission Sets (4) | `permissionsets/SCRUM555_Referenz_Read`, `SCRUM555_Referenz_Set`, `SCRUM555_Teamleitung`, `SCRUM555_System` |
| 9 | Layouts (4 Account-Layouts) | `layouts/Account-Account Layout.layout-meta.xml`, `Account-Account %28Sales%29`, `%28Support%29`, `%28Marketing%29` — Präzedenz SCRUM-471 (Feld in ALLEN vier); Layout-Delta-Regel Haus 468/469: Branch-Datei = master + NUR dieses Ticket |
| 10 | List Views | `objects/Referenzanfrage__c/listViews/Meine_Referenzanfragen`, `Offene_Referenzanfragen` |
| 11 | Report-Typ + 2 Reports | `reportTypes/SCRUM555_Referenznutzung.reportType-meta.xml` (Shape Haus SCRUM483/550), `reports/Sales/SCRUM555_Referenznutzung_Quartal.report-meta.xml`, `reports/Sales/SCRUM555_Nie_angefragte_Referenzkunden.report-meta.xml` |
| 12 | Tests | `classes/ReferenzanfrageTest.cls`, `classes/SCRUM555FlsTest.cls`, `tests/e2e/SCRUM-555-referenzanfrage.spec.ts` |

Kein Flow (ADR-1). apiVersion 67.0 (Haus, gemessen an `DiscountApprovalService.cls-meta.xml`).

## Datenmodell

### Account — 13 neue Felder (keine Kollision; grep „Referenz" in `objects/Account/fields/` = 0 Treffer)

| Feld | Typ | Pflege |
|------|-----|--------|
| `Ist_Referenzkunde__c` | Checkbox (default false) | Owner/Set |
| `Referenzart__c` | Picklist: `Telefon` / `Besuch` / `Nur_Nennung` (Labels: Telefonat / Vor-Ort-Besuch / Nur namentliche Nennung) | Owner/Set |
| `Ansprechpartner_Name__c` | Text(120) — **PII** | Owner/Set |
| `Ansprechpartner_Telefon__c` | Text(40) — **PII** | Owner/Set |
| `Ansprechpartner_Email__c` | Email — **PII** | Owner/Set |
| `Zustimmung_Gueltig_Bis__c` | Date — Trigger-Default: heute+365 bei Erstmarkierung (AC1); Owner erneuert | Owner/Set + System |
| `Widerruf_Am__c` | Date — Owner setzt; blockiert sofort neue Anfragen (AC3) | Owner/Set |
| `Letzte_Referenznutzung_Am__c` | Date | System |
| `Letzte_Referenznutzung_Opportunity__c` | Lookup(Opportunity) | System |
| `Referenz_Nutzungsschluessel__c` | Text(7), Format `YYYY-Qn` (lazy Quartals-Schlüssel) | System |
| `Referenz_Nutzungen_Quartal__c` | Number(2,0), default 0 — Zähler (AC7) | System |
| `Zustimmung_Erneuerung_Notify_Am__c` | Date — Einmal-je-Ablauf-Merkmal (Haus 550 Notify-Pattern) | System |
| `Noch_nicht_angefragt__c` | Checkbox (default true) — System: false ab erster Anfrage (Basis Report „nie angefragt") | System |

### `Referenzanfrage__c` (Label „Referenzanfrage", OWD **Private** — Haus-Geschäftsobjekt-Pattern)

| Feld | Typ |
|------|-----|
| `Account__c` | Lookup(Account), **required** (FLS-exempt, Haus 505a) |
| `Opportunity__c` | Lookup(Opportunity), **required** (FLS-exempt) |
| `Status__c` | Picklist: `Offen` (default) / `Zugesagt` / `Abgelehnt` (Haus-Shape 509 `Status__c`) |
| `Entscheidung_Begruendung__c` | TextArea(320) — Pflicht bei Ablehnung (Trigger-Guard, ADR-7) |
| `Decision_By__c` | Lookup(User) — System im Owner-Kontext (Haus-Name 509) |
| `Decision_Date__c` | DateTime — System |
| `Gespraech_Stattgefunden__c` | Checkbox |
| `Gespraech_Datum__c` | Date |
| `Gespraech_Ergebnis__c` | Picklist: `Positiv` / `Neutral` / `Negativ` |
| `Gespraech_Notiz__c` | TextArea(320) |
| `Eskaliert_Am__c` | DateTime — nur Escalation-Batch (Einmal-Gate) |

Zeitstempel der Anfrage = `CreatedDate` (Haus 509). Eskalationsfrist: 3 Werktage ab CreatedDate.

## Architektur-Entscheidungen (ADR)

1. **Apex statt Flow.** Haus-Regel + Befund: Flows haben in diesem Repo wiederholt
   Deploy-/Schema-Probleme verursacht (SCRUM-509 §ADR dokumentiert das erneut). Die Logik
   hier ist verzweigt (6 Guards, Rollen-Gates, Quartalsarithmetik, Eskalation) → Apex.
   Declarative Teile bleiben XML: Felder, PS, List Views, Report-Typ, Reports, Layouts.
2. **Eigenes Objekt `Referenzanfrage__c`.** Anfrage braucht Lebenszyklus als Datensatz
   (Entscheidung, Begründung, Protokoll, Eskalations-State) — Haus-Präzedenz
   `Discount_Request__c` / `Discount_Approval_Entry__c` (509). Nur-Felder am Account
   können weder Historie noch Sharing noch Reports tragen.
3. **Teamleitung = `DiscountApprovalManager__c`-Mapping (Rep__c → Manager__c).**
   Gemessen 2026-12-23: alle 11 User haben `UserRole.Name = null` (Rollen-Hierarchie
   nicht zur Ableitung nutzbar — in 445 und 509 bereits jeweils gemessen).
   `User.ManagerId` nur bei 4/11 Users belegt. Das Mapping-Objekt existiert, wird über
   das bestehende PS `SCRUM445_DirectManager_Map` gepflegt und 509 wurde für denselben
   Zweck schon wiederverwendet → Reuse, kein neues Objekt.
   Auflösung: (1) Mapping für `Account.OwnerId`; (2) Fallback `Owner.ManagerId`;
   (3) beides leer → Benachrichtigung an den anfragenden Rep mit Hinweis
   „keine Teamleitung gemappt" (kein stiller Skip, O-4).
4. **„Dringend" = offener High-Priority-Case: `Priority='High' AND IsClosed=false` am Account.**
   Gemessen: Der Org hat KEINEN Beschwerde-Typ (Case.Type = Mechanical/Electrical/
   Electronic/Structural/Other; Priority = High/Medium/Low; Status = New/Working/
   Escalated/Closed). Priority=High ist das vorhandene Dringlichkeits-Signal (SCRUM-398/420
   bauen darauf) und das Prädikat deckt sich exakt mit dem bestehenden systemgepflegten
   Rollup `Case.Offene_High_Cases_Kunde__c` (SCRUM-420: „Status ungleich Closed,
   Priority=High"). Der Guard im Service fragt direkt per SOQL (`Priority='High'`,
   `IsClosed=false`, `AccountId IN :ids`) — keine Abhängigkeit vom Rollup-Timing.
   PO-Delegation „Definition dringend anhand vorhandener Case-Felder" hiermit fulfilled.
5. **Sharing: KEINE OWD-Änderung, KEINE Sharing Rule für Account.** Die Referenzliste
   läuft über den `without sharing`-Controller (Begründung: Kunde willigt ein, indem er
   als Referenz markiert wird; exposing nur markierte Accounts). PII bleibt über FLS +
   Controller-Gate geschützt (ADR-6). Das Request-Objekt: Private + Apex-managed Sharing
   (Haus 509) + viewAll-PS für Teamleitung/Auswertung.
6. **PII-Zweischicht (FLS kann nicht pro Datensatz).** „Read nur nach freigegebener
   Anfrage" ist mit FLS nicht ausdrückbar (FLS ist pro User, statisch). Design:
   - **Record-Ebene:** Ansprechpartner-Felder nur im `SCRUM555_Referenz_Set`-PS
     (lesbar+editierbar), NICHT im Read-PS → für suchende Reps unsichtbar auf Layout/
     Seite (FLS read=false unterdrückt Render). Trigger-Guard: Edit nur Kontoinhaber
     (oder Teamleitung-PS-Inhaber).
   - **Deal-Ebene:** `getContactData(requestId)` im Controller — Gates:
     Request gehört aufrufendem User + `Status='Zugesagt'` + G5 (keine offene High
     Case) sonst **Warnung statt Daten** (AC8 „warnt vor Weitergabe"). Apex-SOQL
     erzwingt keine FLS — das Controller-Gate ist der Enforcement-Punkt (dokumentiert).
   - Residuum (O-2): Set-Inhaber sehen Ansprechpartner auf jeder Account-Seite.
7. **Quartalszähler = erfasste Gespräche (AC-wörtlich) + Pending-Duplikat-Guard.**
   AC7/AC11 und User-Formulierung nennen Gespräche → Zähler inkrementiert der Trigger
   bei `Gespraech_Stattgefunden__c` false→true (Quartals-Schlüssel aus
   `Gespraech_Datum__c`, lazy Reset bei Schlüssel-Wechsel — Haus-Pattern
   `CommissionConfigKeyHandler`/`RepQuarterlyTargetKeyTrigger` für Quartals-Keys).
   Guard G6 blockiert zusätzlich eine zweite OFFENE Anfrage je Account (Anti-Spam —
   Design-Entscheidung, kein AC; falls PO anfragen-basiertes Limit will:
   eine Zeile im Guard, O-5).
8. **Benachrichtigung = E-Mail** (`Messaging.SingleEmailMessage` inline, Haus 550 —
   kein EmailTemplate-Verzeichnis im Repo), Trigger-Pfad über Queueable (Haus 509/445
   `DiscountApprovalNotification`), Batch-Pfad inline. Einmaligkeit je Kandidat über
   System-Merkmale (`Eskaliert_Am__c`, `Zustimmung_Erneuerung_Notify_Am__c`, Haus 550).
9. **Werktage = Mo–Fr** (`workingDaysSince`-Shape aus `DiscountApprovalService`,
   509 O-3: keine Feiertagstabelle). Die Methode ist in 509 auf master — der Developer
   kopiert die 6-Zeilen-Helfer-Funktion in den eigenen Service statt Cross-Ticket-Import
   (Entkopplung; Copy-Quelle benennen). Optional Feiertag__c-Erweiterung = O-1.

## Mechanik / Lebenszyklus

### `AccountReferenzTrigger` (Account: before insert, before update)
- Erstmarkierung: `Ist_Referenzkunde__c` false→true UND `Zustimmung_Gueltig_Bis__c` leer
  → `Trigger.new`-Feld = heute+365 (AC1-Default; kein Extr-DML).
- Guard: Änderung eines Referenz-Felds durch Nicht-Owner und Nicht-TL-PS-Inhaber
  → `addError` („nur Kontoinhaber/Vertriebsleitung"). PS-Mitgliedschaft-Check:
  eine gecachte `PermissionSetAssignment`-SOQL (`DeveloperName='SCRUM555_Teamleitung'`).
- System-Felder (Nutzungsschluessel, Nutzungen, Letzte_*, Erneuerung_Notify,
  Noch_nicht_angefragt): User-Edit → `addError` „systemgepflegt"
  (Explizite Anker-Liste, Haus 449 `userEditedRecord()`).
- Erneuerung: `Zustimmung_Gueltig_Bis__c` geändert auf Wert ≥ heute →
  `Zustimmung_Erneuerung_Notify_Am__c = null` in `Trigger.new` (kein Extr-DML).

### `ReferenzanfrageTrigger` (Referenzanfrage__c: before insert, after insert, after update)
- **before insert:** Service-Guards G1–G6 (siehe Service) via `addError`;
  `Status__c`-Default aus Metadaten; OwnerId = ausführender User (Standard).
- **after insert:** (a) Share-Zeile `Referenzanfrage__Share` (Read) für
  `Account.OwnerId` — Probe-Punkt (ADR-5); (b) Account-Update
  `Noch_nicht_angefragt__c = false` (DML Account; Account-Trigger ist before-only →
  keine Rekursion; agierender User = Rep → Set-PS braucht E auf das Feld);
  (c) `ReferenzanfrageNotify` Queueable enqueue (1 pro Kontext) → Mail an
  Kontoinhaber (Entscheidungsbedarf + 3-Werktage-Frist).
- **after update:**
  - **Entscheidung:** `Status__c` Offen→Zugesagt/Abgelehnt: Akteur muss
    `Account.OwnerId` sein (sonst addError); bei Abgelehnt ohne Begründung → addError;
    `Decision_By__c`/`Decision_Date__c` in `Trigger.new` setzen. Einziger Enforcement-
    Punkt für UI-Edit UND Service-`decide()` (beide Pfade laufen durch den Trigger).
  - **Protokoll:** `Gespraech_Stattgefunden__c` false→true: Akteur muss Request-Owner
    sein UND Status=Zugesagt (sonst addError); Account-DML: Zähler-Inkrement
    (lazy Quartals-Reset), `Letzte_Referenznutzung_Am__c`/`..._Opportunity__c`.
    Zähler darf >2 werden (sichtbar als „übermäßig genutzt" im Report — AC11).

### `ReferenzanfrageService` (public without sharing)
- `createRequest(accountId, opportunityId)` — Guards:
  - **G1** `Ist_Referenzkunde__c = true`
  - **G2** `Zustimmung_Gueltig_Bis__c ≥ today` (AC2: abgelaufen → nicht anfragbar)
  - **G3** `Widerruf_Am__c = null` (AC3: sofortige Sperre, Query-Zeit-Guard)
  - **G4** Quartalszähler < 2 für aktuellen Schlüssel (AC7; Schlüssel-Mismatch → 0)
  - **G5** keine offene High Case am Account (AC8, ADR-4)
  - **G6** keine weitere Anfrage mit `Status='Offen'` je Account (ADR-7)
- `decide(requestId, approved, comment)` — setzt Status/Begründung, update → Trigger.
- TL-Auflösung (ADR-3) als Helper für Escalation-Batch.
- Bulkification: eine SOQL pro sObject-Typ je Kontext, Maps statt Loops, kein SOQL
  in Loops; Guards als Sammel-Prüfung über `Trigger.new`/Eingabeliste.

### Batches (Scheduler täglich, Haus-Zeitfenster; Kollisionsprüfung O-3)
- `ReferenzEscalationBatch` + Scheduler **04:00**: Kandidaten `Status='Offen'` UND
  `Eskaliert_Am__c = null` UND ≥3 Werktage seit CreatedDate (`workingDaysSince`-Shape)
  → Mail an TL (Auflösung ADR-3; Fallback-Pfad: Mail an Requester + Hinweis),
  `Eskaliert_Am__c = NOW()`, Share-Zeile an TL. Chunk 50 (Haus 550).
- `ReferenzErneuerungBatch` + Scheduler **04:30**: Accounts `Ist_Referenzkunde__c=true`
  UND `Zustimmung_Gueltig_Bis__c < today` UND `..._Notify_Am__c = null` → Mail an
  Owner („Kunde erneut fragen, Gültig-bis erneuern" — AC2), Merkmal setzen.
  Chunk 50. Reset bei Erneuerung über Account-Trigger.

### LWC `referenzKundenPanel` + `ReferenzAnfrageController`
Auf der Opportunity (Lightning-Seite = Org-Schritt; Classic-Nutzer: List Views):
- `getAvailableReferences(opportunityId)`: Kandidaten (`Ist_Referenzkunde__c=true`),
  Filter G2/G3/G4/G5 (eine Case-Aggregate-SOQL), Sortierung
  `Account.Industry == Opportunity.Account.Industry` absteigend, dann Name
  (AC4 „gleiche Branche zuerst"; Account.Industry gemessen befüllt, 10 Accounts).
  liefert: Name, Industry, Referenzart, Owner — **keine** Ansprechpartner-PII.
- `requestReference(opportunityId, accountId)` → `createRequest`; Fehler als
  lesbare Meldung zurück (G1–G6).
- `getMyRequests(opportunityId)`: eigene Anfragen + Status.
- `getContactData(requestId)`: Gates owner+Zugesagt+G5 → sonst
  `{allowed:false, warning:'Offene dringende Beschwerde — Kontaktdaten nicht weitergeben'}`
  (AC8-Warnung vor Weitergabe).

## Permission-Set-Design (nie Profile; jedes neue Feld explizit — fls-gate)

| PS | Zweck | Kern |
|----|-------|------|
| `SCRUM555_Referenz_Read` | Alle Vertriebsmitarbeiter | Referenzanfrage__c: allowCreate+allowRead; Felder Read: alle Request-Felder (Status, Begruendung, Decision_*, Gespraech_*, Eskaliert_Am). Account: Read auf `Ist_Referenzkunde__c`, `Referenzart__c`, `Zustimmung_Gueltig_Bis__c`, `Widerruf_Am__c`, `Letzte_Referenznutzung_Am__c`, `Letzte_Referenznutzung_Opportunity__c`, `Referenz_Nutzungsschluessel__c`, `Referenz_Nutzungen_Quartal__c`, `Noch_nicht_angefragt__c`. **Keine** Ansprechpartner-Felder. |
| `SCRUM555_Referenz_Set` | Kontoinhaber, Vertriebsleitung, anfragende Reps (Protokoll) | Account: Edit+Read auf alle 13 Felder inkl. Ansprechpartner×3. Referenzanfrage__c: allowCreate+allowEdit+allowRead; Edit auf `Status__c`, `Entscheidung_Begruendung__c`, `Decision_By__c`, `Decision_Date__c`, `Gespraech_*`×4. Rollen-Split über Trigger-Guards (FLS grob, Guard fein — Haus 509/449). |
| `SCRUM555_Teamleitung` | Teamleitung/Auswertung | Referenzanfrage__c: viewAllRecords + Read alle Felder; Account: Read wie Read-PS-Liste. |
| `SCRUM555_System` | Scheduler-User, CLI-Target-User, menschlicher Test-Account | Referenzanfrage__c: viewAll+modifyAllRecords, R/C/E; Edit auf `Eskaliert_Am__c`, `Decision_By__c`, `Decision_Date__c`, `Status__c`. Account: Edit auf `Zustimmung_Erneuerung_Notify_Am__c`, `Noch_nicht_angefragt__c`, `Letzte_Referenznutzung_*`, `Referenz_Nutzungsschluessel__c`, `Referenz_Nutzungen_Quartal__c`. (Haus 505/550: Mechanismus-Felder in JEDEM Kontext, der schreibt — Scheduler, Trigger-Kontext des agierenden Users, Batch-Runner.) |

- `Account__c`/`Opportunity__c` (required): **keine** fieldPermissions-Einträge —
  Plattform lehnt fieldPermissions auf required Feldern ab (gemessen, Haus 505a).
- **Zuweisung (Haus-Regel, sechs Mal verpasst):** alle 4 PS an `devops-agent@cline.de`
  UND Meerwais Osmani — in Test-Org durch den Developer (Wer deployt, weist zu),
  in Prod durch DevOps. Read-back verpflichtend: `PermissionSetAssignment`-Query +
  ein Feld über eine echte Session.

## Sharing-Zusammenfassung

- Account-OWD: **keine Änderung**, keine Sharing Rule (ADR-5).
- `Referenzanfrage__c`: Private; Share-Objekt `Referenzanfrage__Share`
  (Suffix-Regel Haus 509: `<Object>__Share`; vor erster Share-DML per describe
  verifizieren). Share-Inserts in ALLEN Schreibpfaden proben (Haus 505: DML läuft im
  FLS-Modus des agierenden Users; 509 war gemessen grün mit allOrNone=false):
  after-insert (Owner), Escalation-Batch (TL). Fallback falls ein Pfad blockt:
  Public Group + Sharing Rule als Org-Schritt — dann hier nachziehen, nicht still lassen.
- viewAll-PS deckt Teamleitung + Auswertung ab (Haus 509 §3).
- Negativtest verpflichtend (Haus 509 RB-Fix): zweiter, nicht beteiligter Rep sieht
  fremde Anfrage nicht — runAs-SOQL mit Sharing-Enforcement (FlsTest-Klasse ist
  NICHT without sharing).

## Reports / Auswertung (AC11)

- **Report-Typ** `SCRUM555_Referenznutzung.reportType-meta.xml`: baseObject
  `Referenzanfrage__c`, Shape Haus SCRUM483/550 (sections/columns mit `<table>`);
  Relation Opportunity mitnehmen (StageName/Amount). Spalten-Tokens VOR Commit über
  Analytics-API verifizieren (Haus-Regel „never guess a platform name";
  `/services/data/v62.0/analytics/reportTypes/...`).
- **Report 1** `SCRUM555_Referenznutzung_Quartal` (reports/Sales/): reportType o.g.,
  scope `organization`, Feldpfade-Shape Haus 550 (`Referenzanfrage__c$...`),
  Gruppierung `Account__c.Name` (groupingsDown FLAT, Haus-Befund 477),
  Filter `Gespraech_Datum__c` = aktuelles Quartal (relative Filter-Token vor Commit
  verifizieren). Beantwortet: „gewonnene Deals" (StageName-Spalte) + „übermäßig
  genutzt" (Gruppierung/Zähler je Account).
- **Report 2** `SCRUM555_Nie_angefragte_Referenzkunden` (reports/Sales/):
  reportType **`AccountList`** (gemessener Haus-Kommentar: „Account" ist KEIN
  gültiger reportType-Wert), Filter `Ist_Referenzkunde__c = true` UND
  `Noch_nicht_angefragt__c = true`; Spalten: Name, Industry, `Referenzart__c`,
  `Zustimmung_Gueltig_Bis__c` (nur gueltige AccountList-Spalten, Analytics-API).
- Report-Sichtbarkeit (wer darf öffnen) ist NICHT im Source — Org-Schritt
  (Haus-Befund 477). Ordner `Sales` existiert.

## Governor-Limits

- Trigger: Maps, eine SOQL pro sObject je Kontext, kein SOQL in Loops;
  G5 als eine Aggregate-SOQL über alle Kandidaten-Accounts.
- Escalation-Batch: Chunk 50 (Haus 550), eine Mapping-SOQL pro Chunk (Maps),
  E-Mail maximal je Anfrage lifetime (`Eskaliert_Am__c`-Gate); E-Mail-Limits bei
  >10k-Kandidaten in der Praxis kein Thema (Org-Größe: 10 Accounts, gemessen).
- Notify-Queueable: 1 Enqueue pro Trigger-Kontext (Haus 445 @testVisible-Zählermuster
  für Tests).
- LWC-Liste: Kandidaten-Query + 1 Case-Aggregate + In-Memory-Sortierung.

## Tests (PR-Gate, kein „live verifiziert")

- `ReferenzanfrageTest`: G1–G6 je positiv+negativ; Decide (nur Owner, Begründung
  Pflicht, Mail an Requester); Protokoll (Zähler-Inkrement, lazy Quartals-Reset,
  Letzte-Nutzung-Writeback, Guard Owner+Zugesagt); Eskalation (workingDaysSince-Unit
  + Batch-Verhalten + Einmaligkeit); Erneuerung (Ablauf blockiert Anfrage, Mail
  einmalig, Reset bei Erneuerung); `Noch_nicht_angefragt`-Schaltwinkel.
- `SCRUM555FlsTest` (Haus-Shape SCRUM382/403/509/550): runAs ohne PS →
  Ansprechpartner-Felder inaccessible; Read-PS → Discovery-Felder accessible;
  Sharing-Negativtest (zweiter Rep sieht fremde Anfrage nicht);
  System-Feld-User-Edit blockt (Anker-Liste).
- E2E `tests/e2e/SCRUM-555-referenzanfrage.spec.ts`: frontdoor-globalSetup
  (Haus-Auth-Regel, KEIN Login-Page-Pfad), AC-Fluss: Rep findet Referenz auf
  Opportunity (gleiche Branche zuerst) → Anfrage → Owner Zusage/Ablehnung mit
  Begründung → Rep protokolliert Gespräch. LWC-Platzierung = Org-Setup-Prämission
  (Tester vermerkt). Report-AC: Verifikation durch Tester via UI (Report-Sichtbarkeit
  Org-Schritt).
- Gate: `scripts/apex-gate.sh --base origin/master --tests ReferenzanfrageTest,SCRUM555FlsTest`
  (Haus-Memory: scoped green ≠ Gate — das Gate-Framework fahren).
- Mixed-DML-Hinweis (Haus 550): Deploy/validate erzwingt MIXED_DML NICHT — grüne
  Deploys können false greens sein; normaler Testlauf fängt es.

## Org-Setup-Schritte (Read-back in Developer-Handoff Test-Org + DevOps-Release Prod)

1. `System.schedule` für beide Batches (Evidenz: akzeptiert + `AsyncApexJob` nach
   erstem Fire; `CronTrigger` in Test-Org nicht querybar — Haus-Memory).
2. LWC `referenzKundenPanel` auf Opportunity-Lightning-Seite (App Builder) —
   Repo deckt nur Classic ab (Haus-Befund). Platzierung: bestehende
   `Opportunity_Record_Page`, danach **als Org-Default für Desktop aktivieren**
   (Test-Org erledigt: User-Klick 23.12., Panel rendert auf echtem Datensatz).
   Aktivierungs-Read-back = DOM-Probe (CLI/record-ui zeigt die Platzierung nicht):
   Test-Org = Tester in Runde 2; **Prod-Release = manueller DevOps-Schritt im
   Release-Fenster mit DOM-Probe-Read-back** (Architect-Agent, D1-Entscheidung
   23.12.2026 23:04, Konsequenz c).
3. PS-Zuweisung ×4 (Read/Set/Teamleitung/System) an devops-agent@cline.de +
   Meerwais Osmani; Read-back: PSA-Query + Feld-Read-back über echte Session.
4. Reports: Source-Deploy; Sichtbarkeit = Org-Schritt; Tokens vor Commit verifiziert.
5. Prod-Release: gleiche Schritte in Prod (DevOps); PS-Zuweisung an beide Accounts.

## ⚠️ Befund (Repo-/Org-Analyse)

- **Kein Beschwerde-Typ in Case** (gemessen) → „dringend" = offener High-Case (ADR-4);
  Prädikat = bestehendes SCRUM-420-Rollup-Prädikat.
- **Rollen-Hierarchie ungenutzbar** (11 User, UserRole alle null — gemessen;
  445/509 jeweils bestätigt) → ADR-3 Mapping-Reuse.
- **FLS nicht pro Datensatz ausdrückbar** → ADR-6 Zweischicht; Residuum O-2.
- **Lightning FlexiPages nicht im Repo** → LWC-Platzierung Org-Schritt; Classic-
  Layouts (4 Account-Layouts, 471-Präzedenz: alle vier) aus dem Repo;
  Delta-Regel 468/469.
- **Share-Suffix + Probe-Pflicht** (Haus 505/509) → ADR-5.
- **Report-Typen:** Custom-Object → `reportTypes/SCRUMnnn_*` (Haus 483/550);
  Account-Report → `AccountList` (gemessener Haus-Kommentar).
- Survey-Basis: `origin/master` @ `ea35171`, fetch 2026-12-23.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] O-1: Werktage Mo–Fr ohne Feiertagstabelle (Haus 509 O-3; `Feiertag__c` existiert
  — optionale Erweiterung, PO-Entscheidung).
- [ ] O-2: Ansprechpartner auf Account-Seite für Set-Inhaber sichtbar (FLS-Residuum) —
  Verschärfungsoption: Felder vom Layout nehmen (Org-Schritt). PO/User entscheidet.
- [ ] O-3: Scheduler-Zeit-Kollisionen (04:00/04:30) — Developer prüft bestehende
  Schedulers vor dem Anlegen (Haus 550).
- [ ] O-4: TL-Mapping-Datenpflege: `DiscountApprovalManager__c` je Kontoinhaber
  pflegen (Sales Ops via `SCRUM445_DirectManager_Map`); Fallback-Kette ADR-3.
- [ ] O-5: Zähler zählt erfasste Gespräche (AC-wörtlich); falls PO ein
  anfragen-basiertes Limit will → Guard G4 umstellen (eine Zeile).

## Handoff-Checkliste (mandatory pre-handoff)

- Datenmodell dokumentiert ✓ (13 Account-Felder, 12 Request-Felder)
- PS/FLS-Design dokumentiert ✓ (4 PS, Matrix oben, fls-gate-konform: jedes neue Feld
  in mindestens einem PS außer den zwei required Lookups)
- Sharing-Auswirkung dokumentiert ✓ (Account: keine; Request: Private+Shares+viewAll-PS)
- Governor-Limits dokumentiert ✓
- Flow-Entscheidung: kein Flow, ADR-1 ✓ (apiVersion n/a)
- Testspezifikation ✓ (Apex + FLS + E2E + Gate-Befehl)
- Org-Setup-Schritte mit Read-back ✓
