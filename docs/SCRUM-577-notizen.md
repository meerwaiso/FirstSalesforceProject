# SCRUM-577 Notizen — gemessene Fakten (Architekt-Design-Runde, 31.12.2026)

- master d05b625 = 574+575+576 gemergt (1139437, d72aae8, d05b625).
- Course_Date__c Felder auf master: Capacity__c, Course__c (MD→Course__c), Date__c,
  Location_Type__c, Min_Participants__c, Trainer__c. KEIN Status-Feld — 577 legt
  Decision__c an. 574-Design Zeile 34: „cancellation in 576/577 is a status, never a delete".
- Course__c Felder: Price__c, Qualification_Never_Expires__c, Qualification_Valid_Months__c,
  Title__c. Kein Programm-Owner-Feld → 577 legt Program_Owner__c an (Fallback OwnerId).
- Booking__c: Cancellation_Reason__c (GVS Customer/Company/Substitution), Contact__c,
  Course_Date__c, Requested_At__c, Status__c (restricted GVS SCRUM575_Booking_Status:
  Booked/Waiting/Cancelled; Waiting→Booked nur System via Flag).
- CourseDateTrigger (ein Trigger/Objekt): before insert/update = CourseDateHandler.enforceGuards
  (G1–G4) + BookingCapacityGuard.enforceNoOverbook (update); after update =
  BookingCapacityGuard.handleCapacityIncrease. 577 hängt Decision__c-Logik DORTAN (nicht
  zweiter Trigger).
- BookingPromotionService (575): FOR UPDATE mit WITH SYSTEM_MODE VOR FOR UPDATE (Syntax
  gemessen), Lock-Reihenfolge Id-sortiert, isPromoting-Static-Flag, 582-Naht:
  Date__c < TODAY wird übersprungen.
- BookingHandler.handleAfterUpdate: Transition → Cancelled sammelt Termine, ruft
  Promotion UND Fee (576). 577-Kaskade muss die Promotion für gecancelte Termine
  RUHIGSTELLEN (System-Flag), sonst Promotion parallel zur Rebook-Engine.
- Scheduler-Haus-Form (DemoReservationScheduler/553): Scheduler+Batch-Paar, CRON-Reservierungen
  03:00 GroupRollup / 04:00 550-Proposal / 04:30 553 / 06:00 OpportunityOverdue;
  System.schedule ist ORG-STEP (Test-Org developer, Prod DevOps) — ohne ihn läuft nichts (Haus 550).
- 574-PS SCRUM574_Training_Management: alle Course-/Course_Date-Felder; fieldPermissions auf
  required-Feldern wird von der Plattform abgelehnt (SCRUM-505 Messung).
- 576: CancellationFeeService.createFees(List<Booking__c>), Grund Company → 0 EUR;
  Policy-Singleton in Test-Org geseedet (10/3/50/100), 7 Fee-Recs = Test-Evidenz.
- PO 25198: Readsignup = Owner+Staff; Decide = nur Owner; Offers system-created, nicht
  manuell editierbar; FLS wie Buchungen; Notifications an Owner+buchenden Staff; kein
  External Sharing. PO 25235: 575-Patterns, Ruling-3-Kette (CreatedById → aktiver
  Kontoeigentümer → Log-only), viability-cancel = company-initiated = gratis,
  Waitlist-Reihenfolge + 582-Naht respektieren.
- Design-Entscheidungen 577: Decision__c Open/Held/Cancelled (GVS SCRUM577_Date_Decision);
  Program_Owner__c ?? OwnerId; Viability_Notified__c Marker (system); Rebooking_Of__c
  Audit (system); Auto-Rebook als Default + PO-Flag (Offer-Semantik a/b); neue PS
  SCRUM577_Viability_Control (Decision edit, Marker read); CRON-Vorschlag 05:00.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-577, Branch
  feature/SCRUM-577-viability-rebooking von origin/master d05b625.