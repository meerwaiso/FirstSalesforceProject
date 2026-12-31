# SCRUM-577 Notizen (tester-agent)

## Org-Stand (gemessen 31.12.2026 via sf, Test-Org)
- Klassen in Org: CourseViabilityBatch, CourseViabilityScheduler, DateDecisionGuard,
  DateCancellationService, RebookingNotifier, ViabilityNotifier,
  SCRUM577_ViabilityRebookingTest (13 Methoden, AC-zu-Methode 1:1 im Design-Doc).
- PSA: SCRUM577_Viability_Control an beide Nutzer (2 Zeilen).
- Felder in Org: Course_Date__c Decision__c + Viability_Notified__c;
  Course__c Program_Owner__c; Booking__c Rebooking_Of__c.
- CourseDateTrigger: Decision-Guard in before update, Kaskade in after update
  (nur Transition NACH Cancelled) — wie designt (ein Trigger pro Objekt).
- Labels ( fuer E2E): 'Decision', 'Viability Notified', 'Program Owner', 'Rebooking Of'.
- PS-Form: 574-PS = Decision read-only + Program_Owner edit; 577-PS = Decision
  edit, Marker/Program_Owner/Rebooking_Of read-only.

## Testplan (live, Pruefframe 25242)
- Seed: 2 Kurse (A 'Batch', B 'Rebook'), 5 Termine:
  B1 (2027-01-14, cap 10, Min 5, 2 Booked -> unter Minimum),
  B2 (2027-01-14, cap 8, Min 5, 5 Booked -> ausreichend),
  C1 (2027-01-20, cap 3, 5 Buchungen: A,B,C Booked + D,E Waiting),
  C2 (2027-01-25, cap 2), C3 (2027-01-31, cap 3).
  B1/B2 unterschieden ueber Capacity (gleiches Datum = Batch-Fenster TODAY+14).
- Batch: Database.executeBatch manuell (System.schedule = Release-Org-Step,
  Batch NICHT gescheduled). Erwartung: B1 Marker true, B2 false.
  Idempotenz: zweiter Lauf -> Marker unchanged (starker Nachweis via
  Dev-Test-Seam testAC1_marker_idempotent).
- Kaskade: C1 Decision Open->Cancelled als CLI-User (Course-Owner,
  Program_Owner__c blank -> resolved owner = CLI-User = Guard ok).
  Erwartung: 5 alte Buchungen Cancelled+Company, 5 Fees Company/0 EUR
  (Policy-Singleton 10/3/50/100 existiert), Rebook: A,B -> C2 (cap 2),
  C,D,E -> C3 (cap 3, Überlauf-Nachweis), Status Booked + Rebooking_Of__c gesetzt.
- Guards live: C1 nach Kaskade = Cancelled terminal -> Capacity-Edit und
  Decision-Zurücksetzen muessen addError liefern; B2 Held->Open Roundtrip ok.
- Negativ-Zugriff: SCRUM577_TesterAccessTest.cls (describe-basiert Haus-575/576;
  CLI-User ist Admin -> isUpdateable immer true, Developer-Notiz 6 — runAs
  Standard-User ist die verlaessliche Probe).
- E2E UI: Layout-Rendition (Architects einziger org-seitig ungepruefter Punkt):
  Course-Date-Page 'Decision' + 'Viability Notified', Course-Page 'Program Owner',
  Booking-Page 'Rebooking Of'.
- AC4-Wortlaut ('IHR NEUER TERMIN:' + 'kostenneutral'): Seam-Assertion im
  Dev-Test testAC4_bucherBenachrichtigt (Suite 13/13 vom Architect am Head
  a162728 verifiziert, Testklasse unverändert in df2c284 — Evidenz gilt).

## Pitfalls (aus Developer-Notizen, uebernommen)
- Sharing-Realitaet: ProgramOwner != Course-Owner -> Sharing blockiert VOR dem
  Guard (INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE) — Pfad ist Release-Org-Step,
  live nur Owner-Pfad pruefen (Architect-Framework).
