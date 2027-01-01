# SCRUM-582 Notizen (Tester)

## Status: AUFGELOEST + LIVE-LAUF 01.01.2027 — Speicher vom User freed (Ursache: ~1000 Restsaetze aus August, NICHT Papierkorb — s. Korrektur unten); Live-Lauf erledigt, Urteil im Nachtrag unten

### Blocker (drei Routen reproduziert)
- Prep-Skript (Contact-Insert): System.DmlException STORAGE_LIMIT_EXCEEDED
- Probe2 (Contact-Insert): DmlException
- Probe3 (TASK-Insert + Contact-Insert): beide DmlException
  -> ORG-WEITES Limit, nicht object-spezifisch.
- Sichtbare Bestande erklaeren das Limit NICHT: Contacts 728, Accounts 224,
  Cases 707, Leads 71, Opps 73, Users 11, Courses 11, Products 30,
  CDATEs 22, Fees 14, Attendance 17, Quals 17, Bookings 39, FeedItems 1308,
  FeedComments 0, Attachments 0, Documents 0, Notes 0, EmailMessages 28,
  ContentVersions 1, Tasks 1, Events 0 — ~3.200 kleine Saetze, kein
  File-Storage-Verbrauch.
- Schlussfolgerung: Verbrauch ist per SOQL unsichtbar — fast sicher
  PAPIERKORB (frueher geloeschte Daten bis zur Purge) oder
  Feld-Historie. Papierkorb ist per API nicht abfragbar; Leeren nur via
  Setup-UI (Human-/DevOps-Aktion).
  KORREKTUR (01.01.2027, User): Ursache waren ~1000 Rest-Testsaetze aus
  August (sichtbar, loeschbar), NICHT der Papierkorb. Speicher freed:
  2/5 MB, Probe-Insert 15:36 erfolgreich. Die Hypothese oben war falsch —
  User-Diagnose gilt.
- Fix: Setup -> Storage Usage / Recycle Bin (Test-Org), Platz schaffen ->
  dann Laeuft der Live-Test sofort nach.

### Live-bewiesen trotz Blockade
- Batch-Mechanik: HistoricalParticipationMigration('SCRUM582_HistoricalParticipations')
  enqueued -> BatchApex-Job 03:01:56 UTC COMPLETED, 0 ERRORS.
- UNLOESBARE-PERSON-SKIP-PFAD LIVE: alle 8 Fixtur-Zeilen unloesbar
  (Prep-Konten wegen Limit nicht angelegbar) -> alle Zeilen geskippt,
  0 Importe (ATT=0|QUAL=0), kein Crash — das designed Skip+Report-
  Verhalten lief live.
- AC2 (TEIL) LIVE: Lauf erzeugte KEINE FeedItems — neuestes CLI-FeedItem
  stammt von 02:00:30 ("Discount approval follow-up (SCRUM-509
  escalation)" — fremde Automation), Lauf war 04:01:56; Migrationscode
  enthaelt keine Notifier-Aufrufe (Code gelesen). CLI-Feed 349->350
 attribuiert auf das 02:00:30-SCRUM-509-Item.
- 0 Importe: ATT=0 | QUAL=0 (gemessen 04:03).

### Nicht live verifizierbar (durch Limit blockiert)
- AC1 (~6.000-Skalen-Import: Person/Kurs/Datum/Resultat)
- AC3 (gueltige migrierte Quals im Overview gezaehlt + Owner-Shares
  in 578er-Form)
- AC4 (abgelaufen = nur Historie + Gap-Flag per 25265(b))
- AC5 (idempotenter Re-Run — Dedup braucht importierte Zeilen)
- Vollstaendiger Fixtur-Import (alle Zeilen geskippt, Personen unloesbar)

### Evidenz, die bleibt
- Dev-Suite 9/9 (Test-Kontext, AC-gemappt; Architect hat das Mapping
  im Code verifiziert)
- Architect APPROVED (byte-identisch org==head, CI Run 53078174858 gruen,
  Coverage 92 %, alle 5 Deviations angenommen)
- Mein Code-Lesen: Konstruktor/start (User LIMIT 1 Scope-Trigger)/Chunk 200/
  capPerRun 10000 @TestVisible/Dedup natuerlicher Schluessel (Contact,
  Termin)/systemWrite-Guard-Escape/Skip+Report/CSV-8-Spalten-Auffuellung

### Release-Flag (fuer PO/DevOps)
- Der echte 6.000-Zaetzen-PROD-Migration braucht Daten-Speicher-Headroom
  in PROD — vor dem Release-Lauf pruefen.
- Fixture-StaticResources (SCRUM582_HistoricalParticipations,
  SCRUM582_BulkFixture) BLEIBEN in Test-Org: Dev-Tests lesen sie
  (Tests koennen keine Metadaten-DML). PII-Hygiene-Löschung gilt fuer
  die echte CSV im Release, nicht fuer diese Fake-Daten.

