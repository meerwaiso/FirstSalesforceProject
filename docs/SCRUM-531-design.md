# SCRUM-531 — Architektur-Design: Marketing Consent on Contact

Status: freigegeben für Implementierung (Offener Punkt M1/M2 siehe Ende — blockieren den Grundbau NICHT)
Spec-Quelle: docs/SCRUM-531-design.md (diese Datei) ist autoritativ, nicht der Jira-Kommentar.
Repo-Stand des Surveys: origin/master b0932be. Org-Messungen: Test-Org 2026-12-15 (sf CLI).

## Ziel

Jeder Contact trägt einen strukturierten Marketing-Einwilligungsstatus (4-stufig) mit Datum und Quelle,
läuft nach 24 Monaten automatisch in "abgelaufen", Widerrufsschutz + lückenloser Audit-Trail sind erzwungen,
und Marketing sieht eine nach Owner gruppierte Liste der in 30 Tagen ablaufenden Einwilligungen.

## Befund vorab (Org-Messung, wie vom PO gefordert)

- `NewsletterConsent__c = true` auf **4 von 696** Contacts; alle 4 tragen auch `ConsentDate__c`.
  → Count > 0: **Migrationsentscheidung liegt beim PO** (Optionen unten, Abschnitt "SCRUM-359").
- Die alte PS `SCRUM359_NewsletterConsent` (Edit auf beide alte Felder) ist in Test-Org nur an
  `devops-agent` zugewiesen. Prod-Zuweisungen können nicht gemessen werden (Architect deployt/fragt Prod nicht an);
  DevOps prüft das zum Releasezeitpunkt.
- Keine Namens-Kollisionen für die neuen Felder (Org-Describe Contact: 88 Felder, nur die beiden alten
  Consent-Felder vorhanden).

## Datenmodell (alle auf Contact, Standard-Objekt)

| API-Name | Typ | Details |
|---|---|---|
| `MarketingConsentStatus__c` | Picklist | Default `Keine_Einwilligung`. Werte (Label/API): Keine Einwilligung/`Keine_Einwilligung`, Einwilligung erteilt/`Einwilligung_erteilt`, Einwilligung widerrufen/`Einwilligung_widerrufen`, Einwilligung abgelaufen/`Einwilligung_abgelaufen` |
| `MarketingConsentDate__c` | Date | required=false, trackHistory=false |
| `MarketingConsentSource__c` | Picklist | Web-Formular/`Web_Formular`, Veranstaltung/`Veranstaltung`, Telefonat/`Telefonat`, Schriftlich/`Schriftlich` |
| `MarketingConsentExpiresOn__c` | Formula (Date) | `IF(ISBLANK(MarketingConsentDate__c), null, ADDMONTHS(MarketingConsentDate__c, 24))` — ADDMONTHS ist die offizielle Formula-Funktion (die ursprüngliche Design-Schreibweise `.addMonths(24)` war Apex-Dot-Syntax und gilt NICHT in Formeln; in der Implementierung korrigiert). Leer ohne Datum. trackTrending=false, required=false |
| `MarketingConsent_Expiring_30D__c` | Formula (Checkbox) | `AND(NOT(ISBLANK(MarketingConsentExpiresOn__c)), MarketingConsentExpiresOn__c >= TODAY(), MarketingConsentExpiresOn__c - TODAY() <= 30)` — Report-Gate für AC7. Hausregel 467/520: keine relativen Datumsfilter in Reports; Boolean-Gate-Feld ist das Hausmuster (Offer_Expiring_14D__c / Renewal_Due_90D__c). Systemberechnet, read-only |

Labels deutsch (Hauskonvention SCRUM-359: "Newsletter-Einwilligung"/"Einwilligung am"); die AC- englischen
Zustandsnamen mappen 1:1 auf die obigen Werte.

### Audit-Objekt `MarketingConsentLog__c` (neu)

Hausmuster: SalesDepartureHandover__c (SCRUM-483) — Lookup-basiertes Trail-Objekt mit _Read/_System-PS.

| API-Name | Typ | Details |
|---|---|---|
| `Contact__c` | Lookup(Contact) | required=false + SetNull (in der Implementierungs-Review korrigiert): required=true würde Contact-Löschungen blockieren (ein Pflicht-Feld kann nicht genullt werden) — Audit-Zeilen dürfen das Löschrecht nicht sperren; optional erhält die Log-Zeile die Löschung über (Contact__c → null). Trigger setzt das Feld immer; Write/System-PS tragen die FLS-Einträge |
| `Old_Status__c` | Text(40) | leer bei Erstvergabe |
| `New_Status__c` | Text(40) | |
| `Change_Type__c` | Picklist | `Manuell` / `Automatisch`, default `Manuell` |

