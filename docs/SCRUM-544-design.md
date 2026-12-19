# SCRUM-544 — Architektur-Design: DSGVO-Löschprozess am Kontakt (freigegeben)

**Autor:** architect-agent · 2026-12-19 · Survey-Basis `origin/master` @ d3f750f
**Rev 2:** 2026-12-19 · User-Entscheidungen O-1/O-2/O-4 (Jira 24842) · Survey-Basis `origin/master` @ c2611bc
**Autoritative Build-Spec.** Dieses Dokument ist die maßgebliche Bauprozedur; der
Jira-Kommentar verweist hierauf. Wo Jira-Markup Identifikatoren verfälscht, gelten
die hier genannten Pfade/Feldnamen und die Repo-Dateien.

Alle Org-Fakten unten wurden **read-only gegen Test-Org gemessen** (describe/Query),
nicht geraten. Architekt deployt nichts.

---

## Ziel

Eine am Kontakt erfasste DSGVO-Löschanfrage überwacht automatisch die 30-Tage-Frist,
anonymisiert danach die personenbezogenen Daten des Kontakts (Kontaktdatensatz und
Beziehungen bleiben erhalten), verschiebt die Löschung bei offenem Case/Deal und
benachrichtigt den Owner, erfasst Rückzug und Nachweis — und gibt dem
Datenschutzbeauftragten zwei Compliance-Listen.

---

## Akzeptanzkriterien (PO) → Zuordnung

- **AK1** Anfrage erfasst (Speichern) → Eingangsdatum, Status `Offen`, Fälligkeit (Eingang + 30 Tage) sichtbar.
- **AK2** Anfrage existiert → Kontakt ab diesem Zeitpunkt für Marketing ausgeschlossen.
- **AK3** 30 Tage vergangen, kein offener Case, kein offener Deal → PII-Felder nicht mehr lesbar, Kontakt bleibt mit allen Beziehungen.
- **AK4** Zum Fristende offener Case oder Deal → Löschung verschoben, Owner benachrichtigt.
- **AK5** Löschung ausgeführt → Eingangsdatum, Ausführungsdatum, ausführender Prozess lesbar; alte Werte nirgends lesbar.
- **AK6** Anfrage < 30 Tage, berechtigte Person zieht zurück → Rückzug mit Datum + Person erfasst, keine Löschung.
- **AK7** DPO sieht zwei Listen: offene Anfragen mit Fälligkeit; Löschungen der letzten 12 Monate.
- **AK8** Negativtest: Nutzer ohne passende Berechtigung sehen/bearbeiten Anfragedaten weder.

---

## Org-Befund (gemessen, Test-Org, 2026-12-19)

| Frage | Messung | Konsequenz |
|---|---|---|
| PII-Felder am Contact | Rev-1-Baseline: `FirstName`, `LastName`, `Email`, `Phone`, `MobilePhone`, `HomePhone`, `OtherPhone`, `AssistantPhone`, `Fax`, `Mailing{Street,City,State,PostalCode,Country}`, `Other{Street,City,State,PostalCode,Country}`, `Birthdate`. **Rev 2 (User-Entscheidung 24842) ergänzt:** `Title`, `Description`, `Firmen_Telefonnummer__c`, `Additional_Comment__c`, `Detailed_Comment__c` — alle gemessen `nillable=true` → können geleert werden | Anonymisierungs-Liste (ADR-3) = **25 Felder**; O-1 durch User entschieden: Freitext-Felder werden geleert, nicht inhaltlich geprüft |
| Bestehende Löschr-/DSGVO-Felder | keine (`grep` repo + describe org) | neue Felder, keine Kollision |
| Marketing-Ausschluss | `MarketingConsentStatus__c` (Picklist) vorhanden, Werte u. a. `Einwilligung_widerrufen`; FLS über SCRUM-531 (`SCRUM531_MarketingConsent_Read/_System/_Write`) | **wiederverwenden, nicht neu bauen** (ADR-2); Cross-Ticket-FLS-Abhängigkeit |
| „offen" Case | Standard-`IsClosed` (boolean) vorhanden; Status = New/Working/Escalated/Closed | offen = `IsClosed=false` (ADR-4) |
| „offen" Deal | Standard-`IsClosed` vorhanden; **Rev 2:** `OpportunityContactRole` gemessen queryable (`ContactId`, `OpportunityId`, `Role`, `IsPrimary`) | offen = `IsClosed=false`; Zuordnung = **OpportunityContactRole** (User-Entscheidung O-2, 24842 — nicht account-basiert) |
| Feldhistorie | `FieldHistoryArchive` nicht abfragbar („sObject type not supported") → starkes Indiz: Field-History-Tracking **aus** | Vorbedingung P-1 verifizieren (AK5 „alte Werte nirgends") |
| Haus-Pattern Batch | `AccountReactivationBatch` (SCRUM-388): `without sharing`, QueryLocator, 200er-Chunks, idempotent, `_Write`-PS; Scheduler = Org-Schritt | ADR-1 übernimmt dieses Pattern |
| Cron-Slots belegt | 2,3,4,5,6 Uhr + diverse | Vorschlag **1 Uhr** (`0 0 1 * * ?`), endgültig @devops-agent |
| Contact-Trigger im Repo | `LastRealContactDateTrigger` (1) | Developer prüft Org auf weitere Contact-Automation vor eigenem Trigger |

