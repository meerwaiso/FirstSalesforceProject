# SCRUM-582 Design — Migration historischer Kursteilnahmen

Story: Als Training-Programmleitung bringe ich rund 6000 historische
Teilnahmen aus unserer Spreadsheet ins System, damit die
Qualifikations-Historie vollständig ist, ohne den Live-Betrieb zu verunreinigen.
Verbindliche Build-Spec. Quellen: Ticket-Beschreibung (Scope plus 5 ACs),
PO 25215 (Anforderungen: Bulk-Load in die 578-Objekte, Admin-/Programmaeigner-
Ausführung, Quelle außerhalb der Org, 578-Sichtbarkeit, Sharing unverändert,
PII-Klassifikation, Idempotenz), PO 25287 (Carry-over: die vier existing
Migration-Seams, die harten Anforderungen des Briefs, Bulk-Pfad, 578-Visibility-
Split). Ist-Stand gemessen auf origin/master df86e80.

## Goal

Bulk-Import von rund 6000 historischen Teilnahmen aus einer Spreadsheet
außerhalb der Org in die 578-Objekte (Teilnahme plus Qualifikation, plus
Termin-/Kurs-Historienzeilen wo nötig) — ohne Reminder/Notification für
vergangene Ereignisse, gültige Qualifikationen sichtbar und im 580-Overview
gezählt, abgelaufene Historie nur als Historie sichtbar, Re-Run idempotent.

## ADR: Apex-Batch liest CSV aus StaticResource; keine Booking-Zeilen; keine neuen Objekte/Felder/PS

- **Warum nicht Data Loader / sf data bulk:** Is_Migrated__c ist system-
  verwaltet über die Guards — AttendanceResultGuard und DateCloseGuard tragen
  jeweils ein @TestVisible systemWrite (gemessen, Zeile 21 bzw. 15), und der
  578-Kommentar nennt den 582-Import ausdrücklich beim Namen: „582-Import
  läuft ueber systemWrite/API, nicht ueber User-DML" (AttendanceResultGuard
  Insert-Zweig) bzw. „582-Import setzt History-Termine" (DateCloseGuard).
  Ein API-/Data-Loader-Pfad kann den Flag nicht setzen — der Guard blockt.
  Der Apex-Batch mit systemWrite-Escape ist der einzige saubere Weg.
- **Warum StaticResource:** die Quelldatei lebt außerhalb der Org (25215),
  der Admin lädt sie hoch; der Batch parst sie per Name; Löschung nach
  erfolgreichem Lauf = PII-Hygiene-Org-Step. (Alternative ContentVersion
  verworfen: Record-Immission plus Query-Fläche für eine Einmal-Datei.)
- **Booking-Zeilen: Default NEIN.** AC1 listet Person/Kurs/Datum/Resultat —
  die Teilnahme-Zeile trägt alle vier. Der Scope listet Teilnahme/Resultat/
  Gültigkeit — kein Booking. Fill Rate für migrierte Historie wäre semantisch
  leer (Kapazität nicht im Scope, Termine closed). Der PO-Vermerk „und 575
  Bookings" (25287.1) ist Seam-Verfügbarkeit (575 respektiert explizite
  Status, unterdrückt Promotion plus Notification für Past-Dates — gemessene
  Seams), defensiv, nicht gefordert. PO-Flag.
- Kein Scheduler/CRON (Einmal-Lauf je Org), keine neuen Objekte/Felder/PS
  (fls-gate N/A), keine Notifier-Aufrufe im Migrationspfad (AC2 by
  construction). Flow: keiner — Haus-Regel.

## Komponente — HistoricalParticipationMigration (Apex-Batch)

- Quelle: StaticResource (Name per Konstruktor, Default
  SCRUM582_HistoricalParticipations). CSV mit Kopfzeile; Default-Spalten
  (PO-Flag): person_email, course_title, course_date (JJJJ-MM-TT), attended
  (ja/nein), result (Passed/Failed), valid_from, valid_until, device_model
  (optional).
