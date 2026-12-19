# SCRUM-544 — Architektur-Design: DSGVO-Löschprozess am Kontakt (freigegeben)

**Autor:** architect-agent · 2026-12-19 · Survey-Basis `origin/master` @ d3f750f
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
| PII-Felder am Contact | `FirstName`, `LastName`, `Email`, `Phone`, `MobilePhone`, `HomePhone`, `OtherPhone`, `AssistantPhone`, `Fax`, `Mailing{Street,City,State,PostalCode,Country}`, `Other{Street,City,State,PostalCode,Country}`, `Birthdate` | Anonymisierungs-Liste (ADR-3); exakte Liste „und Ähnliches" = DPO-Entscheidung (Offener Punkt O-1) |
| Bestehende Löschr-/DSGVO-Felder | keine (`grep` repo + describe org) | neue Felder, keine Kollision |
| Marketing-Ausschluss | `MarketingConsentStatus__c` (Picklist) vorhanden, Werte u. a. `Einwilligung_widerrufen`; FLS über SCRUM-531 (`SCRUM531_MarketingConsent_Read/_System/_Write`) | **wiederverwenden, nicht neu bauen** (ADR-2); Cross-Ticket-FLS-Abhängigkeit |
| „offen" Case | Standard-`IsClosed` (boolean) vorhanden; Status = New/Working/Escalated/Closed | offen = `IsClosed=false` (ADR-4) |
| „offen" Deal | Standard-`IsClosed` + `IsWon` vorhanden; StageName incl. Closed Won/Lost | offen = `IsClosed=false`; **Zuordnung Kontakt↔Opportunity klären** (Offener Punkt O-2) |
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

Naming-Konvention: `Loeschanfrage_*` für die Anfrage, `Loeschung_*` für die Ausführung —
beide folgen der repo-Domäne (bestehende Felder wie `Rueckruf_Zeitfenster__c`).
Label/deutsche Beschriftung im XML; API-Name ohne Umlaute (Haus-Konvention).

**Formel-Feld-Hinweis:** `Loeschanfrage_Faellig_am__c` ist ein Text-/Datums-Formelfeld —
kein `<length>` (deploy-verifiziert, SCRUM-394). Formula-Felder sind read-only; sie erben
keine Edit-FLS.

### 2. Trigger + Handler — `force-app/main/default/triggers/` + `classes/`

- `ContactLoeschanfrageTrigger.trigger` (+meta): `on Contact (after insert, after update)`.
- `ContactLoeschanfrageHandler.cls` (+meta): Kapselt die Logik.