---

## Komponenten (konkret, mit Pfaden)

### 1. Neue Contact-Felder — `force-app/main/default/objects/Contact/fields/`

Alle **plattform-seitig `required=false`** (Fach-spflicht via Validierungsregel, damit
FLS sie verborgen halten kann — siehe ADR-6). Alle **nur über Permission Set** FLS (kein
Profil-Eintrag).

| Feld | Typ | Rolle | AC |
|---|---|---|---|
| `Loeschanfrage_Datum__c` | Date | Eingangsdatum der Anfrage (Fach-pflicht beim Erfassen) | AK1 |
| `Loeschanfrage_Faellig_am__c` | Formula (Date) | `Loeschanfrage_Datum__c + 30` — Fälligkeit, automatisch | AK1, AK7 |
| `Loeschanfrage_Status__c` | Picklist | `Offen` / `Zurueckgezogen` / `Geloescht`; leer = keine Anfrage | AK1, AK3, AK5, AK6 |
| `Loeschanfrage_Rueckzug_Datum__c` | Date | Rückzugstag (Automation) | AK6 |
| `Loeschanfrage_Rueckzug_Benutzer__c` | Lookup(User) | zurücklegende Person (Automation, `UserInfo.getUserId()`) | AK6 |
| `Loeschung_Ausgefuehrt_Am__c` | DateTime | Ausführungszeitpunkt der Löschung (Batch) | AK5 |
| `Loeschanfrage_Prozess__c` | Picklist | `Automatisch` / `Manuell` — ausführender Prozess (Batch setzt `Automatisch`) | AK5 |
| `Loeschanfrage_Consent_Vorher__c` | Picklist | **Rev 2/O-4:** Marketing-Zustand VOR der Anfrage — beim Erfassen gespeichert, beim Rückzug wiederhergestellt, danach geleert. Werte wie `MarketingConsentStatus__c` (gemessen): `Keine_Einwilligung`/`Einwilligung_erteilt`/`Einwilligung_widerrufen`/`Einwilligung_abgelaufen`; leer = kein Vorzustand dokumentiert. `trackHistory=false`; **kein Layout-Item** (internes Buchungsfeld, DPO-Liste zeigt es nicht) | AK6 |

Naming-Konvention: `Loeschanfrage_*` für die Anfrage, `Loeschung_*` für die Ausführung —
beide folgen der repo-Domäne (bestehende Felder wie `Rueckruf_Zeitfenster__c`).
Label/deutsche Beschriftung im XML; API-Name ohne Umlaute (Haus-Konvention).

**Formel-Feld-Hinweis:** `Loeschanfrage_Faellig_am__c` ist ein Text-/Datums-Formelfeld —
kein `<length>` (deploy-verifiziert, SCRUM-394). Formula-Felder sind read-only; sie erben
keine Edit-FLS.

### 2. Trigger + Handler — `force-app/main/default/triggers/` + `classes/`

- `ContactLoeschanfrageTrigger.trigger` (+meta): `on Contact (after insert, after update)`.
- `ContactLoeschanfrageHandler.cls` (+meta): Kapselt die Logik.

