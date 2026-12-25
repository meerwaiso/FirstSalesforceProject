# SCRUM-564 — Product Recall: Design (Authoritative Build Spec)

Architect-Agent, 25.12.2026. Survey basis: `origin/master` @ `5aa13b7` (worktree fresh from origin).
Org checks run against Test-Org/Prod-Org via `sf` (commands named inline). Repo files are the
authoritative source for all names/XML — never copy identifiers out of Jira comments.

## Goal

Ein Geräteregister pro Kunde, ein Rückruf-Workflow mit Freigabe, fristgesteuerter Kundeninformation,
Geräte-Behandlung pro Gerät und ein unveränderlicher Audit-Trail — ersetz die Excel-Rückrufabwicklung.

## ADR-1 — Apex, kein Flow

Alle Kernlogik in Apex (Trigger/Handler/Service/Batch). Begründung: Verzweigungs-Komplexität
(Freigabe-Guards,
Scope-Änderungen, Wiedereröffnung, Umzug während Recall), Bulk-Verarbeitung (Geräte-Generation,
Deadline-Batch), Immutabilitäts-Guards, Scheduler. Hausregel: Flow nur für einfache deklarative
Fälle; Flows haben wiederholt Deploy-/Schema-Probleme verursacht. **Kein Flow in diesem Ticket.**
apiVersion: wie bestehende Klassen (`.cls-meta.xml` — vor Commit vom Developer gegen den
aktuellen Haus-Stand prüfen, zuletzt v62.0 in Meta-Files).

## ADR-2 (revidiert 2026-12-25) — Arbeitstage: Mo–Fr OHNE Feiertage aus `Feiertag__c`

User-Entscheidung (Antwort auf PO-Q3, 2026-12-25): „Working days are Monday to Friday without
these holidays" — die im System gepflegten Feiertage aus `Feiertag__c` (Feld `Datum__c`) sind
auszuschließen. Damit ist der frühere Default (rein Mo–Fr nach Haus-Pattern `CaseReminderService`)
SUPERSEDED.

Umsetzung in `RecallDeadlineService`:
- `isWorkingDay(Date d)` prüft zusätzlich: `d` nicht in der Feiertags-Menge.
- Die Feiertags-Menge wird EINMAL pro Lauf per SOQL aus `Feiertag__c.Datum__c` geladen
  (Tabelle ist klein; kein SOQL pro Zeile — Governor-Limit).
- Leere Tabelle = reine Mo–Fr-Regel (degradiert korrekt, kein Fehler).
- **Datenlücke (gemessen 2026-12-25): `Feiertag__c` ist in Test-Org UND Prod-Org LEER (0 records).**
  Der Mechanismus greift erst, wenn die Feiertage tatsächlich gepflegt werden. Wer pflegt sie
  (User/PO) und für welches Bundesland (Niedersachsen? bundesweit?) ist eine offene
  Daten-Entscheidung — Code-seitig ist die Logik davon unabhängig.

Fristlogik: `RecallDeadlineService` behält den eigenen Helper nach demselben Muster (nicht die
fremden Klassen verdrahten — Test-Org-fremde Abhängigkeiten bleiben).

## ADR-3 — Rollen-Diskriminator = Permission-Set-Mitgliedschaft (SCRUM-467-Befund)

Die Org hat keine rollenspezifischen Profile und keine zugewiesenen Rollen (gemessen
SCRUM-467). „Head of Quality" und „Service-Kollege vs. Account-Manager" werden **über PS-Mitgliedschaft**
identifiziert (Query `PermissionSetAssignment` im Apex-Guard), nicht über ein benanntes User-Feld.
Q2-Default des PO. Antwortet der User „benannter User", ist das eine Config-Zeile, kein Model-Wechsel.

## ADR-4 — OWD ReadWrite für die Register-Objekte (Abweichung, vom Architect bestätigt 2026-12-25)

