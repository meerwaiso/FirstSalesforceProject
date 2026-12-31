# SCRUM-577 Design — Viability Check und Rebooking

Story: Zwei Wochen vor einem Termin wird geprüft, ob genug Leute gebucht sind; unter der
Mindestteilnehmerzahl benachrichtigt das System den Verantwortlichen des Schulungsprogramms,
der den Termin halten oder absagen kann. Bei Absage werden alle Betroffenen (Booked und
Waiting) in der ursprünglichen Reihenfolge auf den nächsten passenden Termin desselben Kurses
umgebucht, und jeder ursprüngliche Bucher erfährt, was mit seinen Leuten passiert ist.

Verbindliche Build-Spec. Quellen: Ticket-ACs, PO-Kommentar 25198 (CRUD/FLS/Sharing),
PO-Carry-over 25235 (575-Promotion-/Notifier-Pattern, Ruling-3-Empfängerkette, 576-fee-
Semantik: viability-cancelled = company-initiated = niemand zahlt), User-Brief.
Ist-Stand gemessen auf origin/master d05b625 (574+575+576 gemergt).

## Goal

Ein nightly Batch meldet unterbesetzte Termine zwei Wochen vorher dem Programm-
Verantwortlichen; seine Absage löst eine Kaskade über alle Buchungen aus (company-reason, gratis nach 576)
und bucht Booked-first + Waiting-FIFO automatisch auf die nächsten freien Termine desselben
Kurses um; jeder Bucher wird über das Ergebnis seiner Leute benachrichtigt.

## ADR: Apex statt Flow (Pflicht-Doku)

- Timing-Logik (T-14-Fenster, Booked-Aggregat, Marker-Idempotenz) ist Batch-Logik;
  house-Form sind Scheduler+Batch-Paare (DemoReservationScheduler/553, KontingentNotify),
  nicht Flows.
- Die Absage-Kaskade (alle Buchungen eines Termins stornieren + Rebook-Engine über
  mehrere Zieltermine mit Kapazitäts-Locks) ist Cross-Record-Bulk-Logik mit Zeilen-
  sperren — 1:1 das 575-Haus-Pattern (BookingPromotionService: FOR UPDATE, Lock-Reihen-
  folge nach Id, isPromoting-Flag). Flows haben hier wiederholt Deploy-/Schema-
  Probleme verursacht (House-Regel: Apex über Flow bei nicht-trivialer Logik).
- Kein Flow-Artefakt in diesem Ticket; apiVersion-Konvention entfällt.

## Komponenten

- **CourseViabilityScheduler + CourseViabilityBatch** (neu): nightly, Fenster
  Date__c = TODAY+14, Decision__c = Open, Min_Participants__c gesetzt, Marker false →
  Booked-Aggregat (EINE gruppierierte SOQL, keine in Schleifen) → unter Minimum →
  Notifier + Marker true. CRON-Vorschlag `0 0 5 * * ?` — 03:00 (GroupRollup), 04:00
  (550-Proposal), 04:30 (553), 06:00 (OpportunityOverdue) sind house-reserviert;
  Developer prüft kollidierende Jobs in der Org (System.schedule-Liste), Org-Step
  gehört Test-Org=Developer / Prod=DevOps (House 550: ohne System.schedule läuft
  nichts).
- **DateDecisionGuard** (neu, in CourseDateTrigger verdrahtet — ein Trigger pro Objekt,
  574-Hausregel): (a) Decision__c-Wechsel nur durch die aufgelöste ProgramOwnerPerson
  (Program_Owner__c ?? Course.OwnerId), sonst addError; (b) Decision__c = Cancelled ist
  terminal (kein Feld eines cancelled Termins änderbar, Decision kann nicht zurück);
  (c) Viability_Notified__c und Rebooking_Of__c system-verwaltet (addError bei
  User-Edit — Haus-576-SYSTEM_MANAGED-Muster); (d) Held ist von Open aus erreichbar,
  Open von Held zurück (Halten ist kein Point of no Return).