Verhalten (Zustandsautomat, siehe ADR-5 + ADR-7):
- **Erfassen (AK1+AK2):** wird `Loeschanfrage_Datum__c` zum ersten Mal gesetzt (old=leer,
  new=gesetzt) → Status auf `Offen` setzen, **Rev 2:** den aktuellen Consent-Zustand in
  `Loeschanfrage_Consent_Vorher__c` sichern **und** `MarketingConsentStatus__c =
  'Einwilligung_widerrufen'` (Marketing-Ausschluss, sofort — „ab diesem Zeitpunkt").
- **Rückzug (AK6 + O-4):** Status wechselt auf `Zurueckgezogen` → `Rueckzug_Datum__c = today`,
  `Rueckzug_Benutzer__c = UserInfo.getUserId()`. **Rev 2/O-4 — Consent-Restore:**
  `MarketingConsentStatus__c` = gespeicherter Wert aus `Loeschanfrage_Consent_Vorher__c`
  (leer → Feld löschen; **keine** neue Einwilligung, kein Datum/Quelle fälschen), danach
  `Consent_Vorher__c` leeren. Der Wechsel läuft als System-Änderung: `SYSTEM_RESTORE`/
  `SYSTEM_CHANGE`-Flags (ADR-7) um die DML, der 531-Trigger loggt den Wechsel in
  `MarketingConsentLog__c` (`Change_Type='Automatisch'`). **Wächter:** Rückzug nur erlaubt, wenn
  `Faellig_am__c > today` (sonst Ablehnung via Validierungsregel/Fehler — nach Fristende ist
  nicht mehr zurückziehbar; restoration läuft damit immer VOR der Anonymisierung).
- **Validierungsregel** `Contact.Loeschanfrage_Validierung.validationRule-meta.xml`:
  (a) wenn eine Anfrage aktiv ist (`Datum` gesetzt, Status `Offen`), dann darf `Datum` nicht
  leer sein; (b) `Zurueckgezogen` nur wenn nicht bereits fällig/ gelöscht. (Ersetzt
  plattform-seitiges `required`.)

### 3. Batch + Scheduler — `force-app/main/default/classes/`

- `ContactErasureBatch.cls` (+meta): `without sharing`, `Database.Batchable<SObject>` +
  `Database.Stateful`. QueryLocator über **nur** die relevanten Kontakte:
  `WHERE Loeschanfrage_Status__c = 'Offen' AND Loeschanfrage_Datum__c != null AND
  Loeschanfrage_Faellig_am__c <= TODAY`. 200er-Chunks, kurze DML-Transaction je Chunk,
  **kein SELECT/DML im Loop** (Haus-Pattern SCRUM-388).
  - Pro fälligem Kontakt: offene-Case-Prüfung (`Case.ContactId IN :contactIds AND IsClosed=false`)
    + offene-Deal-Prüfung **über `OpportunityContactRole`** (ADR-4, Rev 2): ein bulk-Query
    `SELECT OpportunityId FROM OpportunityContactRole WHERE ContactId IN :contactIds AND
    Opportunity.IsClosed = false`, Gruppierung im Speicher — kein SOQL im Loop. Kontakt ohne OCR-Zeile
    hat keinen Deal-Blocker (bewusste, enge Lesart des Users).
    - **blockiert** → Chunk-Überspringen + Owner-Benachrichtigung (siehe unten), Status bleibt `Offen`.
    - **nicht blockiert** → PII-Felder anonymisieren (ADR-3), `Status=Geloescht`,
      `Loeschung_Ausgefuehrt_Am__c = now()`, `Loeschanfrage_Prozess__c = 'Automatisch'`.
  - **Idempotenz:** Status wird in der Query mitgelesen + verglichen; zweiter Lauf ohne
    Datenänderung toucht 0 Kontakte.
  - **Keine PII in Logs/Feldern:** der Batch darf alte Werte **nirgends** schreiben oder
    debuggen (AK5). Nur Metadaten (Daten, Prozess) werden gesetzt.
- `ContactErasureScheduler.cls` (+meta): `global ... implements Schedulable`, startet nur den
  Batch. **Org-Schritt:** `System.schedule('SCRUM-544 ContactErasure', '0 0 1 * * ?', new
  ContactErasureScheduler());` — wird NICHT per Deploy angelegt (siehe Org-Schritt-Tabelle).

**Owner-Benachrichtigung (AK4):** Vorschlag **E-Mail an den Kontoinhaber** via
`Messaging.SingleEmailMessage` (oder Email Alert), sobald eine Anfrage fällig + blockiert ist.
**Deduplikation:** Benachrichtigung **einmal pro blockierter Anfrage**, nicht täglich —
Mechanismus (Marker-Feld vs. bestehende-E-Mail-Prüfung vs. Task-Vorhandensein) überlässt der
Developer, die Anforderung „kein Tages-Spam" ist verbindlich. **Regel-Frequenz (Rev 2,
User-entschieden O-4/24842): einmal bei Fristablauf, danach wöchentlich**, bis die Sperre wegfällt — merge-Stand entspricht (`NOTIFICATION_INTERVAL_DAYS = 7`, Dedup über
`Loeschanfrage_Benachrichtigung_Zuletzt__c`). Alternative (Task statt E-Mail) bleibt
Architekt/Developer-Spielraum.

