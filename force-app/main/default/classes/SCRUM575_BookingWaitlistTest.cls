/**
 * [SCRUM-575] Testklasse fuer Booking + FIFO-Warteliste + Auto-Promotion.
 * Haus-Pattern SCRUM-574 (SCRUM574_CourseCatalogueTest):
 *  - @testSetup: Nicht-Setup-Fixtures (Account/Contact/Kurs/Termin) in
 *    EIGENER Transaktion (SysAdmin-Kontext) -> vermeidet MIXED_DML mit
 *    User/PSA (Setup-DML) in den Testmethoden.
 *  - User+PSA pro Methode (Setup-DML), Business-DML INNERHALB von
 *    System.runAs(PS-User). KEIN nested System.runAs.
 *  - Usernamen mit Zeitstempel (test-hygiene-gate).
 *  - Requested_At__c darf bei INSERT explizit gesetzt werden (582-Naht:
 *    migration-steuerbare Reihenfolge) -> FIFO-Ordnung im Test steuerbar.
 *  - Fixe Adressen im SOQL-WHERE sind verboten (test-hygiene-gate):
 *    Bind-Variablen oder LIKE 'prefix%'.
 */
@isTest
private class SCRUM575_BookingWaitlistTest {

    private static Integer seq = 0;

    @testSetup
    static void setup() {
        // Nicht-Setup-Fixtures in eigener Transaktion (SysAdmin):
        // Account + Kontakt + Kurs + Termin (Kapazitaet 2, zukuenftig).
        Account a = new Account(Name = 'c575 Testkonto');
        insert a;
        insert new Contact(LastName = 'c575 Tester', AccountId = a.Id);
        // 574-VR SCRUM574_Validity_Rule: months >= 1 XOR never-expires -
        // Fixture braucht ein gueltiges Paar (compile/test-gemessen).
        Course__c c = new Course__c(Title__c = 'c575 Testkurs', Price__c = 100,
                                    Qualification_Valid_Months__c = 12,
                                    Qualification_Never_Expires__c = false);
        insert c;
        insert new Course_Date__c(
            Course__c = c.Id,
            Date__c = Date.today().addDays(30),
            Location_Type__c = 'Premises',
            Capacity__c = 2,
            Min_Participants__c = 1);
    }

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 'c575' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Booking575' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 'c575' + tag + stamp + '@example.invalid',
            Username = 'c575' + tag + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }

    private static void grantPs(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    private static Course_Date__c termin() {
        return [SELECT Id, Capacity__c, Date__c FROM Course_Date__c
                WHERE Course__r.Title__c LIKE 'c575 Testkurs%' LIMIT 1];
    }

    private static Contact kontakt() {
        return [SELECT Id FROM Contact WHERE LastName LIKE 'c575 Tester%' LIMIT 1];
    }

    private static Booking__c mkBooking(Id dateId, Id contactId, Datetime requestedAt) {
        Booking__c b = new Booking__c(
            Course_Date__c = dateId,
            Contact__c = contactId,
            Requested_At__c = requestedAt);
        return b;
    }

    // ---- AC1: Kapazitaet 2, drei Buchungen -> zwei Booked, eine Waiting;
    //      FIFO-Reihenfolge auf Requested_At -------------------------------
    @isTest
    static void testAC1_kapazitaet2_dreiBuchungen_fifo() {
        User staff = mkUser('ac1');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        List<Booking__c> batch = new List<Booking__c>{
            mkBooking(dateId, contactId, t0),
            mkBooking(dateId, contactId, t0.addMinutes(1)),
            mkBooking(dateId, contactId, t0.addMinutes(2))
        };
        Test.startTest();
        System.runAs(staff) {
            insert batch;
        }
        Test.stopTest();
        List<Booking__c> saved = [SELECT Id, Status__c, Requested_At__c
                                  FROM Booking__c WHERE Course_Date__c = :dateId
                                  ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals(3, saved.size(), 'AC1: drei Buchungen erwartet');
        System.assertEquals('Booked', saved[0].Status__c, 'AC1: frueheste Anfrage Booked');
        System.assertEquals('Booked', saved[1].Status__c, 'AC1: zweite Anfrage Booked');
        System.assertEquals('Waiting', saved[2].Status__c, 'AC1: dritte Anfrage Waiting');
    }

    // ---- AC2: Storno -> erste Waiting promote + Benachrichtigung an den
    //      Bucher (CreatedById, PO-Ruling 3) ------------------------------
    @isTest
    static void testAC2_storno_promot_und_benachrichtigung() {
        User staff = mkUser('ac2');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        List<Booking__c> batch = new List<Booking__c>{
            mkBooking(dateId, contactId, t0),
            mkBooking(dateId, contactId, t0.addMinutes(1)),
            mkBooking(dateId, contactId, t0.addMinutes(2))
        };
        Test.startTest();
        System.runAs(staff) {
            insert batch;
        }
        Booking__c firstBooked = [SELECT Id FROM Booking__c
                                  WHERE Course_Date__c = :dateId AND Status__c = 'Booked'
                                  ORDER BY Requested_At__c ASC, Id ASC LIMIT 1];
        System.runAs(staff) {
            firstBooked.Status__c = 'Cancelled';
            update firstBooked;
        }
        Test.stopTest();
        List<Booking__c> after = [SELECT Id, Status__c FROM Booking__c
                                  WHERE Course_Date__c = :dateId
                                  ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals('Cancelled', after[0].Status__c, 'AC2: Storno bleibt Cancelled');
        System.assertEquals('Booked', after[1].Status__c, 'AC2: zweite bleibt Booked');
        System.assertEquals('Booked', after[2].Status__c,
            'AC2: dritte (fruehere Waiting) wurde promoted - Kapazitaet 2, nach Storno frei 1');
        // Benachrichtigung: Bucher = CreatedById = staff (PO-Ruling 3).
        boolean notified = false;
        for (BookingPromotionNotifier.Notice n : BookingPromotionNotifier.sentInTest) {
            if (n.userId == staff.Id) {
                notified = true;
            }
        }
        System.assert(notified, 'AC2: sentInTest enthaelt den Bucher-User');
    }

    // ---- PO-Ruling 1 (Kommentar 25217): Kapazitaet senken unter die
    //      Booked-Zahl -> Block (addError im before update). Niemand wird
    //      demotiert; Kleinraum heisst Stornos zuerst. -----------------
    @isTest
    static void testKapazitaetSenkung_unterBooked_blockiert() {
        User mgr = mkUser('cap');
        grantPs(mgr, 'SCRUM574_Training_Management');
        // Eigener Kurs/Termin (gemessenes Sharing: Course__c OWD Read +
        // Course_Date__c ControlledByParent -> der schreibende User legt
        // seine Records selbst an, Haus-574-Pattern).
        Id terminId;
        System.runAs(mgr) {
            Course__c kurs = new Course__c(Title__c = 'c575 Cap Kurs',
                Price__c = 100, Qualification_Valid_Months__c = 12,
                Qualification_Never_Expires__c = false);
            insert kurs;
            Course_Date__c tr = new Course_Date__c(
                Course__c = kurs.Id, Date__c = Date.today().addDays(30),
                Location_Type__c = 'Premises', Capacity__c = 2,
                Min_Participants__c = 1);
            insert tr;
            terminId = tr.Id;
        }
        User staff = mkUser('caps');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        System.runAs(staff) {
            insert new List<Booking__c>{
                mkBooking(terminId, contactId, t0),
                mkBooking(terminId, contactId, t0.addMinutes(1))
            };
        }
        // 2 Booked bei Kapazitaet 2: Senkung auf 1 muss SCHEITERN.
        Boolean blocked = false;
        try {
            System.runAs(mgr) {
                update new List<Course_Date__c>{
                    new Course_Date__c(Id = terminId, Capacity__c = 1)
                };
            }
        } catch (Exception e) {
            blocked = true;
        }
        Test.stopTest();
        System.assert(blocked, 'PO-Ruling 1: Senkung unter Booked-Zahl muss blockiert werden');
        Course_Date__c nach = [SELECT Capacity__c FROM Course_Date__c
                               WHERE Id = :terminId];
        System.assertEquals(2, nach.Capacity__c.intValue(),
            'PO-Ruling 1: Kapazitaet bleibt unveraendert (2)');
        // Absenkung AUF die Booked-Zahl (2) ist erlaubt (kein Ueberbuchen).
        System.runAs(mgr) {
            update new List<Course_Date__c>{
                new Course_Date__c(Id = terminId, Capacity__c = 2)
            };
        }
    }

    // ---- PO-Ruling 3 Fall 1: Bucher inaktiv -> aktiver Kontoeigentuemer
    //      bekommt die Meldung. MIXED_DML-Hausregel (gemessen): Setup-DML
    //      (User/PSA) ausserhalb runAs, Business-DML in runAs(), und die
    //      User-Deaktivierung nach der Non-Setup-DML (Haus-536-Muster,
    //      SCRUM536RedistributionTest Zeile 225). Es wird KEIN
    //      Account/Contact angelegt (Account-Insert nach User-Update warf
    //      MIXED_DML, Run 707WU00001e0jTp) - das @testSetup-Fixtur-Konto
    //      'c575 Testkonto' (Owner = Testlaeufer, aktiv) dient als
    //      Fallback-Ziel.
    @isTest
    static void testNotifier_fallback_kontoeigentuemer() {
        Id fixtureOwnerId = [SELECT OwnerId FROM Account
                             WHERE Name = 'c575 Testkonto' LIMIT 1].OwnerId;
        User staff = mkUser('fall1');
        User staff2 = mkUser('fall2');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        grantPs(staff2, 'SCRUM575_Booking_Staff');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        // Buchungen anlegen - Bucher (CreatedById) = staff.
        System.runAs(staff) {
            insert new List<Booking__c>{
                mkBooking(dateId, contactId, t0),
                mkBooking(dateId, contactId, t0.addMinutes(1)),
                mkBooking(dateId, contactId, t0.addMinutes(2))
            };
        }
        Booking__c firstBooked = [SELECT Id FROM Booking__c
                                  WHERE Course_Date__c = :dateId
                                  AND Status__c = 'Booked'
                                  ORDER BY Requested_At__c ASC, Id ASC LIMIT 1];
        // Bucher deaktivieren (Setup-DML nach Non-Setup: Haus-536-Muster).
        update new User(Id = staff.Id, IsActive = false);
        // Storno durch den aktiven staff2 loest die Promotion aus.
        System.runAs(staff2) {
            firstBooked.Status__c = 'Cancelled';
            update firstBooked;
        }
        Test.stopTest();
        Boolean staffNotified = false;
        Boolean ownerNotified = false;
        for (BookingPromotionNotifier.Notice n : BookingPromotionNotifier.sentInTest) {
            if (n.userId == staff.Id) { staffNotified = true; }
            if (n.userId == fixtureOwnerId) { ownerNotified = true; }
        }
        System.assert(!staffNotified,
            'Ruling 3: inaktiver Bucher darf keine Meldung erhalten');
        System.assert(ownerNotified,
            'Ruling 3: Fallback an aktiven Kontoeigentuemer');
    }

    // ---- PO-Ruling 3 Fall 2: kein deliverbarer Empfaenger (Bucher
    //      inaktiv, Kontakt null -> Owner nicht aufloesbar) -> nur Log,
    //      keine Notice. Reiner Unit-Aufruf von notifyPromotions nach
    //      der Deaktivierung - kein Business-DML, kein MIXED_DML-Risiko.
    @isTest
    static void testNotifier_ohneEmpfaenger_nurLog() {
        User booker = mkUser('fallc');
        update new User(Id = booker.Id, IsActive = false);
        Test.startTest();
        BookingPromotionNotifier.notifyPromotions(
            new List<BookingPromotionNotifier.Promotion>{
                new BookingPromotionNotifier.Promotion(null, booker.Id, null,
                                                       '02.02.2027')
            });
        Test.stopTest();
        System.assertEquals(0, BookingPromotionNotifier.sentInTest.size(),
            'Ruling 3: ohne deliverbaren Empfaenger -> geloggt, nicht zugestellt');
    }

    // ---- AC3: zwei Storni in einer Transaktion -> zwei Promotionen in
    //      Reihenfolge; Kapazitaetserhoehung 2->4 auf vollem Termin ->
    //      zwei promote ----------------------------------------------
    @isTest
    static void testAC3_mehrerePromotionen_und_kapazitaetserhoehung() {
        User staff = mkUser('ac3');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        User mgr = mkUser('ac3m');
        grantPs(mgr, 'SCRUM574_Training_Management');
        Id contactId = kontakt().Id;
        // Sharing-Befund (gemessen, Diag 707WU00001e08wf): OWD Read auf
        // Course__c + ControlledByParent auf Course_Date__c => mgr hat auf
        // runner-owned Fixtures NUR Lesezugriff; MD-Child-Insert und
        // Update scheitern mit INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE.
        // Haus-574-Pattern: Der schreibende User legt seine Objekte selbst
        // an (Owner => Full Control).
        Course_Date__c ac3Date;
        System.runAs(mgr) {
            Course__c ac3Course = new Course__c(Title__c = 'c575 AC3 Kurs', Price__c = 100,
                Qualification_Valid_Months__c = 12, Qualification_Never_Expires__c = false);
            insert ac3Course;
            ac3Date = new Course_Date__c(
                Course__c = ac3Course.Id,
                Date__c = Date.today().addDays(30),
                Location_Type__c = 'Premises',
                Capacity__c = 2,
                Min_Participants__c = 1);
            insert ac3Date;
        }
        Id dateId = ac3Date.Id;
        Datetime t0 = Datetime.now().addDays(-3);
        List<Booking__c> batch = new List<Booking__c>{
            mkBooking(dateId, contactId, t0),
            mkBooking(dateId, contactId, t0.addMinutes(1)),
            mkBooking(dateId, contactId, t0.addMinutes(2)),
            mkBooking(dateId, contactId, t0.addMinutes(3))
        };
        System.runAs(staff) {
            insert batch;
        }
        // Zwei Storni in EINER Transaktion.
        List<Booking__c> booked = [SELECT Id FROM Booking__c
                                   WHERE Course_Date__c = :dateId AND Status__c = 'Booked'
                                   ORDER BY Requested_At__c ASC, Id ASC];
        Test.startTest();
        System.runAs(staff) {
            booked[0].Status__c = 'Cancelled';
            booked[1].Status__c = 'Cancelled';
            update booked;
        }
        Test.stopTest();
        // (Ein start/stop-Paar pro Methode ist Haus-Regel; die weiteren
        //  Phasen unten laufen AUSSERhalb eines Pakets.)
        List<Booking__c> afterCancel = [SELECT Id, Status__c FROM Booking__c
                                        WHERE Course_Date__c = :dateId
                                        ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals('Cancelled', afterCancel[0].Status__c, 'AC3: Storno 1');
        System.assertEquals('Cancelled', afterCancel[1].Status__c, 'AC3: Storno 2');
        System.assertEquals('Booked', afterCancel[2].Status__c, 'AC3: Promotion 1 (FIFO)');
        System.assertEquals('Booked', afterCancel[3].Status__c, 'AC3: Promotion 2 (FIFO)');

        // Kapazitaetserhoehung 2->4 auf vollem Termin (aktuell 2 Booked,
        // 0 Waiting nach den Storni) -> neue Buchungen direkt Booked.
        // Zusaetzliche Waiting-Buchungen fuer die Promotion-Pruefung:
        Datetime t1 = Datetime.now().addDays(-1);
        List<Booking__c> extra = new List<Booking__c>{
            mkBooking(dateId, contactId, t1),
            mkBooking(dateId, contactId, t1.addMinutes(1))
        };
        System.runAs(staff) {
            insert extra; // Kapazitaet ist 2, gebucht sind 2 -> beide Waiting
        }
        List<Booking__c> waiting = [SELECT Id FROM Booking__c
                                    WHERE Course_Date__c = :dateId AND Status__c = 'Waiting'
                                    ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals(2, waiting.size(), 'AC3: zwei Waiting vor Erhoehung');
        // Erhoehung 2->4 durch Management (574-PS) -> after-update promote.
        Course_Date__c d = [SELECT Id, Capacity__c FROM Course_Date__c WHERE Id = :dateId];
        System.runAs(mgr) {
            d.Capacity__c = 4;
            update d;
        }
        Integer bookedAfter = [SELECT COUNT() FROM Booking__c
                               WHERE Course_Date__c = :dateId AND Status__c = 'Booked'];
        System.assertEquals(4, bookedAfter, 'AC3: Kapazitaetserhoehung promotet zwei');
    }

    // ---- AC4: sequentielle Saettigung - letzte Place belegt, naechste
    //      Anfrage Waiting (Lock-Pfad); echter Zwei-Session-Race ist
    //      Plattform-Lock-Verhalten (Design-ADR 1), kein Ein-Transaktions-Assert.
    @isTest
    static void testAC4_letztePlace_dannWaiting() {
        User staff = mkUser('ac4');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        System.runAs(staff) {
            insert mkBooking(dateId, contactId, t0);            // Place 1
            insert mkBooking(dateId, contactId, t0.addMinutes(1)); // Place 2 (letzte)
            insert mkBooking(dateId, contactId, t0.addMinutes(2)); // zu voll
        }
        Test.stopTest();
        List<Booking__c> all = [SELECT Id, Status__c FROM Booking__c
                                WHERE Course_Date__c = :dateId
                                ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals(3, all.size(), 'AC4: drei Buchungen');
        System.assertEquals('Booked', all[0].Status__c, 'AC4: erste Booked');
        System.assertEquals('Booked', all[1].Status__c, 'AC4: zweite Booked (letzte Place)');
        System.assertEquals('Waiting', all[2].Status__c, 'AC4: dritte Waiting');
    }

    // ---- Guards: Requested_At-Edit, user-Waiting->Booked, null Contact --
    @isTest
    static void testGuards_requestedAt_status_contact() {
        User staff = mkUser('guard');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        List<Booking__c> batch = new List<Booking__c>{
            mkBooking(dateId, contactId, t0),
            mkBooking(dateId, contactId, t0.addMinutes(1)),
            mkBooking(dateId, contactId, t0.addMinutes(2))
        };
        Test.startTest();
        System.runAs(staff) {
            insert batch;
        }
        Test.stopTest();
        Booking__c waiting = [SELECT Id, Requested_At__c FROM Booking__c
                              WHERE Course_Date__c = :dateId AND Status__c = 'Waiting'
                              ORDER BY Requested_At__c ASC, Id ASC LIMIT 1];
        // Guard 1: Requested_At__c-Edit blockiert.
        Boolean reqEditBlocked = false;
        try {
            System.runAs(staff) {
                waiting.Requested_At__c = t0.addYears(1);
                update waiting;
            }
        } catch (Exception e) {
            reqEditBlocked = e.getMessage().contains('Requested_At__c');
        }
        System.assert(reqEditBlocked, 'Guard: Requested_At__c-Edit muss blockiert sein');
        // Guard 2: user-getriebener Waiting->Booked blockiert.
        // FRISCH nachladen: das in-memory-Objekt traegt den fehlgeschlagenen
        // Requested_At-Edit aus Guard 1 mit (sonst feuert Guard 1 erneut).
        Booking__c waitingFresh = [SELECT Id, Status__c FROM Booking__c
                                   WHERE Id = :waiting.Id LIMIT 1];
        Boolean statusBlocked = false;
        try {
            System.runAs(staff) {
                waitingFresh.Status__c = 'Booked';
                update waitingFresh;
            }
        } catch (Exception e) {
            statusBlocked = e.getMessage().contains('waiting')
                || e.getMessage().contains('promoted');
        }
        System.assert(statusBlocked, 'Guard: user Waiting->Booked muss blockiert sein');
        // Guard 3: null Contact blockiert.
        Boolean contactBlocked = false;
        try {
            System.runAs(staff) {
                insert new Booking__c(Course_Date__c = dateId,
                                      Requested_At__c = Datetime.now());
            }
        } catch (Exception e) {
            contactBlocked = e.getMessage().contains('Contact');
        }
        System.assert(contactBlocked, 'Guard: null Contact__c muss blockiert sein');
    }

    // ---- 582-Naht: expliziter Status bei Insert wird respektiert;
    //      vergangener Termin unterdrueckt Promotion --------------------
    @isTest
    static void testMigrationNaht_und_vergangenerTermin() {
        User staff = mkUser('mig');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        User mgr = mkUser('migm');
        grantPs(mgr, 'SCRUM574_Training_Management');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        // Expliziter Status 'Waiting' bei Insert wird respektiert
        // (nicht zu Booked umgerechnet), obwohl Plaetze frei sind.
        Booking__c explicit = mkBooking(dateId, contactId, Datetime.now().addDays(-10));
        explicit.Status__c = 'Waiting';
        System.runAs(staff) {
            insert explicit;
        }
        Booking__c reloaded = [SELECT Status__c FROM Booking__c WHERE Id = :explicit.Id];
        System.assertEquals('Waiting', reloaded.Status__c,
            '582-Naht: expliziter Status muss respektiert werden');

        // Vergangener Termin: Same Sharing-Befund wie AC3 - mgr braucht
        // eigene (owner-governed) Fixtures fuer MD-Child-Insert.
        Course_Date__c past;
        System.runAs(mgr) {
            Course__c c = new Course__c(Title__c = 'c575 Mig Kurs', Price__c = 100,
                Qualification_Valid_Months__c = 12, Qualification_Never_Expires__c = false);
            insert c;
            past = new Course_Date__c(
                Course__c = c.Id,
                Date__c = Date.today().addDays(-30),
                Location_Type__c = 'Premises',
                Capacity__c = 1,
                Min_Participants__c = 1);
            insert past;
        }
        // Kapazitaet 1: erste Buchung Booked, zweite Waiting.
        Datetime t0 = Datetime.now().addDays(-40);
        System.runAs(staff) {
            insert mkBooking(past.Id, contactId, t0);
            insert mkBooking(past.Id, contactId, t0.addMinutes(1));
        }
        Booking__c bookedPast = [SELECT Id FROM Booking__c
                                 WHERE Course_Date__c = :past.Id AND Status__c = 'Booked'
                                 LIMIT 1];
        // Storno auf VERGANGENEM Termin -> Promotion muss unterdrueckt
        // bleiben (582-Naht: keine Meldungen/Promotion fuer Historie).
        System.runAs(staff) {
            bookedPast.Status__c = 'Cancelled';
            update bookedPast;
        }
        Booking__c stillWaiting = [SELECT Status__c FROM Booking__c
                                   WHERE Course_Date__c = :past.Id AND Status__c != 'Cancelled'
                                   LIMIT 1];
        System.assertEquals('Waiting', stillWaiting.Status__c,
            '582-Naht: vergangener Termin promott nicht');
    }

    // ---- FLS-Negativ: User ohne PS -> Booking__c unsichtbar; Viewer-only
    //      sieht Contact__c-Name, kann aber nicht buchen/stornieren -------
    @isTest
    static void testFls_ohnePs_undViewer() {
        User neg = mkUser('neg');
        User viewer = mkUser('view');
        grantPs(viewer, 'SCRUM575_Booking_Viewer');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        // Fixture mit Staff-User anlegen (Business-DML in runAs).
        User staff = mkUser('fls');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        System.runAs(staff) {
            insert mkBooking(dateId, contactId, Datetime.now().addDays(-1));
        }
        // Negativ-Messung (gemessen, Diag 707WU00001e0frg): im Test-
        // Kontext enforcen runAs() weder DML noch SOQL gegen Object-
        // Permissions (Negativ-User mit accessible=false buchte erfolgreich).
        // Verlaesslich ist allein der Describe-Zugriff -> Negativ hier
        // describe-basiert; die echte DML-Gate wirkt erst ausserhalb des
        // Test-Kontexts (Org-Read-back durch den Tester).
        System.runAs(neg) {
            DescribeSObjectResult d = Booking__c.sObjectType.getDescribe();
            System.assert(!d.isAccessible() && !d.isCreateable() && !d.isUpdateable(),
                'FLS: User ohne PS hat keinen Object-Zugriff auf Booking__c');
        }
        // Viewer-only: lesen ja, buchen nein (Object-Permission-Split).
        System.runAs(viewer) {
            DescribeSObjectResult dv = Booking__c.sObjectType.getDescribe();
            System.assert(dv.isAccessible() && dv.isCreateable() == false
                    && dv.isUpdateable() == false,
                'FLS: Viewer darf lesen, aber nicht buchen');
        }
    }

    // ---- Bulk: 200 Buchungen in EINER Transaktion, Query-Zahl asserted
    //      (Haus-574-Pattern: konstante SOQL pro Trigger-Event). --------
    @isTest
    static void testBulk_200Buchungen_einTriggerlauf() {
        User staff = mkUser('bulk');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id dateId = termin().Id;
        Id contactId = kontakt().Id;
        Datetime t0 = Datetime.now().addDays(-3);
        List<Booking__c> batch = new List<Booking__c>();
        for (Integer i = 0; i < 200; i++) {
            // addSeconds statt addMilliseconds (letztere existiert nicht -
            // compile-gemessen): relative FIFO-Ordnung bleibt erhalten.
            batch.add(mkBooking(dateId, contactId, t0.addSeconds(i)));
        }
        Test.startTest();
        Integer qBefore = Limits.getQueries();
        System.runAs(staff) {
            insert batch;
        }
        Integer used = Limits.getQueries() - qBefore;
        Test.stopTest();
        // before-insert: 1 Lock-Query + 1 Aggregat = 2 konstant; der
        // Test-Rahmen (runAs-Precondition) zaehlt mit (Haus-574-Lektion:
        // Assertion <= Handler-Queries + Test-Rahmen).
        System.assert(used <= 4, 'Bulk: zu viele Queries pro Trigger-Event: ' + used);
        List<Booking__c> saved = [SELECT Status__c FROM Booking__c
                                  WHERE Course_Date__c = :dateId];
        System.assertEquals(200, saved.size(), 'Bulk: 200 Buchungen gespeichert');
        Integer booked = 0;
        for (Booking__c b : saved) {
            if (b.Status__c == 'Booked') {
                booked++;
            }
        }
        System.assertEquals(2, booked, 'Bulk: genau Kapazitaet-Anzahl Booked');
    }
}