# SCRUM-582 Notizen (Tester)

## Status: BLOCKED — Test-Org-Datenspeicher Erschoepft (01.01.2027 ~04:05)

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
  PAPIERKORB (frueher geloeschte Daten, bis Purge behalten) oder
  Feld-Historie. Papierkorb ist per API nicht abfragbar; Leeren nur via
  Setup-UI (Human-/DevOps-Aktion).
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

### commits
- b8a6917 Test-Skripte (prep/run/verify)
- (naechster) Notizen + Probe-Evidenz