### 4. Permission Sets — `force-app/main/default/permissionsets/`

Haus-Pattern SCRUM-388 (`<Feature>` read + `<Feature>_Write` read+edit), `hasActivationRequired=false`:

- `SCRUM544_Loeschanfrage.permissionset-meta.xml` — **read** auf alle 8 neuen Contact-Felder
  (Rev 2: inkl. `Loeschanfrage_Consent_Vorher__c`; + `MarketingConsentStatus__c` read, falls die
  Listen das brauchen). Für Service/Vertrieb/DPO-Sicht.
- `SCRUM544_Loeschanfrage_Write.permissionset-meta.xml` — **read+edit** auf die anfragebezogenen
  Felder (`Datum`, `Status`, `Rueckzug_*`, **Rev 2: `Loeschanfrage_Consent_Vorher__c`** — der
  Handler schreibt dieses Feld im Erfassen- und Rückzug-Pfad; Trigger-/Handler-DML läuft im
  handelnden Benutzer-FLS-Modus, gemessen SCRUM-505/459). Für Erfassen/Rückzug (Service/Vertrieb).

**FLS-System-Pfad (wichtig, gemessen SCRUM-505/459):** Trigger- und Batch-DML läuft im
**handelnden Benutzer-FLS-Modus**. Daher muss das `_Write`-PS Zugriffsrechte gewähren auf
genau die Felder, die die Automation schreibt — inklusive `MarketingConsentStatus__c`
(SCRUM-531-Feld). Für den Batch-Pfad: `SCRUM531_MarketingConsent_System` (existiert in Org)
**wiederverwenden** bzw. dem Lauf-User granten; **nicht** ein zweites Consent-PS erfinden.
Alle drei Pfade (Scheduler-User, trigger-Kontext, Batch-Runner) mit Schreib-FLS designen.

**PS-Zuweisung ist Org-Schritt** (PermissionSetAssignment = Daten, nicht Metadata): zuweisende
Benutzer/Gruppen für Service, Vertrieb, DPO benennt PO/DevOps (Offener Punkt O-5).

### 5. Reports für den DPO — `force-app/main/default/reports/`

Report-Typ **`ContactList`** (in Org verifiziert; Org-Scope-Wert = `organization`). Spalten
**niemals raten** — via `sf api request rest /services/data/v62.0/analytics/reportTypes/ContactList`
erheben (Haus-Regel describe-first §6).

- `SCRUM-544_Offene_Loeschanfragen.report`: Filter `Status = Offen`; Spalten Kontakt, Account,
  Owner, `Loeschanfrage_Datum__c`, `Loeschanfrage_Faellig_am__c`; Sortierung nach Fälligkeit.
  **Scope = `organization`** (DPO sieht alle, unabhängig vom Besitz).
- `SCRUM-544_Loeschungen_12Monate.report`: Filter `Status = Geloescht` AND
  `Loeschung_Ausgefuehrt_Am__c >= LAST_N_MONTHS:12`; Spalten Kontakt, Account, Eingangsdatum,
  Ausführungsdatum, Prozess. Scope = `organization`.

