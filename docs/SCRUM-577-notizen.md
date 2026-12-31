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

## Fix-Runde Testlauf 1-4 (2026-12-31, gemessen)

1. **AC2 Sharing-Realitaet**: Course__c OWD Read + Course_Date__c ControlledByParent
   -> ein "fremder" Nutzer ohne Record-Zugriff wird vom SHARING geblockt
   (INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY) VOR dem Guard. Guard-Test
   braucht einen Nutzer MIT Record-Zugriff, der nicht die aufgelöste
   Owner-Person ist: Program_Owner__c-Override-Szenario (Owner bleibt
   Record-Owner, aufgelöste Person wandert -> Guard-Meldung 'program owner').
   andererOwner-as-ProgramOwner kann den Record sharing-bedingt nicht
   editieren -> Org-Konfig (Sharing/HRarchie) ist Release-Step, kein Code.
2. **Notifier-Bundle-Cap**: 200 Bookings -> 200 Notices an einen Bucher ->
   SingleEmailMessage Subject STRING_TOO_LONG im Trigger (Kaskade faernt
   whole DML ab). Fix: maxBundlePerUser=10 + Subject-Cap 180 Zeichen
   (RebookingNotifier), Subject-Truncate auch in ViabilityNotifier.
3. **Seam-Dopplung**: ViabilityNotifier hat den 553-Seam in
   notifyUnderstaffed (sentInTest.add(n) PRO Termin). Wer zusaetzlich in
   send() sentInTest.addAll(notices) einbaut, zaehlt DOPPELT (2 statt 1).
   Seam-Nur-ein-Ort-Regel: 553-Muster = Seam in der notify-Methode.
4. **Rebooking_Of__c Self-Reference** -> CIRCULAR_DEPENDENCY (Hierarchy
   Constraint Violation) VOR dem Guard. Test muss eine ZWEITE Buchung
   als Referenz setzen.
5. **runBatchOnce() cleared den Seam pro Aufruf** - im Marker-Idempotenz-
   Test (zwei Läufe in EINEM startTest-Fenster) ist das unkritisch: die
   Clears laufen vor stopTest, die Jobs danach seriell.
6. **devops-agent (CLI-User) ist Admin-Profil**: isUpdateable()=true auf
   Feldern OHNE FieldPermissions-Eintrag anywhere (Tooling-Query: 0 Rows).
   Describe-Readback ist die verlaessliche Probe (Haus-Regel), PS-Metadaten
   bleiben korrekt read-only; echte Nicht-Admin-Nutzer bekommen die PS-
   Rechte, Guard blockiert zusaetzlich auf Code-Ebene.
7. **Coverage (Einzel-Suite, run4)**: DateDecisionGuard 85%, DateCancellation-
   Service 90%, CourseViabilityBatch 91%, ViabilityNotifier 89%,
   RebookingNotifier 94%, BookingHandler 83% (575-Suite hebt das in CI).
8. **Testlauf 4 (synchronous)**: 12/12 Pass, 100%. Deploy 0AfWU00000eO1AP0A0.
9. **PS-Zuweisung Test-Org**: SCRUM577_Viability_Control an devops-agent@cline.test
   UND meerwais.osmani@resourceful-bear-6f1u4j.com zugewiesen, PSA-Read-back
   2 Zeilen bestaetigt. Decision__c updateable=true via Describe-Session.
10. **agent-field-access.py**: 625 Fields / 84 Objects (577-Felder aufge-
    nommen). fls-gate: gruenn (A-Seite; B-Seit Org-Check manuell per PSA).

11. **PO-Ruling 25238 (Offer-Semantik)**: Build bleibt bei (a) Auto-Rebook,
    kein Rework. Zwei Anforderungen nachgezogen: (1) neuer Termin PROMINENT
    je betroffene Person — Body hat jetzt "IHR NEUER TERMIN: <label>." als
    eigen Satz (vorher Klammereinbettung), newDateLabel fließt aus dem
    Service als String.valueOf(Date__c) und ist bei rebooked=true immer
    gesetzt; (2) Gratis-Ausstieg sichtbar — Body nennt "kostenneutral
    stornieren (Grund Company)" fuer Buchungs-Staff. Test-Assertion in
    testAC4_bucherBenachrichtigt (Label + 'kostenneutral'). Deploy
    0AfWU00000eO1yP0AS, Suite 13/13.