- **DateCancellationService** (neu): Kaskade für einen Termin — alle Booked+Waiting
  -Zeilen des Termins laden (Requested_At, Id sortiert = ursprüngliche Reihenfolge),
  Status → Cancelled + Cancellation_Reason__c = Company (system-Flag wie 575 isPromoting,
  damit der 575-Staff-Edit-Guard nicht zugreift) → 576-Hook erzeugt Fee-Zeilen mit Grund
  Company = 0 EUR (niemand zahlt, PO-Carry-over 25235/Ruling 1) → Rebook-Engine →
  Notifier an jeden ursprünglichen Bucher (Ruling-3-Kette). Ein DML-Schritt für die
  Stornos, ein für die Rebooks. Bewusst als Service-Method gebaut: eine spätere
  generelle Terminabsage (nicht-viability) kann dieselbe Kaskade aufrufen — Scope
  dieser Story bleibt die viability-Absage.
- **Rebook-Engine in DateCancellationService** (neu): Zieltermine = gleicher Kurs
  (Course__c), Date__c >= TODAY (575-Naht: keine Vergangenheit), Decision__c !=
  Cancelled, aufsteigend nach Date__c; pro Zieltermin Zeile mit SELECT ... FOR UPDATE
  sperren (Lock-Reihenfolge Id-sortiert, Haus 566/575), Booked-Zähler gegen Capacity__c;
  Reihenfolge der Umzubuchenden: alte Booked (nach Requested_At, Id) ZUERST, dann alte
  Waiting (nach Requested_At, Id); Insert der neuen Buchungen mit Status Booked +
  System-Flag (575-Guard „Waiting→Booked nur System" wird über das Flag passiert wie
  bei der Promotion), Rebooking_Of__c = alte Buchung (Audit-Spur), Contact/Kurs/Konto
  1:1 übernommen. Füllt den nächsten Termin bis Capacity, Überlauf in den nächsten;
  keine Zieltermine/keine Plätze → Outcome „kein Termin angeboten", nur Notifier-Log.
  Konstanter SOQL-Abfall pro Aufruf, keine SOQL in Schleifen (Zieltermine VOR der
  Schleife laden).
- **ViabilityNotifier + RebookingNotifier** (neu, Haus-553-Shape wie
  BookingPromotionNotifier): FeedItem auf dem relevanten Record + Inline-Mail
  (Messaging.SingleEmailMessage — kein EmailTemplate-Verzeichnis im Repo), Test-Seam
  (@TestVisible-Liste der gesendeten Mails). Empfänger: viability → aufgelöste
  ProgramOwnerPerson, Fallback inaktiv/leer → Log-only (Ruling-3-Muster); Rebooking →
  je Buchung der ursprüngliche Bucher (CreatedById), Fallback aktiver Kontoeigentümer,
  weder → Log-only (Ruling 3/25217 wörtlich).
- **Testklasse SCRUM577_ViabilityRebookingTest** (neu): AC-zu-Methode wie 575/576
  (Liste unten), alle Fixtur-DML inside runAs des schreibenden Users (Haus-574/576-
  Owner-Pattern — MIXED_DML-Reihenregel aus docs/SCRUM-576-notizen.md: Setup-DML und
  Business-DML in KEINER Richtung mischbar).

## Datenmodell (neu/geändert, gemessen auf d05b625)

- **Course__c.Program_Owner__c** — Lookup(User), optional, Label „Programm-
  verantwortlicher". Der Verantwortliche ist pro Kurspersonsone; Blank → Fallback
  Course__c.OwnerId (gemessener Ist-Zustand: Course__c hat heute KEIN Owner-Feld außer
  dem Standard-OwnerId, und keine Programm-Person). Pflege: SCRUM574_Training_Management
  (edit) + SCRUM577_Viability_Control (read).
- **Course_Date__c.Decision__c** — Picklist (restricted GVS **SCRUM577_Date_Decision**:
  Open (Default) / Held / Cancelled), Label „Terminentscheidung". 574-Design Zeile 34:
  „cancellation in 576/577 is a status, never a delete" — genau dieses Feld. Trigger-
  Guard-owner-gated (s.o.).