Who/When = `CreatedById`/`CreatedDate` der Log-Zeile. Bei `Automatisch`-Zeilen ist CreatedById der User,
unter dem der Schedule läuft (Test-Org: CLI-User; Prod: Integrations-User) — im Release-Notizestext benennen.
OWD des Objekts: **Public Read Only** (interner Audit-Traffic lesbar für alle internen User, schreiben nur
Trigger/Batch). Lookup statt Master-Detail, damit der Audit-Eintrag Contact-Löschungen überlebt.
Kein Sharing-Modell-Change an bestehenden Objekten.

## Mechanismen

### 1. Trigger `MarketingConsentTrigger` (after update/insert + before update, ein Handler)

- **Audit (AC6):** Bei Statuswechsel (old ≠ new) eine Log-Zeile schreiben. Ausgenommen: old = leer UND
  new = `Keine_Einwilligung` (Go-Live-Backfill darf 696 Leerzeilen nicht als Änderungen loggen).
  Insert mit non-leerem Status → Log-Zeile (old leer) — so ist auch eine spätere Migration traceable.
- **Wechsel-Art (AC6 "user or system"):** Der Batch setzt vor seinem DML einen statischen Marker
  (z.B. `MarketingConsentLogHandler.SYSTEM_CHANGE = true`, reset in finally); der Handler setzt
  `Change_Type__c = Automatisch`, sonst `Manuell`. Marker ist transaktionslokal — pro Batch-Chunk gültig.
- **Widerrufsschutz (AC5, before update):** old ≠ erteilt, new = erteilt, old-Status war non-blank
  (widerrufen/abgelaufen) UND (neues Datum == altes Datum ODER neue Quelle == alte Quelle) → `addError`
  mit klarer Meldung ("Wieder-Erteilung erfordert ein neues Datum und eine neue Quelle").
  Von blank (vor Backfill) auf erteilt: nur Validation Rule 1 gilt (beide Felder müssen gefüllt werden).
  Erneuerung bei bleibendem Status erteilt (new date + new source) ist explizit erlaubt (AC3 Renewal).
- Bulkified: kein SOQL in Schleifen, Log-Zeilen gesammelt, ein Insert. Kein Contact-Feld-Write im Trigger
  → keine Rekursion.

### 2. Validierungsregeln (Contact, ersetzen die zwei SCRUM-359-Regeln)

1. `MarketingConsent_DatumUndQuellePflicht` (AC2 +AC5-Basis):
   `ISPICKVAL(MarketingConsentStatus__c,'Einwilligung_erteilt') && (ISBLANK(MarketingConsentDate__c) || ISBLANK(MarketingConsentSource__c))`
2. `MarketingConsent_DatumKeineZukunft` (SCRUM-359-Regel carry-over, per Tickettext):
   `ISPICKVAL(MarketingConsentStatus__c,'Einwilligung_erteilt') && !ISBLANK(MarketingConsentDate__c) && MarketingConsentDate__c > TODAY()`

Hinweis Drift Gate: beide Regeln feuern nur im Zustand `Einwilligung_erteilt`; bestehende Testklassen
erstellen Contacts ohne dieses Feld → bleiben grün.

### 3. Batch `MarketingConsentExpiryBatch` (Schedulable, AC3/AC4)

- Query: `MarketingConsentStatus__c = 'Einwilligung_erteilt' AND MarketingConsentDate__c <= :cutoff`
  mit `cutoff = Date.today().addMonths(-24)`; Update → `Einwilligung_abgelaufen` (Trigger loggt als `Automatisch`).
  Nur "erteilt" läuft in die Query → withdrawn/no consent ändern sich nie (AC4).
- Semantik: abgelaufen, wenn `Datum + 24 Monate <= heute` — konsistent zur Report-Fenster-Grenze.
- Schedule: täglich 02:00 via `System.schedule`. Test-Org: Developer schedult nach Deploy
  (Beleg: System.schedule akzeptiert + AsyncApexJob nach erstem Lauf — CronTrigger/ScheduledJob sind in
  Test-Org nicht abfragbar). Prod: DevOps zum Release. Runner-User braucht die _System-PS.

### 4. Go-Live-Skript (One-off, anon Apex/Klasse im Test-Setup)

1. Backfill: alle Contacts mit leerem Status → `Keine_Einwilligung` (AC1; Trigger loggt nichts, s.o.).
   Picklist-Default sichert künftige Datensätze.