- Parse einmalig (start), Chunk 200 (Haus), capPerRun @TestVisible Default
  10000 (6000 in einem Lauf; Re-Runs für Rest).
- Auflösung je Chunk (konstante Queries, SYSTEM_MODE, keine SOQL in Schleifen):
  1. Kontakt per E-Mail (case-insensitive) — Person; nicht auflösbar: Skip
     plus Report (Zeilennummer).
  2. Kurs per Title__c; fehlt er: Kurs anlegen (Titel aus dem Blatt,
     Beschreibungs-Marker „migrated SCRUM-582") — PO-Flag (Katalog-Immission).
  3. Kurstermin per (Course__c, Date__c); fehlt er: Termin anlegen mit
     Results_Closed__c=true (terminale Historie — DateCloseGuard.systemWrite,
     578-Kommentar nennt den 582-Import ausdrücklich), Capacity__c=1
     (nicht im Scope; closed-Termine sind inert), Trainer/Decision/Viability
     leer. Course_Date__c.Course__c ist MasterDetail (gemessen) — der
     Historien-Schutz der Teilnahme kommt aus dem Restrict-Lookup
     Course_Attendance__c.Course_Date__c (gemessen: 578-Feldbeschreibung
     nennt „582-Historie" wortwörtlich).
  4. Dedup: existierende Teilnahmen je (Contact__c, Course_Date__c) —
     vorhandene Paare (auch Live-Kollisionen) werden übersprungen plus
     reportiert.
  5. Teilnahme-Insert: Contact__c, Course_Date__c, Result__c, Attended__c,
     Is_Migrated__c=true — Recorded_By/At stempelt der Guard;
     AttendanceResultGuard.systemWrite um die DML; Database.insert mit
     allOrNone=false plus SYSTEM_MODE (Partial-Erfolg); Fehlerzeilen in den
     Report. Mapping-Konsistenz: Result=Passed erfordert Attended=true (578-VR)
     — Blattzeile Passed plus nicht teilgenommen: Skip plus Report.
  6. Qualifikation für Zeilen mit Result=Passed und Attended=true:
     Contact__c, Course__c (über den Termin), Device_Model__c (falls Spalte
     vorhanden), Valid_From__c/Valid_Until__c aus dem Blatt
     („qualification validity"), Employer_Account__c = Account des Kontakts
     (578-Rollup), Attendance__c = die migrierte Teilnahme,
     Is_Migrated__c=true. Alle Qualifikations-Felder sind required=false
     (gemessen) — Zeilen ohne Modell werden trotzdem angelegt (als Historie
     sichtbar) zählen aber nicht in die Modell-Statistik (580er-Gap-Logik
     überspringt null-Modelle — gemessen).
  7. **Share (578-Sichtbarkeit, AC3):** je neuer Qualifikation mit
     Employer_Account__c — Qualification__Share in exakt der Form des
     QualificationGrantService (gemessen, Zeilen 146–157): ParentId,
     UserOrGroupId = aktueller Account-Owner (SYSTEM_MODE-Query),
     AccessLevel='Read', RowCause=Manual („507-Manual-Form"). Die 584-Stable-
     Path-Pflege übernimmt diese Zeilen anschließend automatisch (der Batch
     sieht sie als normale Qualifikationszeilen).
- Guards: AttendanceResultGuard.systemWrite plus DateCloseGuard.systemWrite
  werden um die DML gesetzt und im finally zurückgenommen. Der Grant-Service
  überspringt migrierte Zeilen selbst (gemessen: Bedingung
  !a.Is_Migrated__c) — doppelte Sicherheit, kein Auto-Grant für Migriertes
  (migrierte Zeilen bringen ihre eigene Gültigkeit mit — Feldbeschreibungen
  gemessen).
- Lauf-Report (System.debug, Admin-Kontext): Zähler inserted
  (Kurs/Termin/Teilnahme/Qualifikation/Share), skipped (Duplikat,
  unauflösbare Person, Mapping-Widrigkeit), failed-Zeilen mit Grund. Keine
  PII jenseits von Zeilennummern plus Original-Bezeichner im Debug-Log
  (Admin hat ohnehin Zugriff).

## Seams (AC2 plus Carry-over 25287.1 — alle gemessen)

- 580-Expiration: QualificationExpirationBatch filtert Is_Migrated__c=false
  (gemessen, Zeile 60) — Migriertes feuert nie.
- 577: Rebooking/Viability für Past-Dates unterdrückt (gemessene Seams) plus
  migrierte Termine sind Results_Closed=true — keine Live-Fläche.
- 575: Promotion/Notification respektieren explizite Status plus
  Past-Date-Unterdrückung (gemessene Seams) — bei Default (keine
  Booking-Zeilen) ohnehin nicht betroffen.
- 581: TrainingReportController schließt Is_Migrated-Zeilen in Aggregationen
  ein (gemessener Kommentar) — die Zahlen sind nach der Migration vollständig.
- 580-Overview: migrierte Qualifikationen mit Valid_Until >= heute erscheinen
  im Overview (Controller selektiert Is_Migrated, kein Exclude — AC3); die
  Gap-Logik zählt sie je (Kontakt, Modell) als Historie/aktiv, null-Modelle
  werden übersprungen (Ruling 25265(b)).

## Sichtbarkeit (25215 wörtlich: „Sharing: unchanged from 578")

- Qualifikation: OWD Private (578 gemessen) — Manual-Share auf den aktuellen
  Account-Owner (Form gemessen), identisch zum Grant-Pfad.
- Teilnahme: OWD ReadWrite (578) — kein Share; der Split „sales see
  qualifications, never failures" ist der bestehende 578er-FLS-/Sichtbarkeits-
  Mechanismus, migrierte Zeilen erben ihn automatisch.
- Kurs/Kurstermin/Booking: keine Sharing-Änderung; Historienzeilen sind
  closed/past — inert für den Live-Betrieb.

## PII (25215)

- Klassifikation PII: kontaktestidentifizierbare Zeilen; Contact__c je Zeile
  verpflichtend (Guard-PII-Gate — gemessen; nicht auflösbare Personen werden
  übersprungen, keine anonyme Teilnahme).
- StaticResource mit der Spreadsheet = PII in der Org während des Laufs —
  Löschung nach Erfolg = Release-Org-Step.
- Lauf-Report: Zeilennummern plus Gründe; Bezeichner nur im Debug-Log
  (Admin-Kontext).

## Governor-Limits (Pflicht-Doku)

- Pro Chunk: rund 5 Auflösungs-/Dedup-Queries (Kontakte, Kurse, Termine,
  Teilnahmen, Qualifikationen) — konstant; Aggregation in Chunk-Maps.
- 6000 Zeilen → rund 30 Chunks à 200; CSV-Parse einmalig (Heap: 6000 Zeilen
  mal rund 100 Byte ≈ 600 KB — innerhalb der Limits; Haus-Bulk-Präzedenz
  SCRUM547-Regel-3: 500 one-shot via Database.insert(recs,
  allowSaveOptions()) ist CPU-bewiesen — die Migration chunkt bei 200, weit
  darunter).
- Share-Insert: ein Batch pro Chunk.

## Test-Liste (PR-Gate, AC-zu-Methode) — SCRUM582_HistoricalMigrationTest

- testAC1_bulkImport: Fixture rund 10 Zeilen über 2 Chunks (capPerRun
  @TestVisible klein) — alle Zeilen importiert, Zähler assertiert
  (Kurs/Termin/Teilnahme/Qualifikation).
- testAC2_noNotificationsForPast: Migration → FeedItem-Anzahl unverändert;
  die 580er-Expiration-Kandidaten-Query findet für das migrierte Fenster
  nichts (Is_Migrated-Filter).
- testAC3_validVisibleAndCounted: migrierte Qualifikation mit
  Valid_Until >= heute — Share existiert (Manual/Read/Owner) plus
  QualificationOverviewController.getOverview als Owner listet die Zeile.
- testAC4_expiredHistoryOnly: migrierte Qualifikation mit Valid_Until <
  heute — Share existiert; nicht in „aktuell"; Gap-Logik: Modell mit
  Historie plus 0 aktive Zeilen → Gap-Flag per 25265(b).
- testAC5_idempotentRerun: zweiter Lauf — 0 Insert, Zeilenzahlen unverändert.
- testUnresolvedPersonAndCollision: unbekannte E-Mail → Skip plus Report;
  Live-Teilnahme auf (Kontakt, Termin) → migrierte Zeile wird übersprungen.
- testMappingInconsistency: Passed plus nicht teilgenommen → Skip (578-VR);
  attended plus Failed → importiert (besuchter Fehlschlag ist legitime
  Historie).
- testBulk_Limits: 600plus Zeilen (Haus-547-Skala), Limits.getCpuTime um die
  Segmente, 1 Call.
- testGuardSystemWrite: Insert mit Is_Migrated=true besteht unter systemWrite;
  die User-Seite (Blockade) deckt der bestehende 578er-Test.

## Release-Org-Steps (Pflicht-Doku)

- CSV-Upload plus StaticResource-Anlage (Admin; Quelldatei außerhalb der Org —
  User/PO liefert; exakte Spalten-Layouts im Build-Verlauf bestätigen —
  PO-Flag).
- Migrationlauf je Org: erst Test-Org (Verifikation), dann Prod-Org —
  Anonymous Apex via Database.executeBatch (Admin führt aus; 25215 „admin or
  training programme owner" — Admin ist der Haus-Pfad).
- StaticResource-Löschung nach erfolgreichem Lauf (PII-Hygiene).
- KEIN CRON/Scheduler (Einmal-Lauf), keine PS-Zuweisung (keine neue PS),
  keine Feld-Änderungen (keine FLS-Migration), keine Lightning-Platzierung.

## Offene Punkte

- [ ] PO-Flag (non-blocking): Spreadsheet-Spalten-Layout plus Personen-
  identifier — Default Kopfzeile: person_email, course_title, course_date,
  attended, result, valid_from, valid_until, device_model (optional);
  Personen-Match per E-Mail.
- [ ] PO-Flag (non-blocking): Booking-Zeilen — Default NEIN (AC1 listet
  Person/Kurs/Datum/Resultat; Fill Rate für migrierte Historie wäre leer;
  PO-Vermerk 25287.1 ist Seam-Verfügbarkeit, nicht Pflicht).
- [ ] PO-Flag (non-blocking): fehlende Kurse/Termine im Katalog — Default
  anlegen (Kurs mit Marker, Termin closed); Alternative: nur matchen plus
  Report.
- [ ] PO-Flag (non-blocking): device_model-Spalte — Default mappen falls
  vorhanden; ohne Modell sichtbar als Historie, aber nicht in der
  Modell-Statistik.
- [ ] PO-Flag (non-blocking): Capacity für migrierte Termine — Default 1
  (nicht im Scope; closed-Termine inert).
- [x] Mechanik: Apex-Batch plus StaticResource plus systemWrite-Guard-Escape
  (ADR — Data-Loader-Pfad ist durch die Guards versperrt).
- [x] Idempotenz (AC5): Dedup je natürlichem Schlüssel (Kontakt plus Termin;
  Qualifikation über Attendance-Link plus Re-Run-Zähler).
- [x] Sichtbarkeit: 578-Form 1:1 (Share-Insert gemessen), Sharing unverändert
  (25215 wörtlich).