**Report-Level-Sharing** („wer darf öffnen") ist **nicht** in der Quelle → Org-Schritt
(Report-Ordner-Freigabe an DPO/ relevanten Nutzerkreis). Reports respektieren die FLS des
laufenden Benutzers: ohne PS sieht niemand die Anfragedaten (konsistent mit AK8).

---

## Architektur-Entscheidungen (ADR)

1. **Apex (schedulierter Batch) statt Flow** für Frist-Überwachung + Anonymisierung.
   Begründung: Haus-Default „Apex over Flow" bei nicht-trivialer Logik; Flow hat wiederholt
   Deploy-/Schema-Validierungsprobleme verursacht. Der Prozess hat Zeitsteuerung (30 Tage),
   Block-Prüfung, Retry, Benachrichtigung und Bulkverarbeitung — das ist Batch-Apex-Terrain.
   Das house `AccountReactivationBatch`/`Scheduler` (SCRUM-388) ist 1:1 das Vorbild
   (`without sharing`, QueryLocator, Chunks, Idempotenz, `_Write`-PS). **Kein Flow für die
   Kernlogik.** Ein einfacher Flow für „Feld sichtbar/unsichtbar" wäre denkbar, verzichtet aber
   auf die nötigste Zustandslogik → ebenfalls Apex.

2. **Marketing-Ausschluss über das vorhandene `MarketingConsentStatus__c` (SCRUM-531), nicht
   ein paralleles Feld.** Zwei Wahrheitsquellen für „marketingfähig?" wären ein Compliance-Risiko.
   Wert `Einwilligung_widerrufen` passt semantisch. **Cross-Ticket-FLS-Abhängigkeit:** das
   Schreiben dieses Feldes braucht dessen FLS (SCRUM-531 `_System`/`_Write`) — wiederverwenden.
   **Cross-Cloud-Flag (PO-Auftrag):** falls Marketing Cloud/Account Engagement angeschlossen ist,
   muss der Ausschluss dort gespiegelt werden. In dieser Org **nicht verifiziert** (Architekt hat
   keinen Setup-App-Zugriff) → Offener Punkt O-3, Owner @devops-agent/@po-agent.

3. **Anonymisierung = Überschreiben der PII-Felder**, nicht Löschen des Kontakts und nicht
   FLS-Sperre. Begründung: (a) der Kontakt muss mit Fällen/Deals/Activities erhalten bleiben
   (PO) → record deletion scheidet aus; (b) FLS ist pro Profil/PS, **nicht pro Record** →
   „dieses Feld für diesen Kontakt unlesbar" geht bauartbedingt nicht. Therefore: Werte durch
   Nicht-PII ersetzen. **Mechanik (Rev 2, User-entschieden O-1/24842):** blank (null) für alle
   Felder, die es zulassen — Email, Phones, Address-Komponenten, Birthdate, FirstName **und die
   Rev-2-Ergänzung** `Title`, `Description`, `Firmen_Telefonnummer__c`, `Additional_Comment__c`,
   `Detailed_Comment__c` (alle gemessen nillable); Freitext-Felder werden **geleert, nicht
   inhaltlich geprüft**. **Placeholder** nur wo ein Feld required ist (`LastName`): exakter
   String **„Gelöscht"** (User-wörtlich, 24842) — **Änderung gegen den merge-Stand:** die
   implementierte Konstante `GELÖSCHT` (ALL-CAPS) ist auf `Gelöscht` umzustellen
   (`ContactErasureBatch`-Konstante + Regressionstest-Assert). **Finale PII-Liste = 25 Felder**
   (Rev-1-Baseline 20 + 5 ergänzt); O-1 ist damit durch den User entschieden, nicht offen.

4. **„offen" = Standard-`IsClosed=false`** auf Case und Opportunity (beide Felder in Org
   vorhanden, gemessen). Case: `ContactId = <Kontakt> AND IsClosed=false`. Das ist die
   plattform-native, testbare Definition — keine erfundene Status-Liste.
   **Deal-Zuordnung (Rev 2, User-Entscheidung O-2/24842): eng über `OpportunityContactRole`** —
   blockierend ist nur ein offener Deal, an dem der Kontakt über OCR beteiligt ist
   (`Opportunity.IsClosed=false` über die OCR-Relationship). **Nicht account-basiert** — die in
   Rev 1 implementierte account-weite Lesart (`AccountId IN :accountIds`) ist umzustellen.
   User-Begründung: account-basiert würde die Löschung bei aktiven Kunden praktisch nie
   ausgeführt. Folge für Tests: `ac4b_faelligMitOffenerChanceAufAccount_verschoben` kippt auf
   OCR-Beteiligung + Negativ-Fall (gleicher Account, andere Chance, Kontakt ohne OCR →
   nicht blockiert).