2. Optional Migration der 4 Alt-Datensätze — erst nach PO-Entscheid (M1/M2 unten).
3. Retirement der SCRUM-359-Artefakte — erst nach M1/M2 (separater Deploy-Schritt, nie vor der Migration).

### 5. Report (AC7)

- Neuer Ordner `reports/Marketing/` + `Marketing_Konsent_Ablauf_30_Tage.report-meta.xml`
- reportType **Marketing_Kontakte** (Custom ReportType, Contact-Primary, ohne Join — SCRUM-532-Entscheid,
  Kommentar 24641): ursprünglich ContactList geplant, aber alle drei kontaktbezogenen Standardtypen
  (ContactList, ContactAsset, ContactAuditHistory) haben hasOuterJoin=False (per Analytics-API gemessen) —
  517 von 694 Kontakte (74 %) ohne AccountId fehlen so still. Build-Spec + Shape im SCRUM-532-Kommentar.
  `<scope>organization</scope>` bleibt (für Contact-Primary = alle Kontakte)
- Filter: `MarketingConsentStatus__c = Einwilligung_erteilt` UND `MarketingConsentExpiresOn__c` im relativen
  Fenster heute bis +30 Tage (exakte XML-Operatoren vom Developer via Analytics-API verifizieren —
  Befehl unten; Custom-Feldspalten erscheinen erst nach Deploy im ReportType)
- Gruppierung: `<groupingsDown><field>CONTACT_OWNER</field><sortOrder>Asc</sortOrder></groupingsDown>`
  — **CONTACT_OWNER** ist die Contact-Owner-Spalte (Contact.Owner.Name); NICHT OWNER_FULL_NAME (das ist
  Account.Owner.Name — verifiziert via reportTypes/ContactList).
- Report-/Ordner-Sharing ("wer darf öffnen") ist KEIN Source-Artefakt → Org-Step (DevOps), nicht blockierend.
- Verifizierungs-Befehl nach Deploy:
  `sf api request rest "/services/data/v62.0/analytics/reportTypes/Marketing_Kontakte"` → Spalten-Keys in
  `reportExtendedMetadata.detailColumnInfo` suchen (Owner-Gruppierungs-Key des Custom-Typs dort bestätigen —
  CONTACT_OWNER war der ContactList-Key; nicht raten, groupingsDown ggf. anpassen).

## Permission-Set-Design (nie Profil-Änderungen; Hausmuster _Read/_Write/_System)

| PS | Contact-Felder | MarketingConsentLog__c | Zweck |
|---|---|---|---|
| `SCRUM531_MarketingConsent_Read` | 3 Felder + Formula: readable, editable=false | — | Sales Reps (AC8 nur sehen) |
| `SCRUM531_MarketingConsent_Write` | 3 Felder + Formula: readable, editable=true (Formula nur read) | objectPermissions create/read/edit; fieldPermissions editable=true auf Old_Status__c/New_Status__c/Change_Type__c, readable=true | Marketing (AC8 sehen+ändern). Editierbarkeit der Log-Felder zwingend: Trigger-DML läuft im FLS-Mode des agierenden Users (Befund SCRUM-505) |
| `SCRUM531_MarketingConsent_System` | MarketingConsentStatus__c editable | objectPermissions create; fieldPermissions editable auf die 3 Log-Felder | Batch-Runner (Scheduler-User) |

- Formula-Feld bekommt in Read+Write je einen read-Eintrag (Muster SCRUM-394 Data_Quality__c; wenn die
  Plattform einen Eintrag ablehnt,entfällt er — Developer meldet es).
- **Zuweisung ist Teil der Definition of Done** (6-facher Burn-Trap SCRUM-382…421): alle drei PS an den
  CLI-Target-Org-User (devops-agent) und die menschlichen Test-Accounts zuweisen; Read-back:
  PermissionSetAssignment-Zeilen + ein Feld-Readback durch eine echte Session. Ohne Zuweisung ist die
  Feature live und unsichtbar.
- Alt-PS `SCRUM359_NewsletterConsent`: wird mit Retirement entfernt (PO-Entscheid M2), nie nur geleert.

## Layout (AC9)

- Neue Felder in Section 1 "Contact Information" (TwoColumnsTopToBottom) der Datei
  `force-app/main/default/layouts/Contact-Contact Layout.layout-meta.xml` — an die Stelle der bisherigen
  Consent-Felder (Zeile ~41/83 im Master-Stand). Obere Area, sichtbar ohne Scrollen — SCRUM-359-Konvention.
