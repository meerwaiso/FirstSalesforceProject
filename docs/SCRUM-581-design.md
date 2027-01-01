# SCRUM-581 Design — Monatsreport Training für die Leitung

Story: Als Leitung sehe ich monatlich, wie voll die Kurse waren, wie viele nicht
erschienen sind, wie viel wir mit Schulungen verdient haben und wie viel davon
Stornogebühren sind — und welche Kunden Geräte einsetzen, für die es bei uns kein
qualifiziertes Personal mehr gibt.
Verbindliche Build-Spec. Quellen: Ticket-Beschreibung (Scope plus 5 ACs), PO 25214
(Anforderungen: management only, Report-Definition admin-editable, Kundenliste
account-level ohne individuelle PII), PO 25279 (Carry-over: Ruling 25265(b) für
den Gap-Denominator, Aggregation bestehender Daten ohne separate Speicherung,
Zugang per 25214 mit der 25224-Gebührengrenze, 580/577-Batch als Haus-Muster
falls Scheduler-Route gewählt). Ist-Stand gemessen auf origin/master 16dc515.

## Goal

Ein management-only Monatsdashboard, das Buchungs-, Teilnahme-, Gebühren- und
Qualifikationsdaten LIVE aggregiert — keine separate Speicherung individueller
Ergebnisse (Ticket-Scope plus 25214 wörtlich), keine neuen Objekte, keine neuen
Felder, kein Scheduler.

## ADR: Controller plus LWC-Dashboard über Standard-Report; keine Scheduler-Route; Live-Kalkulation

- **Warum nicht Standard-Report (trotz Haus-Präzedenz SCRUM550_Monatsreport_Servicestunden,
  gemessen im Repo):** 550 deckt eine Einzel-Objektfamilie (Service-Stunden) ab.
  581 spannt vier Familien (Course_Date/Booking, Attendance, Fee,
  Qualification/Account) — ein Cross-Object-Report-Type ergibt bei
  Lookup-Joins kartesische Explosion (Buchungen × Teilnahmen × Gebühren pro Termin)
  und die Gap-Liste braucht As-of-Semantik zum Monatsende (Apex-Logik). Ein
  Report-Type liefert die 5 ACs nicht in einer Fläche.