Der ursprünglich geplante OWD **Public Read Only** blockiert die Cross-Owner-Writes, die der
Workflow braucht: Head of Quality genehmigt einen QM-Recall (fremder Owner), Service/Batch
ändert fremde RCU/ADP-Zeilen (Kontakt → Informed, Resolution → Finished), der
Danger-Flag-Recompute schreibt den Account. Unter Read-OWD scheitern alle drei mit
`INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY`. `modifyAllRecords` ist kein Weg —
Salesforce verlangt dafür Delete-CRUD auf dem Objekt, was dem Audit-Design („Einträge
werden nie gelöscht") widerspricht.

**Entschieden:** OWD **ReadWrite** für `Recall__c` und `Delivered_Device__c`;
`Recall_Customer__c`, `Affected_Device__c` und `Device_Customer_History__c` erben den Wert
via `ControlledByParent`. Die Objekt-Edit-Rechte bleiben über die Permission Sets gesteuert
(nur QM_Manage/QM_Head/Recall_System haben Recall-Edit-CRUD; Sales/Service nur Read auf
Recall), und die Apex-Guards erzwingen, wer was tun darf. Haus-Präzedenz: dieselbe
Entscheidung für SCRUM-561/Goodwill_Geste__c. Bestätigt von @architect-agent am
2026-12-25 im Review zu PR #306. Die beiden Entry-Objekte bleiben **Private**
(personengeladene Kontaktdaten) — QM-Head-PS behält View All auf beide.

## Datenmodell (7 neue Objekte)

Naming: englische API-Namen wie `Demo_Devic__c`/`Loan_Record__c` (Haus), Labels deutsch.
AutoNumber-Formate wie `DEV-{0000}` (Demo_Devic__c-Pattern).
OWD: ~~Public Read Only~~ **ReadWrite** für `Recall__c`/`Delivered_Device__c` (ADR-4,
Architect-bestäätigt 2026-12-25; der User-Text „Everybody in sales and
service may see recalls and the delivered devices"); **Private** für die beiden Entry-Objekte
(Kontaktdaten personengeladen → sensitive, PO-Klassifizierung). QM-Head-PS bekommt View All auf
beide Entry-Objekte (Audit-Sicht für Management/Behörden). Kein Account-/Case-Sharing-Change.

### 1. `Delivered_Device__c` (Delivered Device, Label „Ausgeliefertes Gerät") — AutoNumber `DLV-{0000}`

| Feld | Typ | Pflicht | Notes |
|---|---|---|---|
| Serial_Number__c | Text(80), **unique=true**, required | ja | Plattforms-Uncity wie `Demo_Devic__c.Serial_Number__c` (SCRUM-468, verifiziert: `<unique>true</unique>`); Guard-Meldung nennt das haltende Gerät (DemoDevicGuard-Pattern) |
| Product__c | Lookup(Product2) | ja | Test-Org hat 26 Product2-Sätze (gemessen 25.12. via `sf data query`); Recall-Scope filtert darüber |
| Delivery_Date__c | Date | ja | |
| Customer__c | Lookup(Account) | ja | „bei welchem Kunden es steht"; Änderung ⇒ History-Zeile + ggf. Mid-Recall-Move-Logik |

### 2. `Device_Customer_History__c` — AutoNumber `DCH-{0000}`

| Feld | Typ | Notes |
|---|---|---|
| Device__c | Master-Detail(Delivered_Device__c) | |
| Former_Customer__c | Lookup(Account) | |
| New_Customer__c | Lookup(Account) | |
| Change_Date__c | Date | System setzt `Date.today()` |

Zeilen = Kundenwechsel (AC2: Anzahl Zeilen = Anzahl Wechsel). Nur per Trigger auf
`Customer__c`-Änderung geschrieben. **Immutabel** (kein Update/Delete durch irgendwen).

### 3. `Recall__c` (Recall) — AutoNumber `RCL-{0000}`

| Feld | Typ | Notes |
|---|---|---|
| Product__c | Lookup(Product2), required | |
| Serial_From__c / Serial_To__c | Text(80) | inclusive Range; genau EIN Scope-Modus pro Recall |
| Delivery_From__c / Delivery_To__c | Date | alternativer Modus (Lieferzeitraum) |
| Problem_Description__c | LongTextArea(32768), required | |
| Severity__c | Picklist, required, default `Standard` | Werte: `Gefahr_fuer_Personen`, `Standard` (Q4-Default: zwei Stufen) |
| Status__c | Picklist, default `Prepared` | `Prepared`, `Pending_Approval`, `Approved`, `Closed` |
| Started_At__c | DateTime | System bei Approval |
| Approved_By__c / Approved_At__c | Lookup(User) / DateTime | System |
| Early_Close_Reason__c | LongTextArea | Pflicht bei Early Close mit offenen Kunden (Guard) |

Scope-Modus-Derivation: Serial-Felder gefüllt ⇒ Range, sonst Datumsfenster; genau einer muss
belegt sein (Validierungsregel oder Apex-Guard beim Speichern in `Prepared`).

Rollup-Summary-Felder (AC13-Overview-Daten): `Affected_Customer_Count__c` (COUNT RCU),
`Affected_Device_Count__c` (COUNT ADP), `Informed_Customer_Count__c` (COUNT RCU, Filter
Status ≠ `Not_Informed`), `Finished_Customer_Count__c` (COUNT RCU Status = `Finished`).

Statusmaschine: `Prepared` →(QM: „Zur Freigabe einreichen") `Pending_Approval` →(Head:approve)
`Approved` (= Start, Generation) | (Head:reject) zurück `Prepared`. `Approved` →(alle Kunden
`Finished`) `Closed` | (Head, nur mit Grund) `Closed` early — offene Kunden bleiben sichtbar
(Recall_Customer-Reihen werden nie gelöscht). **Delete: niemand** (Trigger-Guard + kein Delete-CRUD).

### 4. `Recall_Customer__c` (Affected Customer) — AutoNumber `RCU-{0000}`

Genau eine Zeile pro (Recall, Account) — AC5. Uniqueness per Trigger-Guard beim Insert
(Plattform kann keine Composite-Unique; Bulk-fähig: eine Query über die Touch-Recalls).

| Feld | Typ | Notes |
|---|---|---|
| Recall__c | Master-Detail(Recall__c) | |
| Account__c | Lookup(Account), required | |
| Status__c | Picklist, default `Not_Informed` | `Not_Informed`, `Informed`, `Finished` |
| Informed_At__c / Informed_By__c | DateTime / Lookup(User) | System aus bestätigtem Contact |
| Deadline_At__c | DateTime | System: Started_At + 2 bzw. 10 Werktage |
| Reminder_Sent_At__c | DateTime | „Nie zweimal" — einmal gesetzt, nie wieder |
| Escalation_Sent_At__c | DateTime | Eskalation an Manager+Head einmalig |
| Device_Total__c / Device_Open__c | Number(3,0) | System-Integers für Finished-Logik |
| Finished_At__c | DateTime | |

Reopen (AC10): neues affected Device für `Finished`-Kunde ⇒ Status zurück `Not_Informed`,
neue Deadline ab Scope-Änderung, Flags zurückgesetzt (neuer Fristlauf für neuen Scope).

### 5. `Recall_Contact__c` (Contact Entry) — AutoNumber `RCT-{0000}` — **IMMUTABEL**

| Feld | Typ | Notes |
|---|---|---|
| Recall_Customer__c | Master-Detail(Recall_Customer__c) | |
| Channel__c | Picklist, required | `Telefon`, `Email`, `Besuch`, `Brief`, `Sonstiges` |
| Person_Confirmed__c | Checkbox, required, default false | AC6: nur echte Personenbestätigung macht „informed"; Answering machine = false |
| Statement__c | LongTextArea | Kundenäußerung (sensitive Personendaten) |
| Supersedes__c | Self-Lookup | Korrektur referenziert Original (AC14) |
| Correction_Reason__c | Text(255) | Pflicht wenn Supersedes gefüllt (Guard) |

„Wann" = Standard `CreatedDate`. Trigger-Guard: **jedes** Update (Vergleich aller Felder old/new)
und **jedes** Delete ⇒ Exception. Insert mit `Person_Confirmed__c=true` ⇒ Parent-RCU
Status=`Informed`, Informed_At/By/Channel-Quelle gesetzt (bulkified).

### 6. `Affected_Device__c` (Affected Device) — AutoNumber `ADP-{0000}`

Snapshot der affected (Device, Kunde)-Paare bei Start + Scope-Änderung; AC5 „alle affected
Devices" je Kunde gruppierbar über `Account__c`-Snapshot. Uniqueness (Recall, Device) per Guard.

| Feld | Typ | Notes |
|---|---|---|
| Recall__c | Master-Detail(Recall__c) | |
| Device__c | Lookup(Delivered_Device__c), required | |
| Account__c | Lookup(Account), required | Snapshot-Kunde zum Erfassungszeitpunkt |
| Status__c | Picklist, default `Open` | `Open`, `Resolved` (System aus Resolution) |

Mid-Recall-Move (AC10): `Customer__c`-Wechsel eines Devices mit offenen ADP-Zeilen ⇒ **neue**
ADP-Zeile + RCU-Zeile für den neuen Kunden (der muss informiert werden); alte Zeile bleibt
bestehen (Audit; offener Rest-Claim beim alten Kunden bleibt — s. Offene Punkte O-2).

### 7. `Recall_Resolution__c` (Resolution Entry) — AutoNumber `RRS-{0000}` — **IMMUTABEL**

| Feld | Typ | Notes |
|---|---|---|
| Affected_Device__c | Master-Detail(Affected_Device__c) | |
| Resolution_Type__c | Picklist, required | `Repariert`, `Ersetzt`, `Zurueckgegeben`, `Verzicht_Erklaerung` (schriftl. Kundenverzicht) |
| Resolution_Date__c | Date, required | |
| Notes__c | LongTextArea | |
| Supersedes__c / Correction_Reason__c | Self-Lookup / Text(255) | AC14-Korrekturmuster wie RCT |

Immutabilität wie RCT (jedes Update/Delete ⇒ Exception). Insert ⇒ ADP `Resolved` (latest in
Supersedes-Kette), RCU-Device_Open-Zähler runter; 0 open ⇒ RCU `Finished`; alle RCU finished ⇒
Recall schließbar (Guard beim Close, keine Auto-Close).

## Trigger-/Handler-Landkarte (eine Trigger pro Objekt, Logik in Handlern)

| Trigger | Handler/Service | Kernaufgaben |
|---|---|---|
| DeliveredDeviceTrigger | DeliveredDeviceHandler | Serial-Guard-Meldung; History-Insert bei Customer-Wechsel; Mid-Recall-Move |
| RecallTrigger | RecallHandler + RecallScopeService | Status-Guards (Submit=QM, Approve/Reject=Head-PS, **Selbstfreigabe-Block** CreatedBy==User, Close=alle Finished oder Grund); bei Approved: Generation; Scope-Feldänderung bei Approved: Delta |
| RecallCustomerTrigger | RecallCustomerHandler | Uniqueness-Guard; Account-Gefahren-Flag-Recompute; Status-Mutationen |
| RecallContactTrigger | RecallContactHandler | Immutabilität; informed-Ableitung |
| AffectedDeviceTrigger | AffectedDeviceHandler | Uniqueness-Guard; Status-Schutz (nur Systemfeld-Änderung) |
| RecallResolutionTrigger | RecallResolutionHandler | Immutabilität; resolved/finished-Ableitung |

System-geschriebene Felder (RCU-Flags, Recall-Status, ADP-Status, Account-Flag, History) dürfen
nur aus diesen Pfaden/change-allowlists mutationiert werden; User-editable Felder
(Recall/Account/Device-Referenzen auf RCU/ADP) sind in Updates gesperrt.

**FLS-Fallback (Haus-Befund 459/505, verifiziert):** Trigger-/Service-DML läuft im FLS-Modus des
agierenden Users. JEDE PS, die einen Schreibpfad auslösen kann, braucht Edit-FLS auf JEDEM Feld,
das der Mechanismus schreibt (inkl. Lookups — SCRUM-550-Befund: auch `required=false`-Lookups
brauchen `fieldPermissions`). Pflicht-Felder sind von `fieldPermissions` ausgenommen
(Plattform verweigert Entries auf required) — fls-gate.py exemptet sie likewise.

## Freigabe- und Fristmechanik

- **Approval-Guard** (Haus-Pattern `DiscountApprovalService` AC5, verifiziert in Code):
  Approver muss `SCRUM564_QM_Head` halten (PSA-Query); `CreatedBy == UserInfo.getUserId()` ⇒
  Exception „Self-approval is not allowed".
- **Generation bei Approved** (`RecallScopeService`, bulkified): EINE Query Devices
  (Product + Range ODER Zeitraum), EINE Query der betroffenen Accounts, Maps, ein Insert-Set
  für RCU + ADP. Kein SOQL in Loops. Vorschau (AC3) nutzt denselben Scope-Filter über
  `RecallPreviewController.preview(recallId)` (@AuraEnabled, nur in Prepared/Pending sinnvoll).
- **Deadline-Batch** `RecallDeadlineBatch` (Schedulable, täglich; Haus-Pattern
  CaseReminderBatch/ReferenzEscalationBatch) + `RecallDeadlineService`:
  - pro open RCU einer Approved-Recall:elapsed Werktage (Mo–Fr) seit Started_At;
  - ≥ Hälfte (2→1, 10→5) UND Status `Not_Informed` UND `Reminder_Sent_At__c` leer ⇒ Erinnerung an
    **Verantwortlichen**: Account-Owner; hat der Owner eine aktive `Absence__c`
    (End__c ≥ today, latest End__c gewinnt — Auflösungslogik wie `AbsenceSyncHandler`, nurlesen),
    dann deren `Deputy__c`. Flag setzen.
  - ≥ Frist UND `Not_Informed` UND `Escalation_Sent_At__c` leer ⇒ Mail an Owner.ManagerId
    (Fallback wie ReferenzEscalationBatch: kein Manager ⇒ Log, kein Fail) **und** an alle
    `SCRUM564_QM_Head`-Inhaber. Flag setzen.
  - Mail-Versand nach `RealignmentNotify`-Limitmuster (≤10 sendEmail/Transaktion, ≤100 Empfänger,
    `getEmailInvocations()`-Check, Chunking).
- `Absence__c` existiert in BEIDEN Orgs (gemessen 25.12.: Test-Org 2 Sätze, Prod-Org Tabelle
  vorhanden/0 Sätze) und liegt nur als Org-Metadata außerhalb des Repo — **nicht** re-deployen,
  nur lesen.

## Gefahren-Hinweis (AC11) + Case-Integration (AC12)

- Account-Flag `Gefaehrlicher_Recall_Aktiv__c` (Checkbox): existiert eine Approved-Recall mit
  Severity `Gefahr_fuer_Personen`, die diesen Account listet (RCU-Zeile, Recall nicht Closed) ⇒ true.
  Gewartet von RecallTrigger/RecallCustomerTrigger (Recompute: eine Query je Touched-Accounts,
  ein Bulk-Update; Haus-Pattern AccountDataQualityRebuilder). Klassisches Layout-Feld (Repo) +
  Lightning-Platzierung = Org-Step (devops).
- Case: Formula-Feld `Recall_Gefahr_Anzeige__c` (Text, **ohne** length — Haus-Befund SCRUM-394:
  Deploy verweigert `<length>` auf Text-Formula): traversiert `Account.Gefaehrlicher_Recall_Aktiv__c`
  (eine Beziehung — Cross-Object-Formula funktioniert; Haus-Pattern `Wartungsvertrag_Anzeige__c`).
- LWC `caseRecallPanel` (Repo `lwc/`): auf der Case-Seite Liste der offenen Recalls des Case-Accounts
  (RCU-Zeilen + Recall-Kopfdaten) + Button „Kontakt erfassen" ⇒ `RecallCaseController.createContact`
  (@AuraEnabled; Guard: Service-PS ⇒ jeder Kunde, Sales-PS ⇒ eigener/Zuständigkeits-Kunde).
  FlexiPage-Platzierung = Org-Step (devops).

## Management-Overview (AC13)

LWC `recallOverview` (Repo) auf der Recall-Page: Rollup-Zähler (customers/devices/informed/
finished) + Overdue-Liste (RCU mit Deadline_At < now UND Status ≠ Finished/Informed) via
`RecallOverviewController` (@AuraEnabled, Bulk-safe). Cross-Recall-Report ist **nicht** Teil
dieses Tickets (AC13 ist pro Recall) — mögliches Follow-up.

## Permission-Set-Design (6 PS, Haus-Naming `SCRUM564_*`, Nie-Profil-Edit)

| PS | Zugewiesen an | Inhalt (Kurzfassung) |
|---|---|---|
| `SCRUM564_Recall_Read` | ALLE Sales-, Service-, Management-User | Object-Read + Field-Read auf allen 7 Objekten (Row-Zugriff für Entry-Objekte kommt durch OWD Private) |
| `SCRUM564_QM_Manage` | Qualitätsmanagement | Create/Edit Recall (Scope, Problem, Severity, Submit), Device CRUD (kein Delete), History-Create, Contact/Resolution-Create (Korrekturen), Edit-FLS auf allen von QM-Pfaden geschriebenen Systemfeldern |
| `SCRUM564_QM_Head` | Head of Quality (Q2-Default: PS-Rolle) | wie QM_Manage auf Recall__c + View All auf Recall_Contact/Recall_Resolution + Early-Close-Grund; Approval-Recht entsteht über die PSA-Guard-Query, nicht über FLS allein |
| `SCRUM564_Sales_Entry` | Account-Manager | Create auf Contact/Resolution (Guard: Account = Owner oder aktiver Deputy via Absence__c), Device-Edit (Q1-Default: QM **und** Sales), History-Create (Move-Pfad), FLS für Move-/Recompute-Felder |
| `SCRUM564_Service_Entry` | Service-Kollegen | Create auf Contact/Resolution (Guard: jeder Kunde) |
| `SCRUM564_Recall_System` | Scheduler-User + **devops-agent UND Meerwais Osmani** (beide Nutzer der Org, Haus-FLS-Gate) | Edit-FLS auf ALLE systemgeschriebenen Felder (Batch-/Trigger-Kontexte) |

Guard-Regeln (AC15) laufen im Apex (PSA-/Absence-Query), nicht über FLS — FLS kann
„nur eigene Kunden" nicht ausdrücken. Negative Tests müssen mit `getDescribe().isAccessible()/
isUpdateable()=false` unter runAs arbeiten (Haus-Befund 430/470: try/catch-Flag-Proben sind
nicht falsifizierbar).

## Governor-Limits (bewusst gebaut)

- Generation/Delta: konstante Queryzahl (Devices, Accounts, PSA), keine SOQL in Loops, ein
  Insert-Set je Objekt; bei >10k Devices im Scope: Chunking des Inserts (5k-Grenze) — im
  Developer-Handoff als Testfall „großer Scope" benennen.
- Deadline-Batch: Query nur über Fälligkeits-Kandidaten (Indizes: Status__c+Deadline_At__c auf
  RCUCompound-Index via Feld-Indizes nicht nötig bei dieser Org-Größe — aber Filter
  `Reminder_Sent_At__c = null` keeping Query klein), Email-Chunking wie RealignmentNotify.
- Trigger-Recompute (Account-Flag): eine Query + ein Update pro Trigger-Event, bulkified.
- Mixed DML: keine Setup-Objekte (PSA/User) im selben Trigger-Kontext wie Business-DML —
  PSA-Query ist read-only, kein Konflikt (Haus-Befund 438/442/483).

## Layouts / UI

- Repo (Classic, `.layout-meta.xml`): Recall-Layout (alle Felder + Related Lists RCU/ADP),
  Device-Layout (+History-RL), RCU-Layout (+Contact-RL), ADP-Layout (+Resolution-RL),
  Account-Layout (+Gefahren-Flag), Case-Layout (+Recall_Gefahr_Anzeige__c).
- Repo (`lwc/`): `recallOverview`, `caseRecallPanel`.
- **Org-Step (devops-agent, nicht CI-gated):** FlexiPage-Platzierung der beiden LWCs +
  Record-Page-Activation (Haus-Befund 460: FlexiPage RecordPage ohne Record-ID tut nichts —
 placement auf die Standard-Record-Seite des jeweiligen Objekts).

## Technische Akzeptanzkriterien / Test-Landkarte (Developer+Tester)

1. `SCRUM564RecallCoreTest` — Generation (Kunde exakt einmal, Geräte vollständig), Uniqueness
   (Serial plattform+Guard, RCU/ADP-Guard), Statusmaschine, Selbstfreigabe-Block, Preview-Zahlen.
2. `SCRUM564ScopeChangeTest` — AC10: bestehende Einträge unberührt; Finished+neues Gerät ⇒
   reopen; Move ⇒ neuen Kunden informieren (neue RCU/ADP-Zeile), alte bleibt.
3. `SCRUM564ImmutabilityTest` — AC14: Update/Delete auf RCT/RRS/History ⇒ Exception (auch durch
   Creator); Korrektur = neue Zeile mit Supersedes+Grund.
4. `SCRUM564DeadlineBatchTest` — AC7: 2 vs. 10 Werktage (Mo–Fr), Erinnerung erst ab Hälfte,
   Deputy-Auflösung via Absence__c-Fixture, Escalation an ManagerId+Head, Flags ⇒ nie zweimal.
5. `SCRUM564FlsTest` — AC15 negativ: Sales/Service ohne QM-PS ⇒ Recall-Create blockiert
   (isAccessible/isUpdateable unter runAs); Sales-Entry ohne Eigenschaft/Zuständigkeit ⇒
   Contact-Insert Exception; Service-Entry ⇒ jeder Kunde.
6. E2E Playwright (Tester): AC11 Account-Hinweis, AC12 Case-Panel, AC13 Overview-Panel —
   frontdoor.jsp-Session (Haus-Regel), Locator probe-first, kein networkidle.
7. Negative-Access-Test gegen restrictiven User ist Pflicht (Haus-Regel Tester).

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] O-1 (User/Q1): Wer erfasst Devices? Default gesetzt: QM + Sales (SCRUM564_Sales_Entry
      hat Device-Edit).
- [ ] O-2 (PO/User): Mid-Recall-Move — alte Kundenzeile bleibt `Open` (Gerät war bei ihm
      betroffen). Default sicherheitsorientiert; falls „altes Gerät beim alten Kunden abhaken",
      ist das eine Guard-Änderung in RecallResolutionHandler.
- [x] O-3 (User/Q2) ENTSCHIEDEN 2026-12-25: Head of Quality ist eine ROLLE, kein fester Name —
      umgesetzt wie designt: PS-Mitgliedschaft `SCRUM564_QM_Head`, Laufzeit-Check über
      PermissionSetAssignment (RecallHandler/RecallEntryGuard/RecallDeadlineService).
      Personenwechsel = PS zuweisen/entziehen (Org-Step), KEIN Release nötig. Verifiziert im Code.
- [x] O-4 (User/Q3) ENTSCHIEDEN 2026-12-25: Feiertage aus `Feiertag__c` werden ausgeschlossen —
      ADR-2 revidiert. DESIGN-DELTA für den Developer (siehe Abschnitt „User-Antworten").
      Datenlücke: Tabelle in beiden Orgs leer (gemessen) — Pflege-Entscheidung beim User/PO.
- [x] O-5 (User/Q4) ENTSCHIEDEN 2026-12-25: genau zwei Stufen (Gefahr für Menschen / Standard) —
      wie designt, keine Änderung.
- [ ] O-6 (PO): Annahme Service-PS-Leserecht: Service-Kollegen sehen fremde Contact-Statements
      nicht (OWD Private, nur Creator + QM View All). AC15 verlangt Create-Recht, kein Read-Recht.

## User-Antworten zu den vier PO-Fragen (2026-12-25) — Design-Status

Der User hat die vier offenen Business-Fragen aus PO-Kommentar 3 direkt beantwortet. Abgleich mit
dem designten und auf Head 9ccc6c4 bereits umgesetzten Stand (alle vier verifiziert, nicht nur
gelesen):

1. **Geräte erfassen: QM und Sales; Service nur lesen.** — DECKUNGSGLEICH.
   `SCRUM564_Sales_Entry` hat Create+Edit auf `Delivered_Device__c`; `SCRUM564_Service_Entry`
   hat GAR KEINEN Device-Eintrag; gelesen wird über `SCRUM564_Recall_Read`
   (allowCreate/Edit/Delete = false) — Service sieht Geräte, ändert aber nichts. Keine Änderung.
2. **Head of Quality ist eine Rolle, übertragbar ohne Release.** — DECKUNGSGLEICH.
   Laufzeit-Check über PS-Mitgliedschaft `SCRUM564_QM_Head` (PermissionSetAssignment-Query in
   RecallHandler/RecallEntryGuard/RecallDeadlineService). Personenwechsel = PS zuweisen/entziehen,
   ein Org-Step, KEIN Deployment. Keine Änderung.
3. **Working Days = Mo–Fr OHNE die Feiertage aus `Feiertag__c`.** — DESIGN-DELTA (ADR-2 revidiert).
   Der umgesetzte `RecallDeadlineService.isWorkingDay` zählt rein Mo–Fr. Zu ändern:
   - Feiertags-Menge (aus `Feiertag__c.Datum__c`) einmal pro Batch-/Service-Lauf per SOQL laden,
     in `isWorkingDay` gegenprüfen (Set-Lookup, kein SOQL pro Zeile).
   - Leere Feiertagstabelle = bisheriges Mo–Fr-Verhalten (saubere Degradation, Test-Fallback).
   - Tests: `SCRUM564DeadlineBatchTest.workingDayMath` um ein Feiertagsszenario erweitern
     (Feiertag zwischen Start und Frist verschiebt die Frist um einen Arbeitstag).
   - **Datenlücke (gemessen):** `Feiertag__c` hat 0 Records in Test-Org UND Prod-Org. Die Logik
     ist baubar und testbar (Testdaten anlegen), aber der Nutzen tritt erst ein, wenn jemand die
     Feiertage pflegt — offene Daten-Entscheidung beim User/PO (Niedersachsen vs. bundesweit?).
     Nicht code-blockierend.
4. **Severity: genau zwei Stufen.** — DECKUNGSGLEICH (Picklist `Gefahr_fuer_Personen`/Standard).
   Keine Änderung.

Folge für den Ticket-Fluss: Da Head 9ccc6c4 für Punkt 3 noch nicht den User-Willen umsetzt, geht
das Ticket zurück zu Developer-Agent („Implementierung") für das Delta; das Tester-Sign-off wird
eingeholt — die Evidenz für alle Nicht-Frist-ACs bleibt gültig, die Frist-ACs werden auf dem
neuen Head erneut ausgeführt.

## Build-Plan (Phasen für den Developer)

1. Phase 1: 7 Objekte + Felder + Object-Metas (OWD) + AutoNumber — Deploy Test-Org, Check-only.
2. Phase 2: Trigger/Handler/Services (Generation, Guards, Immutabilität, Moves, Recompute).
3. Phase 3: Deadline-Batch + Notify + Preview/Overview/Case-Controller.
4. Phase 4: 6 Permission Sets + Layouts + 2 LWCs.
5. Phase 5: Testklassen 1–5, Deploy Test-Org `RunSpecifiedTests`, Read-backs.
6. Handoff: PR + Branch `feature/SCRUM-564-product-recall` (dieser Branch, von master
   abgeschnitten — Design-Commit liegt hier), Ticket → Review an Architect.