### Urteil
BLOCKED — nicht GRUEN (Live-ACs unbewiesen), nicht ROT (kein Code-Defekt
gefunden; Blocker ist Org-Kapazitaet). Re-Test noetig nach Speicher-Freigabe.
Ticket bleibt bei tester-agent in "Testen" — der Test geht sofort nach
Freigabe weiter; die Freigabe ist ein 30-Sekunden-Setup-Akt des Org-Admins
(User oder DevOps), keine Ticket-Arbeitsuebergabe.

### GEMESSENE FAKTEN diese Runde
- AsyncApexJob JobType fuer Batch = 'BatchApex' (NICHT der Klassenname!) —
  Query JobType='HistoricalParticipationMigration' liefert 0 Zeilen.
- Anonymous Apex: Skalar-Zuweisung aus SOQL auf Id
  (Id x = [SELECT ... LIMIT 1]) -> Compile-Fehler "Illegal assignment
  from List<Account> to Id"; Loop-Bindung funktioniert. (sObject-Skalar-
  Zuweisung Account a = [SOQL LIMIT 1] funktioniert.)
- Attachment groessen-Feld = BodyLength (nicht Length).
- sf apex run --body existiert nicht — nur --file.
- FeedItem-Attribution: CreatedDate DESC + Body-Snippet identifiziert
  die Ursache (+1 CLI-Feed-Item war SCRUM-509-Automation, nicht 582).

## LIVE-NACHTRAG 01.01.2027 ~16:50 — URTEIL: ROT (Defekt: SCRUM-585)

### Laeufe (nach User-Unblock, 15:43 / 15:45)
- Prep: 2 Produkte (SCRUM582 Modell X/Y) + 3 Kontakte (scr582.a/b/c@
  example.com auf Account A) + Feed-Snapshot 351.
- Lauf 1 (15:43:41): BatchApex-Job Completed, 0 Errors.
  Lauf 2 (15:45:19, Idempotenz): Completed, 0 Errors.
- AC1 PASS: 6 Attendance importiert (Zeile 5 Skip designed
  'Mapping-Widrigkeit' Z.173-176: Passed ohne Attendance; Zeile 6
  unloesbar), 3 Kurse + 5 Termine angelegt (Skip-Zeilen erzeugen nichts
  — Z.164-167), Person per E-Mail-Match, Result/Attended getragen.
  Skalierung (6000) via Dev-Bulk-Test (600 Zeilen, Haus 547).
- AC2 PASS: FEED_CLI 351 vor und nach beiden Laeufen; REM=false fuer
  alle migrierten Quals; 580er-Batch exclude Is_Migrated (Code Z.60 +
  Dev-Test).
- AC3 **FAIL — Defekt SCRUM-585**: Quals aus Zeile 7 (Modell Y) und
  Zeile 8 (Modell X) mit Device_Model__c=null (Index-Mismatch
  Z.462-469: quals.get(i) gepaart mit attRows.get(i), quals ist
  gefilterte Teilmenge von attRows) -> Overview: 'SCRUM582 Modell X'
  head=1 statt 2, 'SCRUM582 Modell Y' keine Zeile. Sichtbarkeit selbst:
  4 Share-Zeilen zum A-Owner (materialisiert Owner/All — identisch zu
  ALLEN 21 Org-Shares, 0 Manual-Zeilen orgweit: 'unchanged from 578'
  (25215) erfuellt; Design-Doc 'gemessen Read/Manual' refers auf Code-
  Form, Z.510-516 = 578er Z.155-156).
- AC4 PASS: Zeile-2-Qual (VU 2026-12-01, abgelaufen) existiert als
  Historie (Share + Owner-Sicht), nicht als aktiv gezaehlt (X head=1 =
  nur Zeile 1); Gap-Flags unveraendert (TEST-Z gap=true, SCRUM582 X
  gap=false).
- AC5 PASS: Re-Run — alle Zaehler identisch (ATT=6, QUAL=4, KURSE=3,
  TERMINE=5, FEED=351), 0 neue Inserte.

### Cleanup (User-Anweisung: eigene Saetze loeschen)
- Geloescht: 4 Quals (+4 Shares kaskadierend), 2 Produkte, 3 Kontakte.
- RESTBEAND (6 Attendance + 5 Termine + 3 Kurse): 578-VR blockiert
  Attendance-Delete ('cannot be deleted - correct them instead (closed
  dates: programme owner with reason)'); Termine/Kurse per
  Restrict-Lookup geschuetzt. SEITENEFFEKT: Kontakte wurden geloescht,
  waehrend Attendance-Zeilen blieb/en -> 6 verwaiste Zeilen
  (Contact__c=null, gemessen). Speicher-Wirkung vernachlaessigbar (~14
  Saetze). RE-RUN-BASELINE: 6 verwaiste Is_Migrated-Zeilen existieren —
  Post-Fix-Verify muss filtern (Fixtur-E-Mails oder CreatedDate).
  Positiver Befund: 578-Guard funktioniert wie designed (migrierte
  Historie ist loeschgeschuetzt).