- Notifier: Subject-Cap 180 + Bundle-Cap 10 (STRING_TOO_LONG faerbt DML ab);
  Seam nur an EINER Stelle (notify-Methode).
- Rebooking_Of Self-Reference -> CIRCULAR_DEPENDENCY vor dem Guard.
- MIXED_DML beide Richtungen; Fixture-DML inside runAs oder @testSetup.
- ASCII-only in Apex-Quellen; '*/' in Docblocks verboten.

## finales Ergebnis 31.12. 21:19 (Tester) — URTEIL GRUEN
- AC1 live: B1 (2 Booked < Min 5) Marker TRUE, B2 (5 >= 5) false; Fenster
  TODAY+14 = 2027-01-14 bestaetigt; zweiter Batch-Lauf: Marker stabil.
- AC2 live: C1 Open->Cancelled durch Owner (CLI-User, Course-Owner-Pfad) ->
  Kaskade feuert; Terminal-Guards: Capacity-Edit UND Decision-Zuruecksetzen
  beide BLOCKED ('SCRUM-577: a cancelled course date is terminal');
  Held-Roundtrip B2 Open->Held->Open ok. ProgramOwner != Course-Owner-Pfad:
  sharing-blockiert bis Release-Org-Step (Dev-Notiz 1) — nicht als fremder
  Nutzer live geprobt (Architect-Framework).
- AC3 live: 5 alte Buchungen Cancelled+Company; 5 Fees Company/0 EUR (Base 300,
  Policy 10/3/50/100); Rebook A,B -> C2 (cap 2), C (Ueberlauf) + D,E (Waiting)
  -> C3 (cap 3), alle Booked mit Rebooking_Of__c-Link; Order Booked-first +
  Waiting-FIFO erhalten (Kontakt->Termin-Zuordnung verifiziert).
  ANOMALIE (ehrlich): der Readback-Teil des Cascade-Skripts hat keine
  OLD/FEE/REBOOK-Zeilen gedruckt (Ursache ungeklaert) — Beweis ist die
  direkte Org-Query (python), alle Werte wie erwartet.
- AC4: Seam-Assertion im Dev-Test testAC4_bucherBenachrichtigt (Wortlaut
  'IHR NEUER TERMIN:' + 'kostenneutral', PO 25238) — Suite 13/13 vom
  Architect am Head a162728 verifiziert, Testklasse in df2c284 unveraendert.
  Live: Mail-Zustellung in Test-Org nicht verifizierbar (Haus 537).
- Negativ-Zugriff SCRUM577_TesterAccessTest: 3/3 Pass, 100 %. BEFUND
  (Iteration 1): isAccessible spiegelt die Objekt-Permission aus Profil/PS —
  OWD Read gewaehrt KEINEN Objektzugriff ohne Permission; Negativ-Test
  prueft jetzt die schaerfere Objekt-Grenze + die Feld-Asserts.
- E2E Layout-Rendition: 3/3 Pass (Run 21:19, 29 s) — Decision/Viability
  Notified (Course-Date), Program Owner (Course), Rebooking Of (Booking,
  Probe: listitem mit Link BKG-0018). FLAKE-Records: 21:16 Timing
  (Booking-Seite-Felder malen ~6 s nach Header, 2.5 s-Wait zu kurz),
  21:17 Tab-waitTimeout = Session-Variance (Probe gruen + frischer
  Voll-Lauf gruen). Fix: expectFieldVisible (Haus-Helper, Auto-Wait 15 s).
- Org-Rueckstand: keine Feiertags-/Policy-Seiteneffekte; Fixtures bleiben
  als Evidenz stehen (idempotenter Seed); Policy-Singleton unveraendert.
- PR #320, CI muss auf dem finalen Head gruen sein vor Merge (DevOps).

## Haus-Regeln (uebernommen)
- Deploy != Assign; runAs enforcet keine Object-Permissions im Test-Kontext;
  NoTestRun-Deploy + separater Lauf fuer Testklassen-Iteration (Rollback-Pitfall).