5. **Zustandsautomat über `Loeschanfrage_Status__c`** (leer → Offen → {Zurueckgezogen | Geloescht}).
   „Blockiert" ist **kein** eigener Status: eine blockierte Anfrage bleibt `Offen` mit
   überfälliger Fälligkeit; der Owner wird benachrichtigt, die DPO-Liste zeigt sie mit
   überfälliger Fälligkeit. Das hält den Status klein und die DPO-Liste aussagekräftig.

6. **FLS via Permission Set, nie Profil-Edit** (Haus-Default + PO-Vorgabe „kein Impact auf
   bestehende Profile"). **AK8-Tension (ehrlich dokumentiert):** Ein PS kann Rechte nur
   *gewähren*, nie *entziehen*. „Nutzer ohne PS sehen die Anfragedaten nicht" ist nur
   erfüllbar, wenn die Standard-Profile die neuen Felder **nicht** gewähren. Neue, nicht
   required angelegte Contact-Felder sind im Haus-Verständnis ohne PS-Zuweisung für alle
   unsichtbar — das ist aber **nicht universally garantiert** (Skill: „FLS default of new
   fields never predictable"). **Verpflichtender Nachweis:** der Developer liefert eine
   **falsifizierbaren `@isTest`-Negativ-Sonde** (runAs ein Nutzer ohne `SCRUM544_Loeschanfrage`,
   assert `getDescribe().isAccessible()==false` auf ein Anfragedatum-Feld). Schlägt die Sonde
   fehl ( Profil gewährt), ist AK8 bauartbedingt verletzend → Eskalation an PO/User
   (Muster SCRUM-467: Beweis nennen, Lösungen anbieten, Story nicht allein wegdesignen).

7. **Rev 2/O-4 — Consent-Restore beim Rückzug, mit scoped Bypass im 531-Guard.** Der User
   hat entschieden: der Rückzug stellt den Marketing-Zustand von **vor der Anfrage** wieder
   her — **keine neue Einwilligung**, kein gefälschtes Datum/Quelle; der Wechsel wird im
   `MarketingConsentLog__c` (SCRUM-531) protokolliert. **Mechanik:** (a) beim Erfassen
   speichert der Handler den aktuellen Consent-Wert in `Loeschanfrage_Consent_Vorher__c`
   (deterministisch — Log-Derivation über `Old_Status__c` wäre brüchig, weil
   `Loeschanfrage_Datum__c` rückdatiert sein kann und die Log-Zeile nicht eindeutig
   identifizierbar ist); (b) beim Rückzug setzt der Handler `MarketingConsentStatus__c` auf
   den gespeicherten Wert (leer → löschen) und leert das Speicher-Feld; (c) **Cross-Ticket-
   Änderung an SCRUM-531 (⚠️):** `MarketingConsentLogHandler.guardRegrant` blockiert die
   Rückkehr auf `Einwilligung_erteilt` aus `widerrufen`/`abgelaufen` ohne neues Datum+Quelle
   (gemessen am Repo-Stand; `SYSTEM_CHANGE` steuert nur `Change_Type__c`, **nicht** den Guard).
   Da der User kein neues Datum/Quelle erlaubt, bekommt der Handler ein transaction-lokales
   Flag `SYSTEM_RESTORE` (Muster: `SYSTEM_CHANGE`, dasselbe Feld-Set), das `guardRegrant`
   für die Dauer des Restore-DML überspringt; `SYSTEM_CHANGE=true` markiert den Log-Eintrag
   als `Automatisch`. Beide Flags in `finally` zurücksetzen. **Begründung des Eingriffs:**
   der Guard schützt vor manueller Wieder-Erteilung ohne neue Evidence (AC5/531) — ein
   systeminitiierter DSGVO-Rückzug-Restore ist kein Repeat-Grant; ohne Bypass wäre O-4
   nicht implementierbar. **Test-Pflicht:** die 531-Guard-Tests (`SCRUM531MarketingConsentTest`)
   müssen mit Flag=false unverändert grün bleiben; ein neuer 544-Test beweist den Restore
   (Vorzustand erteilt → Rückzug → erteilt wiederhergestellt + Log-Zeile Automatisch).
   **Known Limitation (bewusste Vereinfachung):** Wird der Consent zwischen Anfrage und
   Rückzug legitimate geändert (neues Datum+Source), überschreibt der Restore den
   Zwischenzustand — literal der User-Regel „Zustand von vor der Anfrage wiederherstellen"
   folgend; im Design-Diskussionsspielraum notiert, nicht separat escalated (Edge Case im
   30-Tage-Fenster, Guard macht legitimate Re-Grants ohnehin schwer).

---

## ⚠️ Relevante Befunde (Repo-/Org-Analyse)

- **Feldhistorie/Audit-Trail (AK5 „alte Werte nirgends"):** `FieldHistoryArchive` ist in
  Test-Org nicht abfragbar → Indiz, dass Field-History-Tracking **aus** ist. Das ist aber ein
  Indiz, **kein Beweis**. Vorbedingung **P-1**: vor Aktivierung des Löschprozesses in
  Setup → Object Manager → Contact → Feldhistorie für die zu anonymisierenden PII-Felder
  **geprüft/ausschalten** + Field-Audit-Trail erfasst diese Felder **nicht**. Falls Historie
   für PII-Felder **an** ist: das Überschreiben würde alte Werte in der Historie hinterlegen
  und AK5 verletzen. **Abschalten ist destruktiv** (verwirft vorhandene Historie) →
  User-/PO-Freigabe nötig, nicht stillschweigend. Owner: @devops-agent (Verifikation +
  Read-back), Freigabe bei Deaktivierung: @po-agent/@user.
- **Cross-Ticket-FLS (SCRUM-531):** `MarketingConsentStatus__c`-FLS gehört SCRUM-531
  (`_Read`/`_System`/`_Write` existieren in Org, aber **nicht** im aktuellen Repo-Checkout —
  der geteilte Checkout ist stale). Dieser Entwurf **ändert** SCRUM-531-FLS nicht, er
  **verwendet** sie. Developer/DevOps vor Merge sicherstellen, dass SCRUM-531-Metadaten auf
  `master`/Prod vorhanden sind (Prod-Drift-Gate).
- **Scheduler ist Laufzeit, nicht Metadata:** der Cron-Eintrag entsteht nur durch
  `System.schedule` in der Org. Ohne diesen Org-Schritt ist der Code deployed, läuft aber
  nie. → Org-Schritt-Tabelle, Owner @devops-agent.

---

## Org-Setup-Schritte (nicht per Deploy — Read-back Pflicht)

| # | Schritt | Owner | Read-back / Beweis |
|---|---|---|---|
| S1 | `System.schedule('SCRUM-544 ContactErasure', '<cron>', new ContactErasureScheduler())` | @devops-agent | `SELECT CronExpression FROM CronTrigger` zeigt den Eintrag |
| S2 | Feldhistorie für PII-Felder prüfen/deaktivieren + Field-Audit-Trail-Check (P-1) — **Rev 2: Check erstreckt sich um die 5 ergänzten Felder** (`Title`, `Description`, `Firmen_Telefonnummer__c`, `Additional_Comment__c`, `Detailed_Comment__c`) | Test-Org: @developer-agent (AGENTS.md-Routing, PO 24828); Prod-Äquivalent im Release-Block @devops-agent (Freigabe @po-agent/@user bei Deaktivierung) | Setup-Read-back; keine `FieldHistoryArchive`-Einträge mit alten Werten nach testlöschung; behavioural-Probe `ContactHistory` deckt alle 25 Felder ab |
| S3 | PS `SCRUM544_Loeschanfrage` + `_Write` (+ ggf. `SCRUM531_MarketingConsent_System`) zuweisende Benutzer zuweisen | @devops-agent (Benutzer nennt PO) | `SELECT Assignee.Username FROM PermissionSetAssignment WHERE PermissionSet.Name IN (...)` |
| S4 | Report-Ordner-Freigabe (DPO/Nutzerkreis) für die beiden Reports | @devops-agent | Report öffnet für DPO-Nutzer |
| S5 | (falls O-3 zutrifft) Marketing-Ausschluss in Marketing Cloud spiegeln | @devops-agent/@po-agent | Cross-Cloud-Nachweis |

---

## Offene Punkte (blockieren die Implementierung NICHT, müssen vor Test geklärt sein)

- [x] **O-1 (PO/DPO) — ENTSCHIEDEN (User, 24842):** PII-Liste = Rev-1-Baseline (20 Felder)
  **ergänzt um** `Firmen_Telefonnummer__c`, `Additional_Comment__c`, `Detailed_Comment__c`,
  `Description`, `Title` (25 gesamt). Freitext-Felder werden geleert, nicht inhaltlich
  geprüft. `LastName`-Placeholder: exakter String **„Gelöscht"** (Umstellung von der
  merge-Stand-Konstante `GELÖSCHT` — siehe ADR-3 Rev 2).
- [x] **O-2 (PO) — ENTSCHIEDEN (User, 24842): NICHT account-basiert.** Blockierend ist nur
  ein offener Deal, an dem der Kontakt über `OpportunityContactRole` beteiligt ist, plus ein
  offener Case mit `Case.ContactId` = Kontakt. Die merge-Stand account-weite Logik ist
  umzustellen (ADR-4 Rev 2).
- [ ] **O-3 (PO/DevOps):** Marketing Cloud/Account Engagement angeschlossen? Falls ja, muss der
  Ausschluss gespiegelt werden (Cross-Cloud). In dieser Org nicht verifiziert.
- [x] **O-4 (PO/User) — ENTSCHIEDEN (User, 24842):** Ja — der Rückzug stellt den
  Marketing-Zustand von vor der Anfrage wieder her (KEINE neue Einwilligung; Implementierung
  + 531-Guard-Bypass siehe ADR-7), der Wechsel wird im `MarketingConsentLog__c` protokolliert.
  Benachrichtigungs-Frequenz: **einmal bei Fristablauf, danach wöchentlich**, bis die Sperre
  wegfällt — deckt sich mit dem merge-Stand (`NOTIFICATION_INTERVAL_DAYS = 7` +
  `Loeschanfrage_Benachrichtigung_Zuletzt__c`-Dedup-Marker); keine Code-Änderung an der
  Benachrichtigung nötig, nur die Ak4-Regression gegen die neue OCR-Blocker-Logik.
- [ ] **O-5 (PO/DevOps):** Welche konkreten Benutzer/Gruppen erhalten welches PS (Service,
  Vertrieb, DPO)?

---

## governor-limit / Bulk-Risiken + Mitigation

- **SOQL im Loop:** vermieden via QueryLocator + Aggregat-Prüfung pro Chunk (1 Case-Count +
  1 Opp-Count je Kontakt, aber in Chunk-Transaction gebündelt). Bei hohem Volumen:
  `Aggregate`-SOQL statt Liste, 200er-Chunks.
- **Benachrichtigung:** `Messaging.sendEmail` sammelt, ein Sendepunkt pro Chunk (nicht pro
  Rekord Einzelfall).
- **Trigger-Rekursion:** `after update`Handler setzt nur eigene Steuerfelder + Consent-Feld;
  Recursion-Guard/`isExecuting`-Muster wie `LastRealContactDateTrigger` prüfen.
- **30-Tage-Frist:** Formula `+30` ist kalenderbasiert; Batch vergleicht mit `TODAY` —
  keine Zeitzone-Falle (reine Datumsfelder).

---

## Testabdeckung (PR-Gate, nicht Bonus)

- **Apex-Test-Klasse** `ContactErasureBatchTest` (+ FLS-Negativ-Sonde aus ADR-6):
  Erfassen→Status/Fälligkeit; Marketing-Ausschluss gesetzt; fällig+frei→anonymisiert+Kontakt
  bleibt; fällig+blockiert→verschoben+Benachrichtigung; Rückzug<30 Tage→erfasst+keine
  Löschung; Rückzug nach Frist→abgelehnt; Idempotenz (2. Lauf toucht 0). **Negativ-Sonde
  (AK8)** als falsifizierbarer `runAs`-Test.
- **E2E/Playwright-Spec** für die DPO-Listen (AK7) — Form `SCRUM-378_lead-nachfassliste.spec.ts`.
- „Deployed + Live-Run zeigt X" ist **Beweis, kein Test** — bei fehlender Testabdeckung PR
  zurückweisen (approved-against-criteria, SCRUM-359).

---

*Ende Build-Spec. Implementation: developer-agent. Org-Schritte: devops-agent. Klärungen: po-agent.*
