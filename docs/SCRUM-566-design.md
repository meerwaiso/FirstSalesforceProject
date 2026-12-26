# SCRUM-566 — Ersatzteilverwaltung: Architektur-Design (Build-Spec, authoritative)

Architect-Agent, 26.12.2026. Verifiziert gegen `origin/master` @ `a27ce8b` und gegen die
Test-Org (Messungen unten unter „Describe-first-Befunde"). Build-Spec ist dieses Dokument;
der Jira-Kommentar ist nur Zustellung.

## Ziel
Ersatzteile (~600) vollständig im System verwalten: Bestand ausschließlich über
unveränderliche Bewegungen, Reservierung für Einsätze, Verbrauchserfassung am Einsatz,
quartalsweise Inventur, Meldeketten und Lagerberichte — rollenbasiert über
Permission Sets (kein Profil-Edit).

## Describe-first-Befunde (gemessen, nicht geraten)

| Fact | Messung |
|---|---|
| `Einsatz__c` existiert (SCRUM-565, released) | `git ls-tree origin/master …/objects/Einsatz__c/fields/`: 26 Felder; Test-Org EntityDefinition: vorhanden |
| Einsatz-Felder für diese Story | `Kunde__c`(Account), `Techniker__c`(User), `Dringlichkeit__c`(Dringlich/Normal), `Status__c`(Anfrage/Geplant/In_Einsatz/Abgeschlossen/Abgesagt/Zur_Neuplanung), `Start_Zeitpunkt__c`(DateTime), `Geloest__c`(Checkbox), `Fall__c`(Case) |
| Gerät je Kunde | `Einsatz_Geraet__c` (Einsatz__c, Geraet__c→`Delivered_Device__c`); `Delivered_Device__c`: Customer__c(Account), Product__c(Product2), Serial_Number__c |
| `Fabrikant__c` existiert | Test-Org: 2 Records; nameField Text; sharingModel ReadWrite → **wiederverwenden als Hersteller-Lookup** |
| `Product2` | 26 Records, `Family` bei allen null → keine Gerätetyp-Taxonomie in der Org |
| Rückruf-Basis (SCRUM-564) | `Affected_Device__c`: Device__c→Delivered_Device__c, `Status__c` Picklist **Open/Resolved** (gemessen), Recall__c → vorhanden |
| Wartungsvertrag | `Account.Wartungsvertrag__c` (Checkbox) **existiert bereits** → D5 bedarf keines neuen Feldes |
| Ersatzteil/Lager/Reservierung | EntityDefinition-Query `%Ersatz%/%Bestand%/%Reservierung%/%Lager%` in Test-Org: **0 Treffer**; Repo: keine solchen Objekte → Neubau bestätigt |
| apiVersion | Repo-Apex-Metas: 62.0 (gemessen an `EinsatzHandler.cls-meta.xml`) — Developer prüft vor dem Anlegen erneut |
| Benachrichtigungs-Haus-Pattern | SCRUM-547 `RealignmentNotify` / SCRUM-565: E-Mail an PS-Holder (Query `PermissionSetAssignment`, Join-Field `PermissionSet.Name`), buildMessage SOQL-frei testbar; E-Mail-Zeilen in Test-Org nicht messbar (Deliverability) |
| Bericht-Haus-Pattern | `reportTypes/*.reportType-meta.xml` (baseObject = Custom-Objekt; Shape SCRUM-483/417) + `reports/<Ordner>/*.report-meta.xml` |

**Folge für D1:** Es gibt eine Einsatzerfassung (`Einsatz__c`, SCRUM-565, released). Die
Story legt **kein** neues Minimalobjekt an, sondern hängt an `Einsatz__c` auf (Delta-Felder
unten). D7 (Abschlussgrund) wird über ein neues Feld `Abschluss_Grund__c` auf `Einsatz__c`
abgebildet.

## ADR-1: Apex statt Flow
Gesamte Nicht-Trivial-Logik in **Apex** (Trigger + Handler + Service + Queueable):
Bestandsbuchung mit Pessimistic Locking, Reservierungs-Allokierung, Inventur-Korrektur,
Meldeketten. Begründung: Haus-Regel (Flow-Deploy-/Schema-Probleme), plus drei harte
Technik-Gründe: (a) `SELECT … FOR UPDATE` für die Never-below-zero-Garantie ist nur in
Apex möglich, (b) Cross-Objekt-Allokierung (Reservierung↔Warenannahme↔Einsatz-
Dringlichkeit) ist zu verzweigt für Flow-Elemente, (c) BulkVerarbeitung (600 Teile,
Massenbuchungen). **Kein Flow in dieser Story** → apiVersion-Konvention: n/a; Apex-Meta
folgt Repo-apiVersion (62.0 zum Messzeitpunkt). Trigger-/Klassen-Naming (Haus):
`ErsatzteilTrigger`, `LagerbestandTrigger`, `LagerbewegungTrigger`, `ReservierungTrigger`,
`VerbrauchTrigger`, `EinsatzTeileTrigger` + Handler-Klassen; Tests `SCRUM566*Test`.

## Datenmodell — neue Objekte (alle `sharingModel=Private`, OWD Private via Design)

### 1. `Ersatzteil__c` (Label „Ersatzteil")
nameField: Text(120) „Bezeichnung" (Haus-Fabrikant-Shaper). AutoNumber für Nummer:
**Nein** — die Nummer ist fachlich vergeben (Lieferanten-Nummernkreis), daher:

| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Nummer__c` | Text(40), **Unique** (External-ID-Shape + Trigger-Check) | ✔ | Teilenummer, fachlich eindeutig, case-insensitive Check im Before-Insert/Update |
| `Bezeichnung__c` | — | | via nameField (Text „Bezeichnung") |
| `Geraetetypen__c` | Text(255) | – | kompatible Gerätetypen, frei pflegbar (Begründung ADR-4) |
| `Einstandspreis__c` | Currency(12,2) | – | **vertraulich**: FLS nur Lager + Serviceleitung (D2) |
| `Hersteller__c` | Lookup(`Fabrikant__c`) | – | Hersteller (bestehendes Objekt wiederverwenden) |
| `Nachfolger__c` | Lookup(`Ersatzteil__c`) (Self) | – | Nachfolger-Beziehung; Auslauf-Teil zeigt Hinweis |
| `Auslauf__c` | Checkbox | – | Auslauf-Kennung |
| `Mindestmenge__c` | Number(8,0) | – | Mindestmenge am Zentrallager (AK7) |
| `Letzte_Bewegung__c` | Date (System, Trigger-Rollup max CreatedDate der Bewegungen) | – | 12-Monats-Liste (AK7) |
| `Mindestmeldung_Ausgelöst__c` | Checkbox (System) | – | Idempotenz-Flag AK7 (Haus-Shape 565: „…_Gesendet__c"-Flags) |

### 2. `Lagerbestand__c` (Label „Lagerbestand") — je Teil und Lagerort genau eine Zeile
| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Ersatzteil__c` | Lookup(Ersatzteil__c) | ✔ | Teil |
| `Lagerort_Typ__c` | Picklist: `Zentrallager`, `Techniker_Van` | ✔ | Ortstyp |
| `Techniker__c` | Lookup(User) | bei Van ✔ | van-des-Technikers (eine Zeile je Techniker); Validierungsregel: Typ=Techniker_Van ⇔ Techniker__c gefüllt |
| `Menge__c` | Number(10,0), default 0 | ✔ | **wird nur per Lagerbewegung geändert**; Direkt-Edit via Trigger abgelehnt (addError) |
| `Reserviert__c` | Number(10,0) (System-Rollup) | – | Summe aktiver Reservierungen des Teils am ZL |
| `Frei_Menge__c` | Formula Number(11,0): `Menge__c - Reserviert__c` | – | **D3: abgeleitet, nie gepflegt**; negativ = Fehlbestand sichtbar (AK3) |

Eindeutigkeit (Ersatzteil, Typ, Techniker): Before-Insert/Update-Trigger mit bulkified
Query (keine DB-Unique-Constraint möglich auf dreiteiligem Key) → addError bei Duplikat.

### 3. `Lagerbewegung__c` (Label „Lagerbewegung") — **append-only**
| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Bewegungstyp__c` | Picklist: `Warenannahme`, `Umlagerung`, `Verbrauch`, `Retoure`, `Korrektur`, `Inventur_Korrektur` | ✔ | Bewegungsart |
| `Ersatzteil__c` | Lookup | ✔ | Teil |
| `Bestand_Von__c` | Lookup(Lagerbestand__c) | – | Quelle (bei Verbrauch/Umlagerung/Retoure-Korrektur) |
| `Bestand_Nach__c` | Lookup(Lagerbestand__c) | – | Ziel (bei Warenannahme/Umlagerung) |
| `Menge__c` | Number(10,0) > 0 | ✔ | positive Stückzahl; Richtung ergibt sich aus Von/Nach |
| `Grund__c` | Text(255) | ✔ | „warum" — für ALLE Typen Pflicht (User-Vorgabe: wer, wann, wie viele, warum) |
| `Einsatz__c` | Lookup(Einsatz__c) | – | Bezug zum Einsatz (Verbrauch, Reservierungs-Auflösung) |
| Wer/Wann | `CreatedById` / `CreatedDate` (Standard) | – | Auditspur, keine eigenen Felder |

**Unveränderlichkeit:** Trigger on `Lagerbewegung__c` (before update, before delete) →
`addError('Lagerbewegungen koennen nicht geaendert oder geloescht werden. Fehler per
Gegenbuchung korrigieren.')` (AK2). Gegenbuchung = neue Bewegung (z. B. Typ Korrektur/Retoure).

**Bestandsanpassung + Never-below-zero (AK2):** `LagerbewegungTrigger` (after insert) ruft
`LagerBestandService.applyMovement()`: pro betroffene Lagerbestand-Zeile
`SELECT … FOR UPDATE` (Pessimistic Lock — löst die Gleichzeitigkeit-Forderung: zwei
gleichzeitige Buchungen auf dieselbe Zeile serialisieren sich auf die Row-Locks), dann
Delta-Anwendung; würde `Menge__c` < 0 → `addError`/ListException → Transaktions-Rollback,
Bewegung entsteht nicht. Van-Buchungen von Technikern: Service prüft
`Techniker__c == UserInfo.getUserId()` (Van-Grenze ist Anwendungslogik, kein Sharing —
PO-Kommentar).

### 4. `Reservierung__c` (Label „Reservierung")
| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Ersatzteil__c` | Lookup | ✔ | Teil |
| `Einsatz__c` | Lookup | ✔ | reservierender Einsatz |
| `Menge__c` | Number(8,0) > 0 | ✔ | reservierte Stückzahl |
| `Status__c` | Picklist: `Aktiv`, `Bedient`, `Storniert` | ✔ default Aktiv | Lebenszyklus |
| `Unterdeckt__c` | Checkbox (System) | – | bei creation/Recompute: freie Menge reicht nicht → AK3 „planbar mit sichtbarem Fehlbestand" |

Regeln (Trigger/Service `ReservierungsService`):
- **Anlage** (Disponent/Techniker bei der Planung): Reserviert__c-Rollup des Teils am ZL
  erhöhen; `Unterdeckt__c` = (Frei_Menge vor Reservierung < Menge). Einsatz bleibt planbar
  — **keine Hartsperre** (AK3).
- **Absage** (Einsatz Status→Abgesagt): alle Aktiv-Reservierungen → `Storniert`
  (sofort frei; Rollup senken). Trigger auf `Einsatz__c.Status__c`.
- **Umbuchung** (Einsatz Techniker__c-Wechsel): Reservierung bleibt am Einsatz
  (kein Datenwechsel); **zusätzlich**: liegt das Teil im Van des *bisherigen* Technikers
  (Lagerbestand Zeile ZL↔Van-Check je Teil der Reservierung), dann Umlagerungs-Hinweis an
  das Lager (Benachrichtigung, Haus-Notify-Shape, Liste Teil/Menge/Van).
- **Warenannahme bedient automatisch (AK4):** `LagerbewegungTrigger` (Warenannahme am ZL)
  → `ReservierungsService.allocate()`: offene (Status=Aktiv, unterdeckt) Reservierungen
  sortiert nach `Einsatz.Dringlichkeit__c` (Dringlich zuerst) dann
  `Einsatz.Start_Zeitpunkt__c` (nächster Termin zuerst); eine Reservierung wird `Bedient`,
  wenn die physische Menge sie deckt (Running-Summe). Wird ein wartender Einsatz dadurch
  vollständig `Bedient` → Disponent-Info (Benachrichtigung an
  `SCRUM566_Einsatz_Disposition`-PS-Holder, Haus-Shape).
- **Einsatzabschluss (AK5):** restliche Aktiv-Reservierungen → `Storniert` („Unbenutztes
  wird frei").

### 5. `Verbrauch__c` (Label „Teilverwendung") — je Einsatz und Teil
| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Einsatz__c` | Lookup | ✔ | Einsatz |
| `Ersatzteil__c` | Lookup | ✔ | Teil |
| `Menge__c` | Number(8,0) > 0 | ✔ | tatsächlich verwendet |
| `Zahlungspflichtig__c` | Checkbox (System-Snapshot) | – | **D5-Momentaufnahme** bei Abschluss: `NOT Account.Wartungsvertrag__c` des Einsatz-Kunden (AK8) |
| `Van_Fehlbetrag__c` | Number(8,0) (System) | – | nicht deckbarer Anteil → Bestandsdifferenz (AK5) |

Trigger `VerbrauchTrigger` (after insert) → `VerbrauchService.book()`:
1. Verbrauch vom **Van-Bestand** des Einsatz-Technikers (Lagerbewegung Typ Verbrauch,
   Von=Van-Zeile, Einsatz__c-Bezug). Van-Zeile fehlt oder Menge reicht nicht →
   `SELECT … FOR UPDATE`-Clamp auf 0 (nie unter null) und
   `Van_Fehlbetrag__c` = Differenz; **der Einsatzabschluss wird NICHT blockiert** (AK5:
   „das Teil ist in der Maschine und das ist eine Faktum").
2. Fehlbetrag > 0 → `Bestandsdifferenz__c`-Record + Benachrichtigung ans Lager
   („Nothing may get lost silently").
3. Zahlungspflichtig-Snapshot bei Anlage/Abschluss aus `Kunde__c.Wartungsvertrag__c`.

### 6. `Bestandsdifferenz__c` (Label „Bestandsdifferenz")
| Feld | Typ | Required | Zweck |
|---|---|---|---|
| `Ersatzteil__c` | Lookup | ✔ | Teil |
| `Einsatz__c` | Lookup | – | Auslöser (Verbrauch) |
| `Techniker__c` | Lookup(User) | – | deren Van |
| `Fehlbetrag__c` | Number(8,0) | ✔ | Stück, die systemseitig fehlten |
| `Status__c` | Picklist: `Offen`, `Geklaert` | ✔ default Offen | Klärung durch das Lager (Korrekturbuchung + Geklaert) |

### 7. `Inventur__c` + `Inventur_Position__c` (AK9, D4)
`Inventur__c`: `Status__c` Picklist `Laufend` / `Freigegeben` (Serviceleitung hat
Differenzen bestätigt) / `Abgeschlossen`; `Bezeichnung__c` via nameField (z. B. Quartal);
`Bestaetigt_von__c` Lookup(User) (Serviceleitung), `Bestaetigt_am__c` DateTime.
`Inventur_Position__c`: `Inventur__c` (Master-Detail), `Ersatzteil__c` Lookup,
`Gezaehlt__c` Number (Erfassung der Lagerkollegin), `System_Menge__c` Number
(**Snapshot zum Erfassungszeitpunkt**, System), `Differenz__c` Formula
`Gezaehlt__c - System_Menge__c`, `Korrektur_Gebucht__c` Checkbox (System).

**D4-Design (Inventur ohne Sperre):** Die Korrektur wird als **Differenz-Bewegung**
(Typ `Inventur_Korrektur`) gebucht, deren Menge = `Differenz__c` der Position ist — sie
korrigiert die *zum Erfassungszeitpunkt gemessene* Abweichung. Laufende Bewegungen zwischen
Erfassung und Bestätigung ändern die aktuelle Menge, werden aber **nicht** zurückgerollt:
Die Korrektur-Bewegung wirkt auf die dann aktuelle Menge (Persistenz der Gegenbuchung),
und weil `System_Menge__c` ein Snapshot ist, „führt eine Bewegung während der Inventur
nicht zu einer falschen Korrektur" — die Differenz bleibt auf das Gezählte bezogen.
Reihenfolge: Erfassung (Lager) → Status `Laufend` bleibt, Differenzen sichtbar →
Serviceleitung bestätigt (`Freigegeben`, Bestaetigt_von/am gesetzt, nur dieses PS darf
den Status setzen — Trigger-Guard) → System bucht pro Position mit Differenz ≠ 0 eine
`Inventur_Korrektur`-Bewegung (via `LagerBestandService`, FOR UPDATE, kann nie unter null
fallen: negative Korrektur größer als Bestand → addError, Position bleibt offen und wird
in der Jira/Room-Übergabe benannt) → Status `Abgeschlossen`.

## Delta-Felder auf `Einsatz__c` (bestehendes Objekt — nur Neue, keine Semantik-Änderung)
| Feld | Typ | Zweck |
|---|---|---|
| `Abschluss_Grund__c` | Picklist: `Fehlendes_Ersatzteil`, `Technisch_nicht_geloest`, `Kunde_nicht_angetroffen`, `Sonstiges` (default leer) | **D7**: Grundlage der Monatsübersicht (AK10 „wie viele Einsätze scheiterten an fehlendem Teil") |
| `Teile_Vollstaendig__c` | Checkbox (System) | AK3-Liste „Einsätze mit fehlenden Teilen" + AK4-Info „wartender Einsatz hat alle Teile" |

Kein neues „Einsatz"-Objekt (D1 — Befund oben: Einsatzerfassung existiert). `Geloest__c`/`Status__c`
bleiben, wie sie sind; keine Umsemantisierung (Lektion SCRUM-538: bestandsfähige
Semantik nicht stillschweigend ändern).

## Rückruf-Warnung (AK6, Datenbasis SCRUM-564 — nur lesend)
Bei Teilauswahl/Reservierungs-Anlage für einen Einsatz: Trigger/Service prüft über
`Einsatz_Geraet__c` → `Delivered_Device__c` → `Affected_Device__c` mit `Status__c='Open'`
(gemessene Picklist-Werte) → warnt den Techniker (Benachrichtigung Haus-Shape + Feld-Flag
`Rueckruf_Warnung_Gesendet__c` auf Einsatz__c als Idempotenz, falls mehrere Teilauswahlen).
**Keine** Datenänderung an Recall-Objekten (read-only Verknüpfung, PO-Kommentar).

## Wiederfehlschlag (AK6)
Bei `Verbrauch__c`-Insert: gleicht das Teil (Ersatzteil__c) ein Teil, das within
**6 Monaten** (CreatedDate ≥ TODAY−183) an demselben **Gerät** verbaut wurde
(Gerät über `Einsatz_Geraet__c` des aktuellen und des historischen Einsatzes) →
Benachrichtigung an Serviceleitung (`SCRUM566_Serviceleitung`-PS-Holder). Bulkified:
eine SOQL über alle historischen Verbrauch__c der betroffenen Teilsammlung, kein
SOQL-in-loop.

## Mindestmenge + Stillbestand (AK7)
- **Mindestmenge:** Trigger auf Lagerbestand-Zeile des ZL (Menge-Änderung via Bewegung):
  `Frei_Menge__c < Mindestmenge__c` und `Mindestmeldung_Ausgelöst__c = false` →
  Benachrichtigung ans Lager + Flag true. **Reset:** wird `Menge__c ≥ Mindestmenge__c`
  („auffüllen") → Flag false, damit eine erneute Unterschreitung erneut meldet (User:
  „einmalig … erneut erst nach Auffüllen plus erneutem Unterschreiten").
- **12 Monate ohne Bewegung:** Rollup `Ersatzteil__c.Letzte_Bewegung__c` (max
  CreatedDate der Bewegungen des Teils, Trigger auf Lagerbewegung after insert) +
  **List View** „Ersatzteile ohne Bewegung 12 Monate" (Filter:
  `Letzte_Bewegung__c < TODAY - 365` OR blank) — ListView ist Source-persistierbar
  (Haus-Shape; Retrieval-Sperre irrelevant, wir schreiben neu).

## Abrechnung (AK8) — keine Rechnungserstellung
`Verbrauch__c.Zahlungspflichtig__c` = Momentaufnahme `NOT Kunde__c.Wartungsvertrag__c`
bei Abschluss (D5). „Office sieht offene Positionen": **Report** auf `Verbrauch__c`
(ReportType `SCRUM566_Verbrauch`, Filter `Zahlungspflichtig__c = true`,
Gruppierung nach Einsatz/Kunde) — Scope `org`, Sharing des Reports = Org-Step (siehe
Offene Punkte).

## Berichte (AK10 Monatsübersicht) — Haus-Pattern ReportType+Report
1. `SCRUM566_Lagerbewegungen` (baseObject `Lagerbewegung__c`) → meistverbaute Teile
   (Gruppierung Ersatzteil, Filter Verbrauch) und Bewegungshistorie.
2. `SCRUM566_Verbrauch` (baseObject `Verbrauch__c`) → AK8-Positionen + Verbrauch.
3. `SCRUM566_Lagerwert`: Lagerwert = Summe(`Lagerbestand__c.Menge__c ×
   Ersatzteil__c.Einstandspreis__c`) — **Formula-Feld `Wert__c` auf `Lagerbestand__c`**
   (Currency, FLS-gleichgesperrt wie Einstandspreis: nur Lager+Serviceleitung) +
   Report/Summary. Cross-Object-Formula auf Lookup ist platform-gültig (Ersatzteil__c
   ist Master-Detail-Kandidat? Nein — Lookup; Formula auf Lookup-Referenz
   `Ersatzteil__r.Einstandspreis__c` ist erlaubt, da Ersatzteil__c auf Lagerbestand
   nicht master-detail ist; Developer verifiziert die Formel per Describe-first vor
   Deploy — falls die Referenzpfad-Formula nicht deployt, Fallback: rollup
   `Einstandspreis__c`-Snapshot-Feld auf Lagerbestand, System-gepflegt).
4. `SCRUM566_Fehlbestand_Einsaetze` (baseObject `Einsatz__c`) → „wie oft fehlten Teile
   bei der Planung" (Filter `Teile_Vollstaendig__c = false`, Status relevant) und
   „missglückte Einsätze" (Filter `Abschluss_Grund__c = Fehlendes_Ersatzteil`).
   Sortierung „nächster Termin zuerst" via `Start_Zeitpunkt__c` (AK3-Liste).
Report-Ordner + **Report-Level-Sharing („All users"/wer darf öffnen) ist NICHT
source-persistierbar** → Org-Step (siehe Offene Punkte, Owner @devops-agent).

## Sharing-Modell
- Alle neuen Objekte: **OWD Private** (PO-Kommentar), Zugriff über Permission Sets
  (View All bzw. Modify All je Rolle) — alle Bestandsdaten für die Service-Rollen lesbar.
- Van-Grenze (Techniker bucht nur eigenen Van): **Anwendungslogik** im Service
  (UserInfo.getUserId()-Check), kein Sharing-Thema (PO-Kommentar).
- `Fabrikant__c` (bestehend, ReadWrite): nur Lookup-Referenz, keine Sharing-Änderung.
- `Einsatz__c`/`Delivered_Device__c`/`Affected_Device__c`: nur lesende Queries im
  Service-Code (without-sharing-Kontext wo nötig, Haus 436/547-Muster); keine
  Sharing-Regel-Änderung.
- **Keine Profil-Änderungen** (Haus-Regel).

## Permission-Set-Design (House-Pattern SCRUM-565/547; JEDES neue Feld explicit,
## FLS wird nie von object-CRUD geerbt — fls-gate-konform)

Rollen = öffentliche Gruppen + PS (User-Vorgabe: ohne neuen Release übertragbar →
Zuweisung per Gruppen-/PS-Membership, kein Code-Release). PS-Namen:

| PS | Objekte | Rechte (Kurzform) |
|---|---|---|
| `SCRUM566_Lager` | Ersatzteil, Lagerbestand, Lagerbewegung, Reservierung, Verbrauch, Bestandsdifferenz, Inventur(+Position), Fabrikant(R) | CUD/R alles (Lager pflegt Stammdaten + bucht alle Bewegungen an allen Orten + Inventur-Erfassung); **Einstandspreis R+E**, `Lagerbestand.Wert__c` R; viewAll=true (sieht alles) |
| `SCRUM566_Techniker` | dieselben Objekte | R auf alles (ganzer Bestand), C auf Lagerbewegung/Reservierung/Verbrauch (Van-Grenze = Service-Logik); **kein** Einstandspreis, **kein** Wert__c; viewAll=true |
| `SCRUM566_Disposition` | Ersatzteil(R), Lagerbestand(R), Lagerbewegung(R), Reservierung(CUD), Einsatz(R) | sieht alles, reserviert; **kein** Einstandspreis (D2); viewAll=true |
| `SCRUM566_Service` | Ersatzteil(R), Lagerbestand(R), Einsatz(R), Reservierung(R) | sieht Verfügbarkeit je Einsatz; **keine** Kosten, **keine** Buchungen; viewAll=true |
| `SCRUM566_Serviceleitung` | alle neuen Objekte (lesend) + Inventur (Bestätigung) | sieht alles inkl. **Einstandspreis + Wert__c**; bestätigt Inventur (Status-Guard auf `Freigegeben`); erhält Wiederfehlschlag-/Mindestmeldungen; viewAll=true |
| `SCRUM566_System` | alle neuen Objekte | R+C+U + viewAll/modifyAll für Trigger-/Batch-/Queueable-Kontexte (Haus 436/565: „SYSTEM_MODE-Write") — **alle drei Pfade** (Trigger, Queueable, Batch) mit `_Write`-Shape denken (Lektion 505: Trigger-DML läuft im FLS-Modus des agierenden Users) |
| Vertrieb | — | **kein PS, keine Zugriffe** (User-Vorgabe); keine Sharing-Regel-Änderung |

**FLS-Regeln (fls-gate / Skill salesforce-describe-first §4):**
- `Ersatzteil__c.Einstandspreis__c` + `Lagerbestand__c.Wert__c`: readable/editable **nur**
  in `SCRUM566_Lager` und `SCRUM566_Serviceleitung`; in Techniker/Disposition/Service
  **kein** fieldPermissions-Eintrag (oder explizit false — Haus-565 nutzt
  `<readable>false</readable>`-Einträge; fls-gate exempt required/MD only, also für JEDES
  neue Feld, auch Lookups, einen Eintrag setzen — Lektion SCRUM-550).
- Alle neuen Felder (inkl. `Nummer__c`, `Hersteller__c`, `Nachfolger__c`, `Einsatz__c`-
  Delta-Felder) explizit in den zutreffenden PS-FLS-Listen.
- **Deploy ≠ Assign:** PS in Test-Org an `devops-agent` (CLI-User) **und** Meerwais
  Osmani zuweisen (Haus-Regel Gap B), Read-back über `PermissionSetAssignment`
  (Join-Field `PermissionSet.Name`) + ein Feld durch echte Session lesen, erst dann
  Handoff.

## Governor-Limit-Risiken + Mitigation
- **SOQL-in-loop:** alle Services bulkified (Map-basiert, Sammel-Queries je
  Ersatzteil-Set); Verbrauch-Wiederfehlschlag-Check: EINE Query über alle
  betroffenen Teils.
- **FOR UPDATE + Trigger:** Row-Locks serialisieren gleichzeitige Buchungen (gewollt);
  Deadlock-Risiko minimiert durch konsistente Lock-Reihenfolge (immer Von-Zeile vor
  Nach-Zeile, sortiert nach Lagerbestand.Id) — im Service dokumentieren.
- **Benachrichtigungen:** E-Mail-Limit (10 sendEmail/Transaktion, 100 Empfänger/Single-
  Email — gemessen Haus 547): Chunking je PS-Holder-Gruppe, `getEmailInvocations()`-Check
  vor Versand, kein Hard-Fail.
- **Batch/Queueable:** Allokierung (AK4) und Inventur-Korrekturen als Queueable
  (Haus 547-Shape), nicht in der Trigger-Transaktion, wenn > 50 Reservierungen.

## Test-Strategie (PR-Gate, nicht Bonus — Lektion SCRUM-359)
- `SCRUM566BestandTest`: Bewegungen, Never-below-zero (inkl. **parallele/schnellfolgende
  Buchungen** via zwei Transaktionen bzw. Test mit zwei aufeinanderfolgenden DML+Lock-
  Simulation), Immutabilität (update/delete addError), Gegenbuchung.
- `SCRUM566ReservierungTest`: AK3-Vollen-Kette (Anlage→Unterdeckt→Absage→frei;
  Umbuchung→Hinweis; Warenannahme→Allokierung Dringlichkeit/Datum→Bedient→Info).
- `SCRUM566VerbrauchTest`: AK5 (Van-Buchung, Fehlbetrag, Abschluss nicht blockiert,
  Differenz-Record), AK6-Wiederfehlschlag (6-Monats-Fenster), AK8-Snapshot.
- `SCRUM566InventurTest`: AK9 (Snapshot-Differenz, Bestätigung-Guard, Korrektur-Buchung,
  Bewegung während Inventur → keine falsche Korrektur).
- `SCRUM566FlsTest`: Negative-Probe `runAs` (Lektion 430/470): Techniker/Disposition/
  Service **sehen** Einstandspreis nicht (`getDescribe().isAccessible()=false` bzw.
  Query wirft), Lager/Serviceleitung sehen ihn; `System.assert(false)`-inside-try-Falle
  vermeiden (430/470).
- Playwright-E2E (Tester): Reservierungs-/Verbrauchs-UI-Flows, Fehlbestand-Liste,
  Report-Öffnung. Locator-Probing Haus-Regel.

## Offene Punkte (blockieren die Implementierung NICHT)
- [ ] Report-Level-Sharing („wer darf den Monatsübersicht-Report öffnen") ist nicht
  source-persistierbar → Org-Step in Test-Org (Developer) und Prod-Org (DevOps beim
  Release), Read-back via Setup. Owner: @developer-agent (Test-Org), @devops-agent (Prod).
- [ ] Öffentliche Gruppen „Lager/Techniker/Disponent/Service/Serviceleitung" anlegen und
  Personen zuordnen ist ein Org-/Admin-Step (keine Source-Metadaten für Group-Membership
  in diesem Repo-Pattern) → Owner: @devops-agent beim Release; Test-Org: @developer-agent.
- [ ] `Geraetetypen__c` als Text statt Taxonomie: falls der Fachbereich später echte
  Gerätetypen-Filterung braucht, Migrations-Ticket (Product2.Family ist leer — gemessen).
- [ ] Formula-Feld `Lagerbestand__c.Wert__c` (Cross-Object auf Einstandspreis): Developer
  verifiziert die Formel per Describe-first/Deploy-Check vor dem ersten echten Deploy;
  Fallback (Snapshot-Feld) im Design verankert.

---
*Autoritative Build-Spec. Der Developer implementiert ausschließlich nach diesem Dokument;
bei Abweichungen ist das Dokument falsch oder die Abweichung ist im Ticket zu begründen.*