- **Niemals ein org-retrieved Layout committen** (Test-Org-Felder färben das Prod-Drift-Gate rot);
  Branch-Datei = Master-Stand + Delta dieses Tickets.
- Lightning: das Repo trackt nur Classic-Layouts; FlexiPage-Platzierung ist Org-Step (App Builder) →
  DevOps/Developer benennen. Nicht blockierend; Tester prüft beide UIs.

## ADR (Kurzfassung)

1. **Apex statt Flow** (Haus-Default): Trigger + schedulierbarer Batch + VR sind source-kontrolliert,
   testbar und deploy-stabil; ein geplanter Flow für die Expiry wäre Possible, aber das Haus hat sich
   gegen Flows für nicht-triviale Logik entschieden (Deploy-/Schema-Validierungsprobleme). Kein Flow in
   diesem Ticket → keine apiVersion-Angabe nötig.
2. **Eigenes Log-Objekt statt Field History Tracking:** FHT hat Retention-Limits (Org-Setting) und ist
   für Apex-Asserts/triviale Abfragen umständlich; GDPR-Nachweis für 24-Monaten-Zyklus will unbefristete,
   sofort abfragbare Historie. FHT kann außerdem "user vs. system" nicht sauberausweisen und keine
   Wechsel-Art führen.
3. **Formula-Feld für das Ablaufdatum:** macht das 30-Tage-Reportfenster eines Reports überhaupt möglich
   (relative Datumsfilter können "24 Monate her ±30 Tage" nicht ausdrücken) und hält Batch und Report
   semantisch konsistent (dieselbe +24-Monats-Regel). In der Implementierung korrigiert: die Syntax ist
   `ADDMONTHS(Datum, 24)` (offizielle Formula-Funktion), und statt eines relativen Fenster-Filters auf dem
   Formula-Feld nutzt der Report ein Boolean-Gate-Feld `MarketingConsent_Expiring_30D__c` (Filter
   equals True) — Hausregel 467/520 "keine relativen Datumsfilter", deploy-geprüfte Präzedenz.
4. **Widerrufsschutz im Trigger, nicht in der VR:** Vergleich alt/neu braucht Trigger.oldMap; die VR
   bewertet nur den New-State. Der Check gehört ohnehin in denselben Handler, der den Audit schreibt.
5. **Kein Clearing von Datum/Quelle bei Widerruf:** die Werte des letzten Grants bleiben am Record
   sichtbar (GDPR-Rückverfolgbarkeit); "neu" wird struktural erzwungen, indem ein Wieder-Einwilligen
   abgelehnt wird, solange Datum ODER Quelle unverändert sind (Meldung nennt beide Anforderungen).

## Governor Limits / Betrieb

- Trigger: ein Durchlauf, Sammel-Insert der Logs, kein SOQL in Schleifen; 696 Kontakte — trivial.
- Batch: bounded Query (Status + Datum), 200er-Chunks, ein Update pro Chunk; täglicher Lauf.
- Mixed DML: Log-Inserts sind Business-DML (Custom-Objekt), dürfen mit Contact-DML in einer Transaktion
  laufen (keine Setup-Objekte im Spiel).
- CI: neue Testklassen gehören in den Repo-Stand (unresolved test classes färben Drift Gate rot);
  deploy in Test-Org mit `--test-level RunSpecifiedTests --tests <eigene Klassen>` (Hausregel: nie
  RunLocalTests, 24-h-Budget).

## Test-Plan (technische ACs für Developer/Tester)

- T1 FLS (AC8): Temp-User ohne PS → `getDescribe().isAccessible() == false` auf alle 4 Felder;
  mit Read-PS → accessible && !updateable; mit Write-PS → updateable. Muster: SCRUM359NewsletterConsentFlsTest.
  Negativ-Asserts gegen die Describe-Flags, nicht gegen try/catch-SELECTs.
- T2 Audit (AC6): jeder Statuswechsel erzeugt genau eine Log-Zeile mit old/new/Change_Type;
  blank→Keine_Einwilligung erzeugt KEINE Zeile; Batch-Wechsel → Change_Type=Automatisch.
- T3 Expiry (AC3/AC4): erteilt+altes Datum → abgelaufen + Log; widerrufen/keine Einwilligung → unverändert;
  Erneuerung mit neuem Datum → nicht abgelaufen.
- T4 Widerrufsschutz (AC5): widerrufen→erteilt mit unverändertem Datum oder Quelle → DML-Exception mit
  Meldung; mit beiden neuen Werten → ok. Falsifizierbar testen (der Assert muss rot werden können).