- **Course_Date__c.Viability_Notified__c** — Checkbox, system-verwaltet (Marker gegen
  Doppel-Benachrichtigung bei mehrfachen Batch-Läufen; Batch schreibt per SYSTEM_MODE
  + Static-Flag).
- **Booking__c.Rebooking_Of__c** — Lookup(Booking__c), system-verwaltet, nur von der
  Rebook-Engine gesetzt (Audit: welche alte Buchung wurde umgebucht; Tester und 581
  können die Spur folgen).
- bookingStatus-Picklist (SCRUM575_Booking_Status: Booked/Waiting/Cancelled) UNVERÄNDERT
  — kein neuer Status „Offered" (siehe Offer-Semantik unten).
- Cancellation_Reason__c GVS UNVERÄNDERT — Company existiert bereits (575/576), die
  Kaskade setzt genau diesen Wert.

## Offer-Semantik — Design-Default + Flag für den PO (non-blocking)

Der Tickettext sagt „offered ... automatically", 25198 sagt „rebooking offers are
system-created, not manually editable". Zwei Lesarten:
(a) **Auto-Rebook (GEWÄHLT):** die Buchung entsteht automatisch auf dem nächsten
 freien Termin (Status Booked); wer die ablehnt, wird von Staff mit Grund Company
 storniert (= company-initiated Kette, gratis nach 576 — dokumentierter Decline-Pfad).
 (b) Zustimmungs-Flow: Offer-Record/Wartestatus + Annahme-Aktion + Ablauf — zusätzlich
 Objekt, Confirmed-Semantik und Kapazitätsfrage (belegt ein Offer einen Platz? dann
 blockiert er echte Buchungen; dann nicht, dann Überbuchungs-Risiko bei Zusage).
Gewählt wird (a): weniger Mechanik, keine Kapazitäts-Ambiguität, „automatically" wörtlich
erfüllt, Ablehnung über den existierenden 575/576-Storno-Pfad gratis-abwickelbar.
**Flag an PO (non-blocking, ein-Zeilen-Ruling):** (a) oder (b)? Bei (b) ist das ein
Design-Revision-Ticket (neues Objekt + Flow-Alternative), kein Tweak. Build startet mit
(a); das Rebook-Insert ist der einzige Umschreibe-Punkt, falls der PO (b) rulingt.

## Permission Sets (kein Profil-Edit; FLS nie geerbt)

- **SCRUM577_Viability_Control** (neu) — die Boundary „decide cancel or hold: training
  programme owner only" (25198) plus Marker-Sicht:
  - Course_Date__c: Decision__c read+edit, Viability_Notified__c read, Object-Read für
    Course_Date__c und Course__c (required/MD-Felder exempt — Haus-505-Messung:
    fieldPermissions auf required-Feldern ablehnt die Plattform).
  - Booking__c: Rebooking_Of__c read (Spur auditierbar), Object-Read (Bestandsrechte
    der Bucher-PSen decken die übrigen Felder).
  - Zuweisung: die Programm-Verantwortlichen (Org-Step bei Release: DevOps weist der
    Person zu; Test-Org: beide Testnutzer halten die PS, Read-back vor Handoff —
    Haus-Regel „Deploy ≠ Assign"). Die Personen-Gate im Guard (nur aufgelöste
    ProgramOwnerPerson darf Decision__c ändern) bleibt Defense in Depth über der PS.
- **SCRUM574_Training_Management** (erweitern): Program_Owner__c edit auf Course__c
  (wer den Verantwortlichen pflegt) — eine fieldPermissions-Zeile.
- **575-PSen (Booking_Staff / Booking_Viewer): KEINE Änderung.** Rebook-Zeilen sind
  normale Booked-Buchungen; Sicht für Bucher/Kontoteam folgt aus 575. Decision__c und
  Marker bleiben der new PS vorbehalten (Staff sieht den Terminstatus über Object-Read
  der 574-Gruppe — falls 574-Staff-PS Course_Date__c-Read hat, ist Decision__c dort
  optional read-enablebar; Developer prüft die bestehende 574-PS und entscheidet
  nach dem Haus-Muster „read for visibility, edit for control" — decision-edit nur
  in SCRUM577_Viability_Control).

