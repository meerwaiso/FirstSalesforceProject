# SCRUM-575 Notizen (tester-agent)

## Org-Stand (gemessen 31.12.2026 via sf, Test-Org)
- Booking__c vorhanden (EntityDefinition), BookingTrigger deployed (ApexTrigger).
- PSA: SCRUM575_Booking_Staff + SCRUM575_Booking_Viewer an JEDE BOTH users
  (005WU000017tEKLYA2 devops-agent, 005WU000017tBhRYAU Meerwais) — 4 Zeilen.
- TabDefinition: Booking__c vorhanden. Layouts: Course_Date Layout hat die
  Bookings-RL (Booking__c.Course_Date__c, Spalten inkl. Requested_At__c),
  Retrieve-Diff Org vs Branch = 1 Zeile (Zeilenende) KEIN Feld-Drift.
  Booking__c-Layout in Org vorhanden (Retrieve ok).
- Booking__c Records: 0 (sauber).

## Developer-Testklasse SCRUM575_BookingWaitlistTest (588 Zeilen)
11 Testmethoden + setup (Architect-Zaehlernotiz bestaetigt: 12/12 im Kommentar
= 11 Methoden + Klassenkoerper-Markierung; "Tests Ran" zaehlt setup mit).
Methoden: testAC1_kapazitaet2_dreiBuchungen_fifo, testAC2_storno_promot_und_benachrichtigung,
testKapazitaetSenkung_unterBooked_blockiert (Ruling 1), testNotifier_fallback_kontoeigentuemer
(Ruling 3), testNotifier_ohneEmpfaenger_nurLog (Ruling 3), testAC3_mehrerePromotionen_und_kapazitaetserhoehung,
testAC4_letztePlace_dannWaiting, testGuards_requestedAt_status_contact, testMigrationNaht_und_vergangenerTermin,
testFls_ohnePs_undViewer, testBulk_200Buchungen_einTriggerlauf.
- testFls (Zeile 519-550) gelesen: describe-basiert (isAccessible/isCreateable/isUpdateable) —
  Developer hat gemessen (Diag 707WU00001e0frg): runAs enforcet IM TEST-KONTEXT
  weder DML noch SOQL gegen Object-Permissions. DML-Gate wirkt erst live.
- LUECKEN fuer eigene Tester-Klasse:
  1. Contact__c FIELD-FLS (PII-Gate) nicht abgedeckt: ohne PS unsichtbar,
     Viewer liest Name, Staff lesen+schreiben.
  2. Ruling-1-Guard unter FREMDEM PS-Satz: nur-574-Management-Nutzer senkt
     Kapazitaet unter Booked-Zahl -> saubere Guard-Meldung ('SCRUM-575: Capacity'),
     nicht Access-Fehler. Live-Dimension (insufficient-access) im Apex-Test
     nicht beweisbar (runAs-Messung s.o.) -> ehrliche Einschraenkung notieren.

## Guard-/Notifier-Fakten (gelesen)
- BookingCapacityGuard addError-Text beginnt: 'SCRUM-575: Capacity (' ...
- BookingHandler: 'SCRUM-575: Contact is required...', 'SCRUM-575: Requested_At__c is system-managed...'
- Notifier-Seam: @TestVisible public static List<Notice> sentInTest (Zeile 48).

## Fixture-Plan (E2E, AC5 UI-Nachweis)
- Seed: tests/e2e/scr575-e2e-seed.apex (idempotent; Title/Name-Match in Memory)
- Eigener Kurs 'TEST-SCRUM575 E2E Kurs' + Termin (Capacity 2, Zukunft, ohne Trainer)
- 3 Kontakte an 'TEST-SCRUM575 E2E Kunde': A/B -> Booked, C -> Waiting (Reihenfolge = Requested_At)
- UI: Course_Date-Record-Page -> Related-Tab -> Bookings-RL mit 3 Zeilen
  (Status + Kontaktname sichtbar). Lightning-Platzierung bleibt DevOps-Org-Schritt
  (Classic-Fallback rendert, 574-Praezedenz).

## Haus-Regeln aus Developer-Notizen (uebernommen, gemessen)
- 'Deploy Succeeded' != Org steht aktuell — nach jedem Patch neu deployen + Org-Diff.
- ASCII-only in Apex-Quellen (em/en-Dashes verboten, House-Scan vor Commit).
- MIXED_DML: Setup-DML (User/PSA) zuerst, Business-DML in runAs; User-Deaktivierung
  (Setup) nach Non-Setup-DML ok, umgekehrt nicht.
- addError wirkt nur in before-Triggern.