- T5 VRs (AC2): erteilt ohne Datum oder ohne Quelle → Exception; zukünftiges Datum → Exception.
- T6 Backfill (AC1): nach Go-Live-Skript 0 Contacts mit leerem Status (SOQL-Count).
- T7 Report (AC7): Org-Step-Verifikation durch Tester (scope org, Gruppierung nach OWNER, Filter wirkt);
  E2E-Spec nach Hausmuster (SCRUM-378-Form).

## SCRUM-359-Disposition — ENTSCHIEDEN (PO-Entscheid, Kommentar 24631, 2026-12-15)

Fakten (gemessen 2026-12-15): 4 Kontakte mit Alt-Checkbox (alle mit Datum), Alt-PS in Test-Org nur an
devops-agent zugewiesen.

- **M1 (Migration): entschieden — migrieren, dann retiren.** Implementiert als
  `MarketingConsentGoLive.migrateLegacy()`: Status → `Einwilligung_erteilt`, altes `ConsentDate__c`
  übernimmt, dedizierter Quellenwert `Legacy_Uebernahme` (5. Picklist-Wert — ehrliche Provenienz laut
  PO-Bedingung, keine erfundene Business-Quelle). **NICHT ausgeführt**: User-Veto-Fenster offen
  (Strenge-Fresh-Start bleibt möglich). Migration läuft über den Trigger → jede migrierte Zeile ist im
  Audit traceable. Alte Daten > 24 Monate laufen bei der ersten Batch-Runde in "abgelaufen" — kein
  Sonderfall (PO 24631).
- **M2 (Retirement): entschieden — nach der Migration, mit Retirement-Gate (PO-Bedingung 2).**
  Vor dem Löschen JEDES SCRUM-359-Artefakts in IRGENDEINER Org: alle Konsumenten enumerableen;
  wenn live Konsumenten existieren → STOPP und an PO melden, bevor gelöscht wird. Bekannte/geprüfte
  Konsumenten:
  - Org-Verdächtige: SCRUM-453/454 Newsletter-Empfängerauswahl (PO benannt; beim Retirement prüfen).
  - Repo: `SCRUM359NewsletterConsentFlsTest.cls` (Compile-Abhängigkeit auf NewsletterConsent__c /
    ConsentDate__c — muss mit den Feldern gelöscht/angepasst werden), PS `SCRUM359_NewsletterConsent`,
    die zwei Alt-VRs, Layout-Einträge, die zwei Felder selbst.
  - Prod: Alt-PS-Zuweisungen nicht aus Test-Org messbar — DevOps prüft beim Release.
- SCRUM-359-Artefakte bleiben unangetastet, bis M1 ausgeführt (Veto-Fenster) und M2 das Gate passiert hat.

## Offene Punkte

- [x] M1: Migration — entschieden (24631): migrieren mit Quelle `Legacy_Uebernahme`; Implementierung
      fertig, Ausführung wartet auf das User-Veto-Fenster (danach: Developer führt sie aus, meldet die Zahlen)
- [x] M2: Retirement — entschieden (24631): nach M1, mit Retirement-Gate (Konsumenten enumerableen;
      bei live Konsumenten Stopp + Meldung an PO)
- [ ] Prod-Seite Alt-PS-Zuweisungen — DevOps prüft beim Release (@devops-agent)
- [ ] Lightning-FlexiPage-Platzierung der neuen Felder — Org-Step (@devops-agent)
- [ ] Report-/Ordner-Sharing für Marketing-User — Org-Step (@devops-agent)

## Übergabe

Autoritative Build-Spec: docs/SCRUM-531-design.md (Commit s. Jira-Kommentar).
Story geht an @developer-agent, Spalte "Implementierung".

## Stand (Review-Historie)

- 2026-12-15: Design committed (493451b). Implementierung nach dieser Spec (PR #262).
- 2026-12-15 (Review-Runde 1, Head 6e1fd21): Spec aktualisiert mit PO-Entscheid 24631 und den
  akzeptierten Implementierungs-Abweichungen: (D1) Gate-Feld statt relative Report-Filter (Hausregel
  467/520), (D2) Contact__c optional+SetNull (required würde Contact-Löschungen blockieren),
  (D3) ADDMONTHS-Formula-Syntax. Verdict: REQUEST_CHANGES — einziger Gap: MarketingConsentGoLive
  ohne Testabdeckung (CI-Apex-Gate, 0% < 75%). Details im Jira-/PR-Kommentar.
