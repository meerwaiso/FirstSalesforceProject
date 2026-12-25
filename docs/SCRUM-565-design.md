# SCRUM-565 — Einsatzplanung für Servicetechniker: Architektur-Design (freigegeben)

Architect-Agent, 25.12.2026. Build-Spec authoritative. Verifiziert gegen `origin/master` @ `dcdc09ef`
und gegen Test-Org/Prod-Org (Messungen: `docs/SCRUM-565-notizen.md`).

## Ziel
Disposition plant Kundenbesuche (Einsätze) im System: Vorschlag passender Techniker,
Qualifikations-Hartsperre, Termin-/Fahrtzeit-Konflikte, Umbuchung bei Ausfall, SLA-Überwachung
(2/5 Arbeitstage), Techniker-Abschluss und monatliche Auswertung.

## ADR-1: Apex statt Flow
Alle Nicht-Trivial-Logik (Planungsgate, Vorschlags-Ranking, SLA-Kalender, Abwesenheits-Freigabe,
Fall-Rollup) in **Apex** (Trigger/Handler/Service/Batch/Queueable). Kein Flow in dieser Story.
Begründung: Haus-Regel (Flows haben wiederholt Deploy-/Schema-Validierungsprobleche verursacht);
Logik hat Branching, Cross-Objekt-Kalender, Bulk-Verarbeitung und wird sich weiterentwickeln.
`apiVersion`: keine Flow-Elemente → n/a. Apex-Meta folgt dem aktuellen apiVersion der Repo-
`*-meta.xml`-Dateien (vor dem Anlegen prüfen, nicht raten).
Trigger-Naming (Haus): `EinsatzTrigger`, `EinsatzAbsenceTrigger` + Handler-Klassen.
Test-Naming (Haus): `SCRUM565*Test`.

## Datenmodell — neue Objekte

### 1. `Einsatz__c` (Label „Technikerbesuch", Plural „Technikerbesuche")
AutoNumber `EPR-{0000}` (Haus Referenzanfrage). `sharingModel=Private`. OWD s. Sharing-Section.

| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Fall__c` | Lookup(Case) | – | Auslöser-Fall (optional: Wartungsvertrag-Einsatz ohne Fall) |
| `Kunde__c` | Lookup(Account) | ✔ | Der Kunde, bei dem der Einsatz stattfindet |
| `Auftrag_Beschreibung__c` | LongTextArea | – | Problem-/Auftragsbeschreibung (bei Fall-Anlass auch aus Fall ableitbar) |
| `Geschaetzte_Dauer__c` | Number(4,1) | – | Geschätzte Dauer in Stunden |
| `Dringlichkeit__c` | Picklist: Dringlich, Normal | Default Normal | SLA-Klasse (Dringlich nur mit aktinem Wartungsvertrag, D5) |
| `Qualifikation_Benoetigt__c` | Text(120) | – | Benötigte Qualifikation (D2: Text, kein Picklist) |
| `Techniker__c` | Lookup(User) | – | Zugewiesener Techniker (Disposition) |
| `Start_Zeitpunkt__c` | DateTime | – | Beginn |
| `Ende_Zeitpunkt__c` | DateTime | – | Ende (Validierung: Ende > Start) |
| `Status__c` | Picklist: Anfrage, Geplant, In_Einsatz, Abgeschlossen, Abgesagt, Zur_Neuplanung | Default Anfrage | Lebenszyklus |
| `SLA_Endtermin__c` | Date | – | Setzt Trigger bei Insert (D5); SYSTEM_MODE-Write |
| `Neuplanung_Sortierung__c` | Number(9,0) FORMULA | – | Sortierschlüssel Umbuchungsliste (D11): `(SLA_Endtermin__c - DATE(2025,1,1)) * 10 + IF(Dringlichkeit__c = "Dringlich", 0, 1)` |
| `Ausnahme_Grund__c` | Text(255) | – | Pflicht, wenn Einsatz außerhalb der Kunden-Öffnungszeiten (Trigger) |
| `Absage_Grund__c` | Text(255) | – | Pflicht bei Status=Abgesagt (Validierungsregel) |
| `Aenderungs_Grund__c` | Text(255) | – | Pflicht bei Änderung von Planungsfeldern (Trigger) |
| `Ankunft_Zeitpunkt__c` | DateTime | – | Techniker: Ist-Ankunft |
| `Abgang_Zeitpunkt__c` | DateTime | – | Techniker: Ist-Abgang |
| `Taetigkeit__c` | LongTextArea | – | Techniker: Was wurde getan (intern, D10) |
| `Geloest__c` | Checkbox | – | Problem vor Ort gelöst |
| `Ursprung_Einsatz__c` | Lookup(Einsatz__c) | – | Folge-Einsatz referenziert den ersten |
| `Interne_Notiz__c` | LongTextArea | – | Intern (nur T/D/SL, D10) |
| `Erinnerung_Disposition_Gesendet__c` | Checkbox | – | Idempotenz-Flag SLA-Erinnerung (System) |
| `Eskalation_Leitung_Gesendet__c` | Checkbox | – | Idempotenz-Flag SLA-Eskalation (System) |
| `Fall_Besitzer_Informiert__c` | Checkbox | – | Idempotenz-Flag Fallbesitzer-Info (System) |
| `Qualifikations_Warnung_Gesendet__c` | Checkbox | – | Idempotenz-Flag 30-Tage-Qualifikations-Warnung (System, O1) |
| `SLA_Eingehalten__c` | Checkbox FORMULA | – | `AND(NOT(ISBLANK(Ankunft_Zeitpunkt__c)), DATEVALUE(Ankunft_Zeitpunkt__c) <= SLA_Endtermin__c)` |

### 2. `Techniker_Qualifikation__c`
`sharingModel=Private`. Owner = der Techniker (Trigger setzt `OwnerId = Techniker__c`) →
Techniker sieht eigene Qualifikationen über Owner-Zugriff.

| Feld | Typ | Required |
|---|---|---|
| `Techniker__c` | Lookup(User) | ✔ |
| `Qualifikation__c` | Text(120) | ✔ |
| `Gueltig_Bis__c` | Date | ✔ |

Match-Regel Hartsperre/Vorschlag: `Qualifikation__c` == `Qualifikation_Benoetigt__c`,
trim + case-insensitive (D2).

### 3. `Einsatz_Geraet__c`
| Feld | Typ | Required |
|---|---|---|
| `Einsatz__c` | MasterDetail(Einsatz__c) | ✔ (Kaskade; Sharing erbt vom Einsatz) |
| `Geraet__c` | Lookup(Delivered_Device__c) | ✔ |

⚠️ **Release-Dependency:** `Delivered_Device__c` fehlt in Prod-Org (notizen.md). Das Bundle
muss das Objekt mitbringen oder der Drift-/Release-Gate läuft rot. Koordination: @devops-agent.

### 4. `Einsatz_Historie__c` (Audit, automatisch)
| Feld | Typ | Required |
|---|---|---|
| `Einsatz__c` | Lookup(Einsatz__c) | ✔ |
| `Feld__c` | Text(120) | – |
| `Alt_Wert__c` | Text(255) | – |
| `Neu_Wert__c` | Text(255) | – |
| `Grund__c` | Text(255) | – (Kopie von `Aenderungs_Grund__c` zum Änderungszeitpunkt) |

Wer/Wann = `CreatedById`/`CreatedDate` — Trigger läuft im Kontext des agierenden Users
(Haus 505 gemessen), also genau der Änderer. Erfasst: Änderungen an `Techniker__c`,
`Start_Zeitpunkt__c`, `Ende_Zeitpunkt__c`, `Status__c`, `Kunde__c`, `Qualifikation_Benoetigt__c`,
`Geschaetzte_Dauer__c`, `Dringlichkeit__c`.

### 5. `Einsatz_Korrektur__c` (Korrekturen an abgeschlossenen Einsätzen)
| Feld | Typ | Required |
|---|---|---|
| `Einsatz__c` | MasterDetail(Einsatz__c) | ✔ |
| `Ankunft_Zeitpunkt__c` | DateTime | – |
| `Abgang_Zeitpunkt__c` | DateTime | – |
| `Taetigkeit__c` | LongTextArea | – |
| `Geloest__c` | Checkbox | – |
| `Grund__c` | Text(255) | ✔ („warum") |

Angelegt von Disposition/Serviceleitung (D7). Der abgeschlossene Einsatz selbst bleibt unverändert
(Hardsperre im Before-Trigger).

### 6. `Oeffnungszeiten__c` (Neubau — PO-Prüfpunkt aufgelöst: im Repo UND in der Test-Org
existieren keine Öffnungszeiten-Felder; 136 Account-Felder gescannt, keine Objekt-Treffer)
| Feld | Typ | Required |
|---|---|---|
| `Kunde__c` | Lookup(Account) | ✔ |
| `Wochentag__c` | Picklist: Montag…Sonntag | ✔ |
| `Von_Uhr__c` | Time | – |
| `Bis_Uhr__c` | Time | – (Validierung: Von < Bis) |

Mehrere Fenster pro Wochentag erlaubt (Vereinigung). **Kein Fenster für einen Wochentag = keine
Warnung** (D1). Pflege durch Disposition/Serviceleitung.

### Änderungen an `Case` (Standardobjekt, Repo-trackbar)
- `Naechster_Einsatz_Datum__c` (Date) + `Naechster_Einsatz_Techniker__c` (Text(120)):
  nächster offener Einsatz (Status Geplant/In_Einsatz, frühester Start). Maintenance per
  `EinsatzTrigger` after-DML, Write über `Database.update(..., System.AccessLevel.SYSTEM_MODE)`
  (Haus 509) → keine Edit-FLS für irgendein PS nötig; Read-Einträge für sehende PS (FLS-Gate).
- **Fall-Sperre:** Before-Update-Trigger-Logik in `CaseEinsatzGuard` (eigener Trigger auf Case,
  da `Case` bereits Haus-Trigger tragen kann — vor Anlage existierende Case-Trigger prüfen):
  `IsClosed` false→true und einsatz mit Status IN (Geplant, In_Einsatz, Zur_Neuplanung) → `addError`.
  `Anfrage` blockiert nicht (D6, AC-Wortlaut „geplant oder läuft"; Zur_Neuplanung dazu, damit
  freigegebene Einsätze nicht verwaist). Abgeschlossene/Eigene Einsätze: kein Block.

## Automatisierung — Komponenten

1. **`EinsatzTrigger`** (before insert/update, after insert/update) → **`EinsatzHandler`**:
   - **Before — Planungs-Hartsperren** (alle bulkified, ≤4 SOQL pro Event, keine SOQL in Loops):
     a) Qualifikation gültig am Einsatztag (`Techniker_Qualifikation__c`:
        `Gueltig_Bis__c >= DATE(Start)` + Match) — nur wenn `Techniker__c` gesetzt und
        Status IN (Geplant, In_Einsatz). Sonst `addError`.
     b) Keine Abwesenheit: `Absence__c`-Fenster des Technikers überlappt Einsatzzeitraum → `addError`.
     c) Keine Überlappung zweier Einsätze desselben Technikers; bei unterschiedlichem `Kunde__c`
        (≠ unterschiedlicher Ort) zusätzlich ≥1 h Fahrt zwischen den Einsätzen → `addError`.
     d) Outside Öffnungszeiten → `Ausnahme_Grund__c` Pflicht → sonst `addError`
        (Query: `Oeffnungszeiten__c` für Kunde + Wochentag von Start).
     e) Unveränderlichkeit: `old.Status = Abgeschlossen` und Änderung eines geschützten Feldes → `addError`
        (Korrektur läuft über `Einsatz_Korrektur__c`).
     f) Rollenguards: Statusübergänge je Rolle (D9, PS-Mitgliedschaft per einer Bulk-Query
        `PermissionSetAssignment`); `Aenderungs_Grund__c` Pflicht bei Planungsänderung;
        Service darf `Status__c` nach dem Anlegen nicht ändern; Techniker nur
        Geplant→In_Einsatz→Abgeschlossen.
   - **After insert:** `SLA_Endtermin__c` berechnen (D5: Arbeitstage Mo–Fr abzüglich
     `Feiertag__c.Datum__c`, ab Erstag/Anfrage; Dringlich→2, Normal→5; Ende des N. Arbeitstags)
     via SYSTEM_MODE-Update; Owner-Default = Creating-User (bzw. sofortiger Techniker);
     Folge-Einsatz Auto-Anlage wenn `Status=Abgeschlossen` mit `Geloest=false` (D13 — bei
     Insert selten, primär after update); Sharing-Sync (siehe 5); Fall-Rollup.
   - **After update:** Historie-Einträge (Feld/Alt/Neu/Grund); Status→Abgeschlossen +
     `Geloest=false` → Folge-Einsatz auto anlegen (Anfrage, Kopie Kunde/Fall/Beschreibung/Dauer/
     Qualifikation, `Ursprung_Einsatz__c` = Original, Owner = agierender User);
     Abgeschlossen + `Geloest=true` → falls für den Fall kein offener Einsatz (Geplant/
     In_Einsatz/Zur_Neuplanung) mehr existiert: Fallbesitzer-Info per Queueable (Payload im
     aufrufenden Kontext bauen, Haus 447/547; Idempotenz `Fall_Besitzer_Informiert__c`);
     Rollup + Sharing-Sync.
   - **After delete:** Rollup neu berechnen. Delete ist prozessual auf Absage
     begrenzt: PS tragen allowDelete=true (Plattform-Zwang hinter modifyAllRecords),
     ein `before delete`-Guard im EinsatzTrigger blockiert das Löschen aktiver
     Sätze ("Löschen nur als Absage"); der Handler-Zweig bleibt für CI-Sicherheit.
2. **`EinsatzAbsenceTrigger`** (Absence__c after insert/update) → **`EinsatzReplanQueueable`**:
   Trigger enqueue NUR mit Absence-Record-Ids; der Job (Async = Systemkontext, keine FLS-
   Abhängigkeit vom agierenden User, Haus 505) queryt `Einsatz__c`
   (`Techniker__c` = abwesender User, Status IN (Geplant, In_Einsatz), Einsatztag im Fenster
   `Start__c`…`End__c`) und setzt `Status__c=Zur_Neuplanung`, `Techniker__c=null`,
   `OwnerId=CreatedById`. Idempotent (nur nicht-final). „Kein Einsatz bleibt bei einem abwesenden
   Techniker stehen." Umbuchungsliste = Report (D11), sortiert `Neuplanung_Sortierung__c` ASC.
3. **`EinsatzVorschlagService`** (`@AuraEnabled`) + LWC **`einsatzVorschlag`** (Placement =
   Org-Step auf der Einsatz-Record-Seite; Repo = Quelle):
   - Kandidaten = User mit `SCRUM565_Einsatz_Techniker`-PS.
   - Filter (nie vorschlagen): keine gültige Qualifikation am Einsatztag; Abwesenheit überlappt;
     Terminkonflikt (Überlappung/Fahrt, gleiche Regeln wie das Gate); Restkapazität am Tag
     < benötigte Dauer (D4: 8 h − gebuchte Dauer − Fahrtpuffer, advisory).
   - Ranking (D3): „kennt den Kunden" = ≥1 abgeschlossener (`Status=Abgeschlossen`) Einsatz für
     diesen `Kunde__c` in der Vergangenheit, absteigend; dann größte freie Zeit absteigend;
     Tie-Break **User-Id aufsteigend** (Id-Ordnung ist NICHT Erstellungsordnung — Formulierung
     für Spec/Test exakt so halten).
   - Vorschlag ist rein suggestiv: Disposition setzt `Techniker__c` manuell; Gate prüft beim Speichern.
3b. LWC **`meineEinsätze`** (Technikersicht): `@AuraEnabled`-Service liefert die eigenen Einsätze
   von heute bis +7 Tage mit Kunde, Adresse (Account), Ansprechpartner (`Besuch_*`/
   `Ansprechpartner_*`), Geräten (`Einsatz_Geraet__c`) und Problem-Beschreibung;
   Placement (App-Page/Utility Bar) = Org-Step.
4. **`EinsatzSlaBatch` + `EinsatzSlaScheduler`** (nächtlich, Cron `0 30 1 * * ?`,
   Timezone-Bemerkung: Europa/Berlin-Kalendertage über `Feiertag__c`; Batch-Shape exakt Haus
   `CaseReminderBatch`: QueryLocator, 200er-Chunks, 0 SOQL pro Chunk, Idempotenz-Flags):
   - **Erinnerung (einmalig):** `Techniker__c = null` AND Status nicht final AND
     „nächster Arbeitstag == `SLA_Endtermin__c`" → E-Mail an alle Holder von
     `SCRUM565_Einsatz_Disposition` (+Serviceleitung), Flag `Erinnerung_Disposition_Gesendet__c`.
   - **Eskalation (einmalig):** `today > SLA_Endtermin__c` AND Status NOT IN (Abgeschlossen,
     Abgesagt) → E-Mail an alle Holder von `SCRUM565_Einsatz_Serviceleitung`,
     Flag `Eskalation_Leitung_Gesendet__c`.
   - Empfänger = PS-Holder (Query `PermissionSetAssignment`, Join-Feld `PermissionSet.Name` —
     nicht `PermissionSetName`); Versand Haus-Shape (`RealignmentNotify`: MailPayload,
     Queueable, ≤10 Empfänger/`sendEmail`-Aufruf, `getEmailInvocations()`-Check).
   - `without sharing` umgeht NICHT FLS im Batch (Haus 436 gemessen) → Flag-Write-Rechte über
     `SCRUM565_Einsatz_System`-PS.
   - Scheduling: Developer in Test-Org (`System.schedule`; Evidenz = akzeptiert +
     `AsyncApexJob` nach erstem Lauf — `CronTrigger`/`ScheduledJob` sind in der Test-Org nicht
     querybar, Haus 505); DevOps in Prod beim Release.
5. **`EinsatzSharingService`** (Haus 555/509-Pattern, `buildShare`/`insertShares` mit
   `RowCause.Manual` + `Database.insert(..., SYSTEM_MODE)`): je Einsatz Read-Share auf
   Account-Owner + aktive `AccountTeamMember`s (Vertriebssicht folgt dem Account-Modell, D8).
   Bulk: eine Query pro Event. Techniker-Zugriff läuft über Owner-Zugriff (kein Share nötig).
6. **Reports** (Quelle, Haus-Shape: nested `<columns>`, `groupingsDown` FLAT, Messung 477):
   - `Einsatz_Neuplanung` (reports/Service/): Filter Status=Zur_Neuplanung, Sortierung
     `Neuplanung_Sortierung__c` ASC ( ListView hat kein Sort-Element in der Quelle, D11).
   - `Einsatz_Monat`: Gruppierung Monat (Start) + Techniker; Kennzahlen: Anzahl Einsätze,
     Anzahl `Geloest=true` (beim ersten Versuch), Anzahl `SLA_Eingehalten=true`, Summe
     `Geschaetzte_Dauer__c` (Auslastung).
   - `Einsatz_Absagegruende`: Gruppierung `Absage_Grund__c` (Fehleinsätze und warum).
   - Report-Level-Sharing („wer darf öffnen") ist NICHT in der Quelle → Org-Step.

## Permission-Set-Design (Rollen = PS, umbuchbar ohne neue Release)

Objektrechte (`objectPermissions`) je PS — `viewAllRecords`/`modifyAllRecords` sind Haus-Praxis:

| PS | Einsatz__c | Kind-Objekte | Sonstiges |
|---|---|---|---|
| `SCRUM565_Einsatz_Disposition` | R,C,E + `viewAllRecords=true` + `modifyAllRecords=true` (gemessen: Modify All hängt plattformseitig an Delete — "kein Delete" gilt daher nur prozessual: `before delete`-Guard im EinsatzTrigger lässt nur abgesagte Sätze löschen) | Geraet/Historie/Korrektur: R,C,E; Oeffnungszeiten: R,C,E | Techniker_Qualifikation: R,C,E + viewAll; Case-Felder: R; Feiertag/Absence/Delivered_Device/Account.Besuch_*: R |
| `SCRUM565_Einsatz_Serviceleitung` | wie Disposition | wie Disposition | + Report-Zugriff (Ordner-Sharing = Org-Step) |
| `SCRUM565_Einsatz_Techniker` | R,C,E (eigene via Owner; C für Folge-Einsatz) | Geraet: R; Korrektur: R; Historie: R | Techniker_Qualifikation: R (eigene via Owner); **kein** Case-CRUD |
| `SCRUM565_Einsatz_Service` | R,C + `viewAllRecords=true`; **kein E an Planungs-/Abschlussfeldern**, kein Delete | Geraet: R,C,E | Case-Felder: R; Interne_Notiz/Taetigkeit: KEIN Eintrag (unsichtbar) |
| `SCRUM565_Einsatz_Vertrieb` | R (Sicht via Shares, kein viewAll) | Geraet: R; Korrektur/Historie: keiner | Interne_Notiz/Taetigkeit: KEIN Eintrag (unsichtbar, FLS) |
| `SCRUM565_Einsatz_System` | R,E + `viewAllRecords=true` (Batch/Queueable, Haus 436) | – | Feiertag/Absence/Techniker_Qualifikation/PSA-relevant: R |

**FLS-Gate-Regel (Haus 550 gemessen):** JEDES neue Feld braucht einen `fieldPermissions`-Eintrag
in mindestens der PS, die es sehen/schreiben muss — **auch Lookups ohne `required=true`**
(`Techniker__c`, `Fall__c`, `Ursprung_Einsatz__c`, `Kunde__c`… ). Nur `required=true`- und
Master-Detail-Felder sind exempt (`is_fls_settable`). Formel-Felder: Read-Einträge, nie Edit.

FLS-Matrix (R=readable, E=editable, „–"=kein Eintrag ⇒ unsichtbar; required/MD-Felder ausgelassen
sowie in notizen.md vermerkt):

| Feld (Einsatz__c) | Disp | SL | Tech | Serv | Vertr | Sys |
|---|---|---|---|---|---|---|
| `Fall__c` | R,E | R,E | R,E | R,E | R | R,E |
| `Auftrag_Beschreibung__c` | R,E | R,E | R,E | R,E | R | R,E |
| `Geschaetzte_Dauer__c` | R,E | R,E | R,E | R,E | R | R,E |
| `Dringlichkeit__c` | R,E | R,E | R | R,E | R | R,E |
| `Qualifikation_Benoetigt__c` | R,E | R,E | R | R,E | R | R,E |
| `Techniker__c` | R,E | R,E | R | R | R | R,E |
| `Start_Zeitpunkt__c` / `Ende_Zeitpunkt__c` | R,E | R,E | R | R | R | R,E |
| `Status__c` | R,E | R,E | R,E | R,E | R | R,E |
| `SLA_Endtermin__c` | R | R | R | R | R | R,E |
| `Neuplanung_Sortierung__c` (Formel) | R | R | R | R | R | R |
| `Ausnahme_Grund__c` | R,E | R,E | R | R | R | R |
| `Absage_Grund__c` | R,E | R,E | R | R | R | R |
| `Aenderungs_Grund__c` | R,E | R,E | R | R | R | R |
| `Ankunft_Zeitpunkt__c` / `Abgang_Zeitpunkt__c` | R,E | R,E | R,E | R | R | R |
| `Taetigkeit__c` | R,E | R,E | R,E | – | – | R |
| `Geloest__c` | R,E | R,E | R,E | R | R | R |
| `Ursprung_Einsatz__c` | R,E | R,E | R,E | R | R | R,E |
| `Interne_Notiz__c` | R,E | R,E | R,E | – | – | R |
| `Erinnerung_Disposition_Gesendet__c` / `Eskalation_Leitung_Gesendet__c` / `Fall_Besitzer_Informiert__c` / `Qualifikations_Warnung_Gesendet__c` | R | R | R | R | R | R,E |
| `SLA_Eingehalten__c` (Formel) | R | R | R | R | R | R |

Andere Objekte (Kurzfassung, Vollständigkeit gate-kritisch):
- `Techniker_Qualifikation__c`: Disp/SL R,E (alle 3 Felder required → exempt, Objekt-CRUD reicht);
  Tech: Objekt R; Sys: R. Service/Vertrieb: kein Eintrag.
- `Einsatz_Geraet__c`: Disp/SL R,C,E; Tech R; Serv R,C,E; Vertr R; Sys R.
  (`Einsatz__c` MD + `Geraet__c` required → Felder exempt.)
- `Einsatz_Historie__c`: Disp/SL R,C,E (Trigger-Insert im Kontext des agierenden Users!);
  Tech R; Serv R; Sys R,E. Felder `Feld__c`/`Alt_Wert__c`/`Neu_Wert__c`/`Grund__c`: Disp/SL E,
  Tech/Serv R.
- `Einsatz_Korrektur__c`: Disp/SL R,C,E; Tech R; Sys R. Felder (nicht-required): Disp/SL E, Tech R.
- `Oeffnungszeiten__c`: Disp/SL R,C,E; `Von_Uhr__c`/`Bis_Uhr__c` E; Tech/Serv/Vertr: keiner.
- `Case.Naechster_Einsatz_Datum__c` / `Case.Naechster_Einsatz_Techniker__c`: R für Disp/SL/Serv/Vertr
  (Write nur SYSTEM_MODE → kein PS braucht E).

**Zuweisung (FLS-Gate, gap B):** jede PS wird in Test-Org an `devops-agent@cline.test` UND an
Meerwais Osmani zugewiesen (`PermissionSetAssignment`, Read-back), in Prod entsprechend
`devops-agent@cline.de` + Meerwais Osmani. Wer deployt, zugewiesen: Developer (Test), DevOps (Prod).

## Sharing-Modell
- OWD `Einsatz__c`, `Techniker_Qualifikation__c`, `Oeffnungszeiten__c` = **Private** (Org-Step beim
  Deploy; OWD ist nicht source-persistierbar → Read-back über Setup/Apex-Probe benennen).
- Owner = zugewiesener Techniker, sonst anlegenden User; bei Freigabe (Zur_Neuplanung) zurück an
  `CreatedById` (D8). Vertrieb-Sicht über Apex-Read-Shares (Account-Owner + aktive Team-Mitglieder).
- Keine Sharing-Regeln, keine OWD-Änderung an bestehenden Objekten (PO-Vorgabe eingehalten —
  der Bedarf für Shares auf dem NEUEN Objekt ist hier dokumentiert: D8).
- Bestehende Account-Sharing-Modell gilt unverändert für die Vertriebssicht.

## Governor-Limit-Risiken (Mitigation dokumentiert)
- Planungsgate: max. 4 SOQL pro Trigger-Event (Qualifikationen, Abwesenheiten, Termine des Tages,
  Öffnungszeiten), alle auf Techniker-/Kunde-Sets gegrouped; **keine SOQL im Loop**, ein Bulk-DML.
- Nachts-Batch: QueryLocator + 200er-Chunks, 0 SOQL pro Chunk (Haus 388/436).
- Rollup/Sharing-Sync: je 1 Query + 1 SYSTEM_MODE-DML pro Event; Rekursionsschutz über statisches
  Boolean im Handler (Case-Rollup triggert keinen Einsatz-Trigger).
- `sendEmail` ≤10/Transaktion, Empfänger-Chunking ≤10 je Aufruf (Haus 547).
- Mixed DML: Setup-DML (PSA-Lesezugänge) nie im Business-Transaction-Kontext schreiben;
  Replan-Job und Batch laufen asynchron (Systemkontext). Deploy/validate erzwingt MIXED_DML NICHT
  (Haus 550 gemessen) — normaler Testlauf ist die Wahrheit.

## Akzeptanzkriterien → Komponenten (Review-Mapping)
| AC (Ticket-Kommentar 1) | Artefakt |
|---|---|
| Qualifikations-Hartsperre | EinsatzHandler before (a) + Test `SCRUM565PlanungGateTest` |
| 30-Tage-Qualifikations-Warnung | **Siehe offener Punkt O1** |
| Vorschlag nur gültig/frei/Zeit | EinsatzVorschlagService + `SCRUM565VorschlagTest` |
| Ranking Kunde-kenntnis, freie Zeit | EinsatzVorschlagService (D3/D4, Id-Tiebreak) |
| Keine Überlappung, 1 h Fahrt | EinsatzHandler before (c) |
| Warnung außerhalb Öffnungszeiten + Grund | EinsatzHandler before (d) + Oeffnungszeiten__c |
| Abwesenheit → Neuplanungsliste, SLA-Sortierung | EinsatzAbsenceTrigger/ReplanQueueable + Report Einsatz_Neuplanung |
| Audit wer/wann/warum | Einsatz_Historie__c + Aenderungs_Grund__c-Pflicht |
| Absage Pflicht-Grund, Fall nicht geschlossen | Validierungsregel + CaseEinsatzGuard |
| Technikersicht heute+7 Tage | LWC `meineEinsätze` (s. Komponenten) + Record Page |
| Ankunft/Abgang/Tätigkeit/Gelöst, Folge-Einsatz | Abschluss-FLS (Tech-PS) + D13 Auto-Folge-Einsatz |
| Abgeschlossen unveränderlich, Korrektur separiert | before (e) + Einsatz_Korrektur__c |
| Fall mit offenem Einsatz nicht schließbar | CaseEinsatzGuard + `SCRUM565CaseGuardTest` |
| Fallbesitzer-Info bei Lösung | after update + Queueable (D-Info) |
| Nächster Einsatz im Fall sichtbar | Case-Rollup-Felder + Related List (Classic im Repo, Lightning Org-Step) |
| SLA 2/5 Arbeitstage + Erinnerung/Eskalation einmalig | SLA-Feld + EinsatzSlaBatch/Scheduler + Flags |
| Monatsübersicht | Reports Einsatz_Monat + Einsatz_Absagegruende |

**Techniker-Liste „heute + 7 Tage":** LWC `meineEinsätze` (`@AuraEnabled`-Service liefert eigene
Einsätze von heute bis +7 Tage mit Kunde, Adresse, Ansprechpartner, Geräten, Problem-Beschreibung);
Placement (App-Page/Utility Bar) = Org-Step. Abschluss editing über die Standard-Record-Seite
(FLS der Tech-PS lässt genau die Abschluss-Felder zu).

## Org-Steps (nicht source-persistierbar, mit Read-back)
1. OWD Private für die drei neuen Objekte (Setup-Read-back).
2. PS-Zuweisung an die beiden Org-User (Read-back `PermissionSetAssignment`).
3. Lightning: `einsatzVorschlag` + `meineEinsätze`-Placement, Einsatz-Record-Seite, Case-Related-List
   (Repo deckt nur Classic-Layout ab — Haus-Befund).
4. Report-Ordner-Sharing für die drei Reports.
5. `EinsatzSlaScheduler` schedulen (Test: Developer; Prod: DevOps beim Release).

## ⚠️ Befunde / Offene Punkte (blockieren die Implementierung NICHT)
- ⚠️ **B1 (Release-Bundle):** `Delivered_Device__c` fehlt in Prod-Org (gemessen 25.12.2026).
  Bundle/Koordination mit @devops-agent klären, bevor SCRUM-565 released wird.
- **O1 (30-Tage-Warnung ablaufender Qualifikationen):** PO-AC: „Läuft eine Qualifikation ab und
  sind Einsätze danach geplant: Disposition wird 30 Tage vorher mit Liste der betroffenen Einsätze
  benachrichtigt." **Design-Entscheidung: mitlaufend im `EinsatzSlaBatch`** (kein zweiter Job).
  Bedingung: `Status__c IN (Geplant, In_Einsatz)` AND `Techniker__c` gesetzt AND es gibt eine
  `Techniker_Qualifikation__c` des Technikers mit Match auf `Qualifikation_Benoetigt__c`, deren
  `Gueltig_Bis__c` VOR dem Einsatztag liegt (`Gueltig_Bis__c < DATE(Start_Zeitpunkt__c)`) AND
  (`Gueltig_Bis__c` − heute) ≤ 30 Kalendertage → E-Mail an Disposition-PS-Holder mit Liste der
  betroffenen Einsätze. Idempotenz je Einsatz über NEUES Feld
  **`Qualifikations_Warnung_Gesendet__c` (Checkbox, System-Flag, FLS wie die anderen Flags:
  Disp/SL/Serv/Vertr R, Sys R,E)** — ist in der Feldtabelle von Einsatz__c mitzupflegen.
  Hinweis: Das Gate (before a) prüft nur beim Speichern; eine danach ablaufende Zertifizierung
  würde den bestehenden Einsatz nicht zurückweisen — genau dafür ist diese Warnung da.
- **O2 (Feiertags-Quelle):** Arbeitstage = Mo–Fr abzüglich `Feiertag__c.Datum__c` — einzige
  Quelle im Haus; kein Landeskalender, keine externe Anbindung.
- **O3 (Test-Daten):** Test-Org hat nur 3 `Delivered_Device__c`-Datensätze — der Tester braucht
  eigene Fixtures für Vorschlags-/Ranking-Tests.

## Kurznotizen an andere Agenten
- @developer-agent: Build-Spec ist DIESES Dokument; Messungen, House-Patterns und CLI-Fallstricke
  in `docs/SCRUM-565-notizen.md`.
- @devops-agent: B1 (Prod-Dependency) + Org-Steps 1–5.
- @tester-agent: Negative-Access-Tests je Rolle (Techniker fremder Einsatz? Vertrieb sieht
  Interne_Notiz nicht?), Hartsperren-Tests mit `System.runAs`, Report-Sortierung.