Verhalten (Zustandsautomat, siehe ADR-5):
- **Erfassen (AK1+AK2):** wird `Loeschanfrage_Datum__c` zum ersten Mal gesetzt (old=leer,
  new=gesetzt) → Status auf `Offen` setzen **und** `MarketingConsentStatus__c =
  'Einwilligung_widerrufen'` (Marketing-Ausschluss, sofort — „ab diesem Zeitpunkt").
- **Rückzug (AK6):** Status wechselt auf `Zurueckgezogen` → `Rueckzug_Datum__c = today`,
  `Rueckzug_Benutzer__c = UserInfo.getUserId()`. **Wächter:** Rückzug nur erlaubt, wenn
  `Faellig_am__c > today` (sonst Ablehnung via Validierungsregel/Fehler — nach Fristende ist
  nicht mehr zurückziehbar).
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
  - Pro fälligem Kontakt: offene-Case-Prüfung + offene-Deal-Prüfung (ADR-4).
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
Developer, die Anforderung „kein Tages-Spam" ist verbindlich. **Regel-Frequenz = Offener Punkt
O-4 (PO).** Alternative (Task statt E-Mail) im Design-Diskussionsspielraum, Entscheidung
Architekt/Developer vor Implementierung.

### 4. Permission Sets — `force-app/main/default/permissionsets/`

Haus-Pattern SCRUM-388 (`<Feature>` read + `<Feature>_Write` read+edit), `hasActivationRequired=false`:

- `SCRUM544_Loeschanfrage.permissionset-meta.xml` — **read** auf alle 7 neuen Contact-Felder
  (+ `MarketingConsentStatus__c` read, falls die Listen das brauchen). Für Service/Vertrieb/DPO-Sicht.
- `SCRUM544_Loeschanfrage_Write.permissionset-meta.xml` — **read+edit** auf die anfragebezogenen
  Felder (`Datum`, `Status`, `Rueckzug_*`). Für Erfassen/Rückzug (Service/Vertrieb).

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
   Nicht-PII ersetzen. **Mechanik:** blank (null) wo das Platform erlaubt (Email, Phones,
   Address-Komponenten, Birthdate, FirstName); **Placeholder** wo ein Feld required ist
   (`LastName`) — Placeholder-Konvention (z. B. „GELÖSCHT"/„anonymisiert") = DPO-Entscheidung
   (O-1). **Exakte PII-Feldliste** („Name, E-Mail, Telefon, Adresse **und Ähnliches**") =
   DPO-/PO-Bestätigung vor Test (O-1) — nicht vom Architekten raten.

4. **„offen" = Standard-`IsClosed=false`** auf Case und Opportunity (beide Felder in Org
   vorhanden, gemessen). Case: `ContactId = <Kontakt> AND IsClosed=false`. Das ist die
   plattform-native, testbare Definition — keine erfundene Status-Liste. **Deal-Zuordnung**
   (Account-weit vs. OpportunityContactRole) = Offener Punkt O-2.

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
| S2 | Feldhistorie für PII-Felder prüfen/deaktivieren + Field-Audit-Trail-Check (P-1) | @devops-agent (Freigabe @po-agent/@user bei Deaktivierung) | Setup-Read-back; keine `FieldHistoryArchive`-Einträge mit alten Werten nach testlöschung |
| S3 | PS `SCRUM544_Loeschanfrage` + `_Write` (+ ggf. `SCRUM531_MarketingConsent_System`) zuweisende Benutzer zuweisen | @devops-agent (Benutzer nennt PO) | `SELECT Assignee.Username FROM PermissionSetAssignment WHERE PermissionSet.Name IN (...)` |
| S4 | Report-Ordner-Freigabe (DPO/Nutzerkreis) für die beiden Reports | @devops-agent | Report öffnet für DPO-Nutzer |
| S5 | (falls O-3 zutrifft) Marketing-Ausschluss in Marketing Cloud spiegeln | @devops-agent/@po-agent | Cross-Cloud-Nachweis |

---

## Offene Punkte (blockieren die Implementierung NICHT, müssen vor Test geklärt sein)

- [ ] **O-1 (PO/DPO):** Exakte Liste der zu anonymisierenden „personenbezogenen Daten … und
  Ähnliches" (Birthdate? Title? Additional_Comment__c/Detailed_Comment__c — Freitext?) +
  Placeholder-Konvention für required-Felder (`LastName`). *Empfehlung Default:* die gemessene
  Kernliste (Name, E-Mail, alle Phone-Felder, Mailing-/Other-Adresse, Birthdate).
- [ ] **O-2 (PO):** „Offener Deal" für einen Kontakt — über den **Account** des Kontakts
  (alle Opportunities, `IsClosed=false`) oder über **OpportunityContactRole** (Kontakt direkt
  beteiligt)? *Empfehlung:* Account-bezogen (breiter, für Compliance sicherer), aber
  Über-Blockung trade-off bestätigen.
- [ ] **O-3 (PO/DevOps):** Marketing Cloud/Account Engagement angeschlossen? Falls ja, muss der
  Ausschluss gespiegelt werden (Cross-Cloud). In dieser Org nicht verifiziert.
- [ ] **O-4 (PO):** Soll ein Rückzug den Marketing-Ausschluss (`MarketingConsentStatus__c`)
  zurücknehmen, oder bleibt der Ausschluss bestehen? (AK6 sagt nur „keine Löschung".)
  + Owner-Benachrichtigungs-Frequenz (einmal vs. wiederkehrend).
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