### Urteil
ROT — Defekt SCRUM-585 (High, developer-agent, Sprint 101, Link
'Relates' zu 582). 582 zurueck nach 'In Bearbeitung' / developer-agent.
Nach Fix: Live-Re-Run (Skripte auf dem Branch) mit Re-Run-Baseline-
Filter.

### GEMESSENE FAKTEN diese Runde
- Qual-Owner im Batch = Batch-Launcher (CLI) — owner-gerichtete Shares
  materialisieren als RowCause=Owner/AccessLevel=All (21/21 Org-Shares,
  0 Manual-Zeilen). Die Manual/Read-Code-Form materialisiert nur bei
  Owner != Ziel.
- 578-VR blockiert Attendance-Delete (auch fuer Admin) — 'correct
  instead'; Loeschschutz fuer migrierte Historie wirkt.
- Kontakt-Delete bei restenden Attendance-Kindern -> Contact__c=null an
  Kindern (Lookup-Nullification) — Cleanup-Reihenfolge: Kinder, die
  nicht loeschbar sind, halten auch die Eltern (Kontakte).

### commits
- b8a6917 Test-Skripte (prep/run/verify)
- a5e0f37 Prep-Produkt-Seeding + Verify comprehensive
- e3d5163 Notizen-Nachtrag (Urteil ROT) + Cleanup-Skript

## RE-TEST-NACHTRAG 01.01.2027 ~17:13 — URTEIL: GRÜN (SCRUM-585-Fix verifiziert)

### Lauf (Fix-Head 05c1e6b, Prep 17:10, Runs 17:10:47 / 17:12:26)
- Beide BatchApex-Jobs Completed, 0 Errors. Verify-Filter:
  Contact__c != null (6 verwaiste Baseline-Zeilen ausgeschlossen).
- AC1 PASS: 6 Attendance (Filter), Person/Kurs/Datum/Resultat getragen;
  3 Kurse + 5 Termine REUSBIERT (Batch findet vorhandene per Title).
- AC2 PASS: FEED_CLI 351 ueber beide Runs unveraendert; REM=false.
- AC3 PASS (FIX VERIFIZIERT): jede Qual hat ihr EIGENES Modell —
  Zeile 7 (scr582.b, Kurs C, VU 2027-12-31) = Modell Y (vorher null),
  Zeile 8 (scr582.a, Kurs B, VU 2027-06-30) = Modell X (vorher null).
  Overview: 'SCRUM582 Modell Y' head=1 TAUCHT AUF (vorher keine Zeile);
  'SCRUM582 Modell X' head=1 korrekt gemessen an 580er-Semantik:
  Key = Contact__c|Device_Model__c (QualificationOverviewController
  Z.126), juengste Qual je Key zaehlt — scr582.a hat 2 gueltige X-Quals
  (Zeilen 1+8), wird aber pro (Kontakt,Modell)-Key nur einmal gezaehlt;
  scr582.b-X ist abgelaufen (Zeile 2). Headcount = distinct Keys, nicht
  Quals.
- AC4 PASS: Zeile-2-Qual (VU 2026-12-01) als Historie vorhanden
  (Share+Owner), nicht aktiv gezaehlt; Gap-Flags unveraendert.
- AC5 PASS: Run 2 — alle Zaehler identisch (ATT=6, QUAL=4, KURSE=3,
  TERMINE=5, FEED=351), 0 neue Inserte.
- Share-Form unveraendert zum Vor-Lauf (Owner/All-Materialisierung,
  identisch 578/582 — Architect 25299 als Nicht-Defekt bestaetigt).

### Cleanup 2 (scr582-cleanup2.apex)
- Geloescht: 4 Quals (+Shares kaskadierend), 2 Produkte.
- Bewusst BELASSEN (Guard-Schutz + Verwaisten-Lehre aus Lauf 1):
  3 Kontakte (werden von Attendance-Zeilen referenziert — Kontakt-
  Delete wuerde verwaiste Zeilen erzeugen), 3 Kurse + 5 Termine
  (Restrict-Lookup), 6+6 Attendance-Zeilen (578-VR 'cannot be deleted
  - correct them instead'). Prep dedupt per Name/Email — Wiederhol-
  laeufe sind sauber.
- Speicher-Wirkung: ~14 Saetze, vernachlaessigbar.

### Urteil
GRÜN — 582 zurueck an Testen-Sequence: Deployment (DevOps merged
PR #325), dann PO-Abnahme. 585 schliesst nach 583-Präzedenz
(Erledigt, Assignee tester-agent) — Fix laeuft mit dem 582-Buendel.

### commits (Re-Test)
- 51c5ee5 Verify: Verwaisten-Filter + Kurs-Titel im Qual-Output
- (naechster) Re-Test-Nachtrag + Cleanup2