## Sharing

- Keine OWD-Änderung an Bestandsobjekten (Course_Date__c/Booking__c unverändert von
  574/575). Course__c unverändert. Neue Felder erben das Record-Sharing der Objekte.
- Notifications gehen an die Programm-Verantwortliche und die buchenden Staff
  (CreatedById) — interner Versand, kein External Sharing (25198 wörtlich).
- Kaskaden-Schreibpfade laufen SYSTEM_MODE (Haus 521 ADR-3): der lösende Owner hat
  ggf. kein Course_Date__c-Write über die 574-Gruppe hinaus — Row-Locks und DML wirken
  im System-Kontext; dasselbe Muster wie 575-Promotion (dokumentiert dort).
- Kontoeigentümer-Sicht erbt 575-Ruling 2 (Zuweisungsliste beim Release, DevOps-Org-
  Schritt) — keine neue Sharing-Mechanik in 577.

## Governor-Limits (Pflicht-Doku)

- Batch: EINE gruppierierte Aggregat-SOQL pro Lauf (Booked-Zähler je Termin im Fenster),
  Termin-Liste klein (T-14-Fenster eines Nachttags), Marker-DML in EINEM Schritt
  (SYSTEM_MODE). Keine SOQL in Schleifen.
- Kaskade: pro cancelled Termin — 1 Lock-SOQL (Buchungen, Id-sortiert), 1 Zieltermin-
  Abfrage (VOR der Schleife), pro Zieltermin 1 FOR-UPDATE-Lock + 1 Zähl-Aggregat
  (Zieltermine sind wenige; Schleife über Zieltermine ist konstant bounded, nicht
  über Datensätze). Storno-DML ein Schritt, Rebook-Insert ein Schritt. Notifier-Ziele
  in einer Sammel-SOQL.
- 200-Stornos-Bulk-Test wie 576 (ein Triggerlauf, keine Recursion): Kaskade läuft über
  den Decision__c-Wechsel (ein Termin), nicht über 200 Termin-Wechsel — Bulk-Grenze
  liegt auf Buchungen pro Termin (durch Capacity+Queue bounded).