- **Gewähltes Muster: QualificationOverviewController plus accountQualificationOverview
  (580, gemergt und getestet)** — Haus-Präzedenz für eine gegatete, gerechnete
  Fläche. Der Controller rechnet die 5 Kennzahlen live (erfüllt „no separate
  storage of individual results" wörtlich); das LWC rendert die Monatsansicht.
- **Keine Scheduler-Route** (Carry-over 25279.4 ist konditional: „if a scheduler
  route is chosen"): die ACs verlangen eine sichtbare/gelistete/zugängliche Fläche
  (on-demand), keinen Digest; Live-Kalkulation macht periodische Aggregation
  entbehrlich. Ein monatlicher Digest per Mail wäre ein Scope-Zusatz (PO-Flag).
- Flow: keiner — Haus-Regel (Apex über Flow bei nicht-trivialer Logik).

## Komponente 1 — TrainingReportController (Apex, AuraEnabled cacheable)

- Schnittstelle: getReport(String yearMonth im Format „YYYY-MM") liefert ReportData.
- **Zugangs-Gate (AC5 plus 25214):** Permission-Set-Mitgliedschaft — der anfragende
  User trägt SCRUM581_Management_Report (PSA-Query auf die eigene Zuweisung, eine
  SOQL) — sonst NO_ACCESS (580-Muster). Kein FLS-Gate: management-only ist
  personalbasiert, nicht feldbasiert. Admins erhalten die PS über den
  Release-Org-Step.
- **Queries (SYSTEM_MODE, konstante Anzahl, keine SOQL in Schleifen):**
  1. Course_Date__c des Monats (Date__c im Monat): Id, Course__c,
     Course__r.Title__c, Course__r.Price__c, Capacity__c.
  2. Buchungs-Aggregat: Booking__c Status__c='Booked', Kursdatum im Monat,
     GROUP BY Course_Date__c (Zahl pro Termin).
  3. No-Show-Zahl: Course_Attendance__c Attended__c=false, Kursdatum im Monat
     (Gesamt plus pro Kurs).
  4. Gebühren: Cancellation_Fee__c Waived__c=false, Kursdatum im Monat —
     SUM Fee_Amount__c.
  5. Gap-Liste: Qualification__c (alle Zeilen) — as of Monatsende je
     (Account, Modell): aktiv = Valid_From__c <= monthEnd AND (Valid_Until__c
     leer OR Valid_Until__c >= monthEnd); hasHistory = Zeile mit
     Valid_From__c <= monthEnd vorhanden (Ruling 25265(b): Modelle MIT Historie);
     Gap = hasHistory AND aktive Zahl 0. Account-Name über
     Contact__r.Account.Name.
- **Aggregations-Semantik (Defaults, PO-Flags unten):**
  - Fill Rate (AC1): pro Termin = Booked / Capacity__c; pro Kurs = Summe(gebucht) /
    Summe(Kapazität) über die Termine des Kurses im Monat. Zuordnung: Kursdatum-Monat
    (Date__c).
  - No-Show (AC2): Zahl der Zeilen mit Attended__c=false (PO 25279: „attended or
    not"; die Result-GVS hat nur Passed/Failed — gemessen, kein NoShow-Wert —
    also ist der No-Show das Teilnahmeflag, nicht ein Result-Wert).
    Zuordnung: Kursdatum-Monat.
  - Trainings-Umsatz (AC3): Summe(Price__c × gebuchte Plätze) pro Termin (Feld-
    Beschreibung gemessen: „Kurspreis pro Participant" — platzbasiert).
  - Stornogebühren-Umsatz (AC3): Summe(Fee_Amount__c) wo Waived__c=false — Feld-
    Beschreibung gemessen: „Wird von Waiver NICHT genullt (Waived__c gate die
    Rechnung)" — erlassene Gebühren sind kein kassierter Umsatz. Wird SEPARAT
    zum Trainings-Umsatz ausgewiesen (AC3 verlangt getrennte Meldung).
  - Gap-Liste (AC4): account-level (Account-Name plus Modell — keine individuelle
    PII per 25214), organisationweit (Leitung sieht das Gesamtbild), as of
    Monatsende.
- **582-Naht:** Aggregationen SCHLIESSEN Is_Migrated__c-Zeilen EIN (reale
  Historie — die Zahlen werden nach der Migration vollständig; die 580-Naht
  schloss Migriertes von REMINDERN aus, der Report ist rückwärtsblickende
  Wahrheit). Dokumentiert, kein Exclude-Filter.
- Currency: Decimal-Summen, Scale 2 für die Anzeige (Fee-Scale 2 gemessen).
- cacheable=true: Cache ist pro User und pro Parameter — das Gate läuft bei
  jedem Aufruf, sicher.

## Komponente 2 — LWC monthlyTrainingReport (Haus-Naming: camelCase-Bundle, 580-Präzedenz)

- Monats-Wähler (input type=month, Default = der letzte abgeschlossene Monat —
  today.minMonths(1)).
- Kennzahlen-Karten: Fill Rate (Tabelle pro Termin plus Kurs-Rollup), No-Show-
  Zahl, Trainings-Umsatz, Stornogebühren-Umsatz (getrennt — AC3).
- Gap-Liste-Tabelle: Account plus Modell (AC4).
- NO_ACCESS-Zustand rendert einen Hinweis (580-Muster).

## Komponente 3 — FlexiPage SCRUM581_Monatsreport (AppPage) plus Tab

- Haus-Präzedenz: Meine_Einsaetze_AppPage (AppPage-Typ-FlexiPage existiert im
  Repo, gemessen) plus SCRUM550_Monatsreport-Naming.
- Platzierung (Tab-/App-Zuweisung) = Release-Org-Step (Setup-UI), nicht in Source
  Control — Haus-Muster (576/578/580).

## Datenmodell (gemessen auf 16dc515) — KEINE neuen Objekte, KEINE neuen Felder

- „No separate storage of individual results" (Ticket-Scope plus 25214) —
  Aggregation live.
- Course_Date__c: Capacity__c („Zahl der Place, Pflicht, >= 1 per VR
  SCRUM574_Capacity_Rule", gemessen), Date__c, Course__c, Results_Closed__c.
- Course__c: Price__c („Kurspreis pro Participant", Currency 12, gemessen),
  Title__c.
- Booking__c: Status__c (GVS Booked/Waiting/Cancelled, in 580 gemessen),
  Course_Date__c.
- Course_Attendance__c: Attended__c („teilgenommen ja/nein", Default false,
  Feld-Historie aktiv — gemessen), Course_Date__c, Is_Migrated__c, Result__c
  (GVS SCRUM578_Result: Passed/Failed — gemessen).
- Cancellation_Fee__c: Fee_Amount__c (Scale 2, „Waived__c gate die Rechnung",
  gemessen), Waived__c, Course_Date__c.
- Qualification__c: Valid_From__c, Valid_Until__c (leer = unbefristet),
  Device_Model__c, Contact__c, Is_Migrated__c, Employer_Account__c.

## Permission Set — SCRUM581_Management_Report (neu; Mitgliedschafts-Gate plus Hygiene)

- Objekt-Read: Course__c, Course_Date__c, Booking__c, Course_Attendance__c,
  Cancellation_Fee__c, Qualification__c.
- Feld-Read (Aggregations-Quellen, explizit — Haus-FLS-Regel; der Controller
  läuft SYSTEM_MODE, die PS ist aber für Drill-downs und Transparenz sinnvoll):
  Capacity__c, Date__c, Price__c, Status__c, Attended__c, Fee_Amount__c,
  Waived__c, Valid_From__c, Valid_Until__c, Device_Model__c, Contact__c.
- Kein viewAll nötig (der Gap-List-Query läuft SYSTEM_MODE und ist
  organisationsweit).
- Keine neuen Felder in 581 — fls-gate ist N/A (keine Feld-Änderung).
- Zuweisung (Release-Org-Step): Management-Persona in Prod plus devops-agent und
  Meerwais Osmani in Test-Org (Haus-Regel: beide Org-User).
- Zugangsgrenze (25214 plus 25224): die Report-Fläche ist management-only —
  Vertrieb/Trainer tragen die PS nicht → NO_ACCESS; Gebietsbeträge im Report:
  Leitung sieht alles (25224: management sees everything ✓); No-Show-Daten sind
  per 578-Addendum restricted — konsistent, weil der Report management-only ist;
  Kundenliste account-level, keine individuelle PII (25214 ✓).
- „Report definition editable by admin only" (25214): die Definition ist
  in Source Control verwaltet (LWC/Controller/FlexiPage) — Änderungen laufen über
  Repo/PR, Admin = DevOps/Release; kein Runtime-Editing.

## Governor-Limits (Pflicht-Doku)

- Pro Controller-Aufruf: 1 Gate-SOQL (PSA eigene) plus 5 Daten-SOQL (Queries
  1–5) — konstant; Aggregation in Apex-Maps/AggregateResult; keine SOQL in
  Schleifen.
- Gap-List-Query gibt alle Qualification__c-Zeilen zurück — im frischen Org
  klein (578-Fixtures plus Produktionsvolumen); Obergrenze dokumentiert,
  testBulk deckt 200 plus ab.
- LWC: 1 cacheable Call pro Monats-Wahl.

## Test-Liste (PR-Gate, AC-zu-Methode) — SCRUM581_MonthlyTrainingReportTest

- testAC1_fillRatePerDateAndCourse: zwei Termine (Kapazität 10/gebucht 7 → 70
  Prozent; Kapazität 5/gebucht 5 → 100 Prozent) plus Kurs-Rollup; Termine außer-
  halb des Monats excluded.
- testAC2_noShowCount: Attended false zählt, true nicht; leeres Result und
  Failed zählen beide (Teilnahmeflag-Semantik); Monatsgrenze.
- testAC3_revenueSeparate: Trainings-Umsatz = Summe Price × Booked; Gebühren-
  Umsatz = Summe Fee_Amount wo Waived=false (Waived=true existiert als Datensatz,
  zählt aber nicht als Umsatz); beide getrennte Felder.
- testAC4_gapListAsOfMonthEnd: Historie plus aktiv zum Monatsende → nicht in
  der Liste; aktive Zahl fällt auf 0 zum Monatsende (Valid_Until < monthEnd) →
  in der Liste; Account ohne Historie → nicht in der Liste (25265(b)); Payload
  nur Account plus Modell (keine Kontaktnamen — PII-Check).
- testAC5_mgmtOnly: PS-Inhaber → Daten; Nicht-Inhaber → NO_ACCESS.
- testMonthBoundaryAndAttribution: Buchung/No-Show/Gebühr eines Kursdatums im
  Dezember zählt im Dezember-Report (Zuordnung nach Kursdatum-Monat, nicht nach
  Legungs-/Berechnungs-Monat); Default-Monat = letzter abgeschlossener Monat.
- testSeam_migrated: Is_Migrated-Zeilen werden in Aggregationen einbezogen
  (Design-Entscheidung, Assert auf Einschluss).
- testBulk_200Rows_einCall: 200 plus Buchungen/Teilnahmen/Qualifikationen — 1
  Call, Limits sauber, Gap-Liste bei Volumen.

## Release-Org-Steps (Pflicht-Doku)

- PS-Zuweisung: SCRUM581_Management_Report an die Management-Persona (Prod) plus
  devops-agent plus Meerwais Osmani (Test-Org).
- Lightning-Platzierung: Tab-/App-Zuweisung von SCRUM581_Monatsreport (AppPage)
  via Setup-UI — Haus-Muster (576/578/580).
- KEIN CRON/System.schedule — keine Scheduler-Route (ADR); explizit dokumentiert,
  damit DevOps nicht danach sucht.
- Keine Feld-Änderungen — keine FLS-Migration nötig.

## Offene Punkte

- [ ] PO-Flag (non-blocking): Trainings-Umsatz-Semantik — Default Price__c ×
  Booked-Places („pro Participant"-Beschreibung plus Fill-Rate-Konsistenz);
  Alternative: attended-Places.
- [ ] PO-Flag (non-blocking): Gebühren-Zuordnung — Default Monats-Kursdatum der
  stornierten Termin (Fee.Course_Date__c); Alternative: Calculated_At-Monat.
- [ ] PO-Flag (non-blocking): Gap-List-As-of — Default Monatsende; Alternative:
  as of heute.
- [ ] PO-Flag (non-blocking): migrierte Zeilen in Aggregationen — Default
  Einschluss (reale Historie); 582 vervollständigt die Zahlen.
- [ ] PO-Flag (non-blocking): monatlicher Digest per Mail — Default nur
  Dashboard (AC-Wortlaut); Digest wäre Scope-Zusatz.
- [x] Format: Controller plus LWC-Dashboard (ADR — 5 ACs spannen 4 Objektfamilien;
  550-Präzedenz ist Einzelfamilie).
- [x] Zugang: management-only über SCRUM581_Management_Report (25214 plus 25224-
  Grenze eingehalten).
- [x] Keine separate Speicherung (Ticket-Scope plus 25214) — Live-Kalkulation,
  keine neuen Objekte/Felder.