- Recursions-Grenze: Storno-Updates der alten Buchungen feuern 576-Fee-Hook (erwünscht,
  Fee=0) und 575-Promotion-Hook (Kapazitäts-UNTERbietung durch Storno → Promotion auf
  ANDERE Termine — ACHTUNG: bei einem gecancelten Termin muss die Promotion-Kaskade
  RUHIG stellen, damit nicht parallel zur Rebook-Engine promotionen läuft. Design:
  DateCancellationService setzt das 575-System-Flag für den Kaskaden-Kontext (wie
  isPromoting), BookingHandler überspringt die Promotion für Buchungen eines Termins
  mit Decision__c = Cancelled. Developer verifiziert die genaue Verdrahtung gegen
  BookingHandler.handleAfterUpdate (gemessen: Transition → Cancelled sammelt Termine,
  ruft Promotion UND Fee).

## Test-Liste (PR-Gate, AC-zu-Methode)

- testAC1_unterMinimum_benachrichtigtOwner: Termin T-14, Booked < Min → Owner-Notifier
  fired (Seam), Marker true; Booked >= Min → kein Notifier, Marker bleibt false.
- testAC1_marker_idempotent: zweiter Batch-Lauf → kein zweiter Notifier.
- testAC2_ownerCancel_and_ownerHold: Decision Open→Cancelled durch ProgramOwnerPerson
  OK; durch fremden Nutzer addError; Open→Held OK; Held→Open OK; Cancelled terminal.
- testAC3_rebook_orderAndCapacity: 3 Booked + 2 Waiting auf cancelled Termin, nächster
  Termin Capacity 2 → Buchungs-Reihenfolge Requested_At (Booked zuerst, dann Waiting),
  Überlauf in zweiten Termin; alte Zeilen Cancelled+Company, Fee=0 je Zeile (576-Hook
  mit läuft).
- testAC3_keinZieltermin_outcomeLog: keine freien künftigen Termine → kein Rebook, Log-only
  Outcome, alte Buchungen trotzdem Cancelled+Company.
- testAC4_bucherBenachrichtigt: je alte Buchung der CreatedById-Notifier (Ruling-3-
  Kette: inaktiver Bucher → Kontoeigentümer; weder → Log-only) — Seam-Assertions.
- testSystemManaged_felder: User-Edit auf Viability_Notified__c / Rebooking_Of__c →
  addError (Haus-576-Muster).
- testBulk_200Buchungen_einKaskadenlauf: 200 Buchungen auf einem Termin → ein
  Kaskadenlauf, keine Recursion, Promotion-Ruhestand (575-Flag).
- testFls_negativeAccess: Nutzer ohne SCRUM577_Viability_Control → Decision__c/Marker
  nicht editierbar (describe-basiert wie 576-Tester-Approach); 575-PS-Inhaber sehen
  Rebook-Zeilen wie normale Buchungen.
- testPastDate_naht: Termindaten mit Date__c < TODAY werden von Batch UND Rebook-
  Zielwahl übersprungen (575/582-Naht).

## 582-Migrationsnaht (Pflicht, PO-Carry-over)

Migrierte Historie (582) setzt Decision__c = Open und feuert KEINE Transitionen →
keine Kaskaden, keine Notifier, keine Fees für Historie (dasselbe Argument wie 576:
zeilenweise migrierte stornierte Buchungen feuern keine Transition). Rebook-Zielwahl
überspringt Vergangenheit (Date__c >= TODAY). Explizit gesetzter Status bei Migration
wird respektiert (575-Status-Feld-Doku) — Decision__c-Default Open bleibt.

## Offene Punkte

- [ ] Offer-Semantik (a) Auto-Rebook vs. (b) Zustimmungs-Flow — PO-Ruling non-blocking,
  Build startet mit (a), Umschreibe-Punkt isoliert (s.o.).
- [x] CRON-Kollision — Developer prüft die Org-Job-Liste beim Implementieren (Vorschlag
  05:00, house-reserviert sind 03:00/04:00/04:30/06:00).
- [x] 574-PS-Read für Decision__c visibility — Developer entscheidet nach Haus-Muster
  (read-enable ja, edit nur in der neuen PS).

## Release-Org-Steps (Pflicht-Doku, Review 25240)

Laufzeit-Steps, die KEIN Deploy traegt — bei Release ausfuehren:

1. **CRON-Schedule**: `System.schedule('SCRUM-577 CourseViabilityWatch', '0 0 5 * * ?', new CourseViabilityScheduler());` — 05:00 ist der einzige house-freie Slot (reserviert: 03:00 GroupRollup, 04:00 550-Proposal, 04:30 553, 06:00 OpportunityOverdue). OHNE diesen Step laeuft der Code deployed, aber nie (Haus 550). Test-Org: Developer nach Absprache; Prod: DevOps beim Release.
2. **Sharing-Konfig ProgramOwner**: eine aufgelöste Owner-Person, die nicht Course-Owner ist, hat per OWD (Course__c Read, Course_Date__c ControlledByParent) KEINEN Record-Zugriff fuer die Decision-Aenderung — Sharing blockiert vor dem Guard. Wer als ProgramOwner ungleich Course-Owner entscheiden soll, braucht Sharing (Regel/Hierarchie): Release-Org-Step, keine Code-Aenderung (Review 25240, Befund 1).
3. **Lightning-Platzierung**: LRP-Platzierung der Course-/Course_Date-/Booking-Felder aus 574/575/576/577 — Org-Step bei Release (LRP-Dateien liegen nicht im Source).
4. **PS-Zuweisungsliste Prod**: `SCRUM577_Viability_Control` an die Programm-Verantwortlichen zuweisen (zuzueglich der 574/575/576-PS je Rolle). Test-Org: an beide Nutzer zugewiesen, Read-back in 25237. Deploy ist nie Assign.
