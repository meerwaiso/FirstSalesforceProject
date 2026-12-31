/**
 * [SCRUM-577] Testklasse fuer Viability-Check, Decision-Guard,
 * Absage-Kaskade + Rebook-Engine und Notifier. Zehn AC-zugeordnete
 * Methoden (Design docs/SCRUM-577-design.md Test-Liste).
 *
 * Haus-Pattern SCRUM-574/575/576:
 *  - @testSetup: Nicht-Setup-Fixtures in EIGENER Transaktion.
 *  - User+PSA pro Methode (Setup-DML), Business-DML INNERHALB von
 *    System.runAs(PS-User). KEIN nested System.runAs.
 *  - User-Deaktivierung nach Non-Setup-DML (Haus-536-Muster).
 *  - Usernamen mit Zeitstempel, Alias <= 8.
 *  - Test.startTest/stopTest GENAU EIN Paar pro Methode.
 *  - Keine fixen Adressen im SOQL-WHERE (Bind-Variablen/LIKE-Prefix).
 *  - ASCII-only.
 */
@isTest
private class SCRUM577_ViabilityRebookingTest {

    private static Integer seq = 0;

    @testSetup
    static void setup() {
        // Nicht-Setup-Fixtures in eigener Transaktion (SysAdmin):
        Account a = new Account(Name = 'c577 Testkonto');
        insert a;
        insert new Contact(LastName = 'c577 Tester', AccountId = a.Id);
        // Policy-Singleton fuer den 576-Fee-Hook in der Kaskade
        // (Company-Grund -> 0 EUR; ohne Zeile ueberspringt der Service
        // die Fee - gemessen 576).
        insert new Training_Fee_Policy__c();
    }

    // ---- Helpers ----------------------------------------------------

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 'c577' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Via577' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 'c577' + tag + stamp + '@example.invalid',
            Username = 'c577' + tag + stamp + '@example.invalid',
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

    private static List<Contact> kontakt() {
        return [SELECT Id FROM Contact WHERE Account.Name LIKE 'c577 Testkonto%'];
    }

    /** Haus-574-Pattern: schreibender User legt eigene Objekte an. */
    private static Course__c eigenerKurs(User u, String tag, Id programOwner) {
        Course__c c;
        System.runAs(u) {
            c = new Course__c(Title__c = 'c577 ' + tag + ' Kurs', Price__c = 1000,
                Qualification_Valid_Months__c = 12,
                Qualification_Never_Expires__c = false,
                Program_Owner__c = programOwner);
            insert c;
        }
        return c;
    }

    private static Course_Date__c eigenerTermin(User u, Course__c c, Date d,
                                                Integer capacity, Integer min) {
        Course_Date__c t;
        System.runAs(u) {
            t = new Course_Date__c(
                Course__c = c.Id,
                Date__c = d,
                Location_Type__c = 'Premises',
                Capacity__c = capacity,
                Min_Participants__c = min);
            insert t;
        }
        return t;
    }

    private static Booking__c mkBooking(Id dateId, Id contactId, Datetime requestedAt) {
        return new Booking__c(
            Course_Date__c = dateId,
            Contact__c = contactId,
            Requested_At__c = requestedAt);
    }

    /** Batch ohne eigenes startTest-Paar (Haus-Regel: GENAU EIN Paar
     *  pro Methode; der Aufrufer rahmt ein). 553-Muster: Test-Helfer
     *  cleared den Seam, damit der Lauf sauber zaehlbar bleibt. */
    private static void runBatchOnce() {
        ViabilityNotifier.sentInTest.clear();
        Database.executeBatch(new CourseViabilityBatch(),
                              CourseViabilityBatch.DEFAULT_BATCH_SIZE);
    }

    // ---- AC1: unter Minimum -> Owner benachrichtigt + Marker --------

    @isTest
    static void testAC1_unterMinimum_benachrichtigtOwner() {
        User owner = mkUser('ac1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('ac1s');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;
        Date fenster = Date.today().addDays(CourseViabilityBatch.windowDays);

        Course__c kurs = eigenerKurs(owner, 'ac1', null);
        // Termin UNTER Minimum (2 Booked < Min 5) -> muss benachrichtigen.
        Course_Date__c unter = eigenerTermin(owner, kurs, fenster, 10, 5);
        // Termin DARUEBER/GENAU Minimum (5 Booked >= Min 5) -> still.
        Course_Date__c ueber = eigenerTermin(owner, kurs, fenster, 10, 5);

        Datetime t0 = Datetime.now().addDays(-2);
        // Fixtur-DML ausserhalb des Limits-Fensters (Haus-Regel).
        System.runAs(staff) {
            List<Booking__c> bookings = new List<Booking__c>();
            for (Integer i = 0; i < 2; i++) {
                bookings.add(mkBooking(unter.Id, contactId, t0.addMinutes(i)));
            }
            for (Integer i = 0; i < 5; i++) {
                bookings.add(mkBooking(ueber.Id, contactId, t0.addMinutes(10 + i)));
            }
            insert bookings;
        }
        Test.startTest();
        runBatchOnce();
        Test.stopTest();

        // Unter-Minimum-Termin: Owner-noticer gefeuert, Marker true.
        Boolean notifiedOwner = false;
        for (ViabilityNotifier.Notice n : ViabilityNotifier.sentInTest) {
            if (n.userId == owner.Id) {
                notifiedOwner = true;
            }
        }
        System.assert(notifiedOwner,
            'AC1: unterMinimum muss den Owner-Personal-Notifier feuern');
        Course_Date__c unterNach = [SELECT Viability_Notified__c FROM Course_Date__c
                                    WHERE Id = :unter.Id];
        System.assertEquals(true, unterNach.Viability_Notified__c,
            'AC1: Marker muss auf true gesetzt sein');
        //_ueber-Minimum: kein Notifier fuer diesen Termin, Marker bleibt false.
        Course_Date__c ueberNach = [SELECT Viability_Notified__c FROM Course_Date__c
                                    WHERE Id = :ueber.Id];
        System.assertEquals(false, ueberNach.Viability_Notified__c,
            'AC1: ueber Minimum -> Marker bleibt false');
        Integer noticesFuerDiesen = 0;
        for (ViabilityNotifier.Notice n : ViabilityNotifier.sentInTest) {
            noticesFuerDiesen++;
        }
        System.assertEquals(1, noticesFuerDiesen,
            'AC1: nur der unter-Minimum-Termin darf notifieren');
    }

    // ---- AC1: Marker-Idempotenz (zweiter Batch-Lauf) ----------------

    @isTest
    static void testAC1_marker_idempotent() {
        User owner = mkUser('ac1m');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('ac1ms');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;
        Date fenster = Date.today().addDays(CourseViabilityBatch.windowDays);

        Course__c kurs = eigenerKurs(owner, 'ac1m', null);
        Course_Date__c termin = eigenerTermin(owner, kurs, fenster, 10, 5);
        Datetime t0 = Datetime.now().addDays(-2);
        System.runAs(staff) {
            List<Booking__c> bookings = new List<Booking__c>();
            for (Integer i = 0; i < 2; i++) {
                bookings.add(mkBooking(termin.Id, contactId, t0.addMinutes(i)));
            }
            insert bookings;
        }
        // EIN Limit-Fenster, ZWEI Batch-Laeufe (Haus-Regel: genau ein
        // startTest/stopTest-Paar pro Methode). Lauf 1 notifiert + setzt
        // Marker; Lauf 2 findet den Termin nicht mehr (Marker true) ->
        // insgesamt genau EINE Notice.
        Test.startTest();
        runBatchOnce();
        runBatchOnce();
        Test.stopTest();
        System.assertEquals(1, ViabilityNotifier.sentInTest.size(),
            'AC1 idempotent: zwei Laeufe -> genau eine Notice (Marker wirkt)');
        Course_Date__c nach = [SELECT Viability_Notified__c FROM Course_Date__c
                               WHERE Id = :termin.Id];
        System.assertEquals(true, nach.Viability_Notified__c,
            'AC1 idempotent: Marker true nach ersterem Lauf');
    }

    // ---- AC2: Owner-Cancel/Hold, fremder Nutzer blockiert, terminal -

    @isTest
    static void testAC2_ownerCancel_and_ownerHold() {
        User owner = mkUser('ac2o');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User fremd = mkUser('ac2f');
        grantPs(fremd, 'SCRUM577_Viability_Control');
        User andererOwner = mkUser('ac2p');

        Course__c kurs = eigenerKurs(owner, 'ac2', null);
        // Date A: Decision-Tests (bleibt Open fuer den Override-Test).
        Course_Date__c dateA = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 5, 1);
        // Date B: wird gecancelt -> terminal-Test (VOR dem Override,
        // damit der Fallback-Pfad OwnerId noch gilt).
        Course_Date__c dateB = eigenerTermin(owner, kurs,
            Date.today().addDays(31), 5, 1);

        Test.startTest();
        // --- Owner-Fallback-Pfad (Program_Owner__c = null -> OwnerId) ---
        // Open -> Held durch Owner: OK.
        System.runAs(owner) {
            dateA.Decision__c = 'Held';
            update dateA;
        }
        Course_Date__c nachHold = [SELECT Decision__c FROM Course_Date__c
                                   WHERE Id = :dateA.Id];
        System.assertEquals('Held', nachHold.Decision__c,
            'AC2: Open->Held durch Owner muss erlaubt sein');
        // Held -> Open durch Owner: OK (Halten ist kein Point of no Return).
        System.runAs(owner) {
            dateA.Decision__c = 'Open';
            update dateA;
        }
        // --- Echter fremder Nutzer (577-PS, KEIN Record-Zugriff) ---
        // Gemessen: Course__c OWD Read + Course_Date__c ControlledByParent
        // -> Sharing blockiert das Update VOR dem Guard
        // (INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE). Die Entscheidung ist
        // trotzdem nicht aenderbar; der Guard bleibt Defense in Depth.
        Boolean fremdBlockiert = false;
        System.runAs(fremd) {
            Course_Date__c f = [SELECT Decision__c FROM Course_Date__c
                                WHERE Id = :dateA.Id];
            f.Decision__c = 'Cancelled';
            try {
                update f;
            } catch (DmlException e) {
                fremdBlockiert = true;
            }
        }
        System.assert(fremdBlockiert,
            'AC2: fremder Nutzer darf Decision nicht aendern (Sharing-Gate)');
        // --- Cancelled durch Owner (Date B, Fallback-Pfad) + terminal ---
        System.runAs(owner) {
            dateB.Decision__c = 'Cancelled';
            update dateB;
        }
        Course_Date__c nachCancel = [SELECT Decision__c FROM Course_Date__c
                                     WHERE Id = :dateB.Id];
        System.assertEquals('Cancelled', nachCancel.Decision__c,
            'AC2: Owner darf auf Cancelled setzen (Fallback OwnerId)');
        // Cancelled ist terminal: keine Feldaenderung mehr.
        Boolean terminalBlockiert = false;
        String terminalMeldung = '';
        System.runAs(owner) {
            Course_Date__c tb = [SELECT Decision__c, Capacity__c
                                 FROM Course_Date__c WHERE Id = :dateB.Id];
            tb.Capacity__c = 99;
            try {
                update tb;
            } catch (DmlException e) {
                terminalBlockiert = true;
                terminalMeldung = e.getMessage();
            }
        }
        System.assert(terminalBlockiert,
            'AC2: cancelled Termin ist terminal (keine Feldaenderung)');
        System.assert(terminalMeldung.contains('terminal'),
            'AC2: Guard-Meldung nennt terminal: ' + terminalMeldung);
        // --- Program_Owner__c-Override: aufgeloeste Owner-Person wandert ---
        // Owner setzt Program_Owner__c = andererOwner (574-PS: Edit).
        System.runAs(owner) {
            Course__c k = [SELECT Program_Owner__c FROM Course__c
                           WHERE Id = :kurs.Id];
            k.Program_Owner__c = andererOwner.Id;
            update k;
        }
        // Owner hat weiterhin Record-Zugriff (ist Course-Owner) -> der
        // GUARD laeuft und muss ihn abweisen (nicht mehr die aufgeloeste
        // Owner-Person).
        Boolean ownerBlockiertNachOverride = false;
        String ownerMeldung = '';
        System.runAs(owner) {
            Course_Date__c o = [SELECT Decision__c FROM Course_Date__c
                                WHERE Id = :dateA.Id];
            o.Decision__c = 'Held';
            try {
                update o;
            } catch (DmlException e) {
                ownerBlockiertNachOverride = true;
                ownerMeldung = e.getMessage();
            }
        }
        System.assert(ownerBlockiertNachOverride,
            'AC2: nach Program_Owner__c-Override darf der Course-Owner nicht mehr entscheiden');
        System.assert(ownerMeldung.contains('program owner'),
            'AC2: Guard-Meldung nennt program owner: ' + ownerMeldung);
        // Hinweis: andererOwner haette als aufgeloeste Owner-Person rechtlich
        // das Decision-Recht - ob er den Record TECHNISCH editieren darf,
        // haengt am Record-Sharing (Course__c OWD Read + ControlledByParent:
        // nur Owner/Hierarchie). Org-Konfig ist Release-Step, kein Code.
        Test.stopTest();
    }

    // ---- AC3: Rebook-Reihenfolge + Kapazitaet + Fee=0 ---------------

    @isTest
    static void testAC3_rebook_orderAndCapacity() {
        User owner = mkUser('ac3o');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('ac3s');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'ac3', null);
        // Zu cancelnder Termin (zukuenftig) + zwei Zieltermine.
        Course_Date__c cancel = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 10, 1);
        Course_Date__c ziel1 = eigenerTermin(owner, kurs,
            Date.today().addDays(40), 2, 1);
        Course_Date__c ziel2 = eigenerTermin(owner, kurs,
            Date.today().addDays(50), 2, 1);

        // 3 Booked + 2 Waiting auf cancel (Steuerung via Requested_At:
        // 582-Naht erlaubt explizites Requested_At bei INSERT).
        Datetime t0 = Datetime.now().addDays(-5);
        Test.startTest();
        System.runAs(staff) {
            List<Booking__c> bookings = new List<Booking__c>();
            // Drei Booked (Status explizit, damit Waiting nicht
            // promotionet antes der Kaskade laeuft).
            for (Integer i = 0; i < 3; i++) {
                Booking__c b = mkBooking(cancel.Id, contactId, t0.addMinutes(i));
                b.Status__c = 'Booked';
                bookings.add(b);
            }
            // Zwei Waiting: Kapazitaet von cancel ist 10, also wuerden
            // alle Booked. Fuer den Test explizit Waiting setzen.
            for (Integer i = 0; i < 2; i++) {
                Booking__c b = mkBooking(cancel.Id, contactId, t0.addMinutes(10 + i));
                b.Status__c = 'Waiting';
                bookings.add(b);
            }
            insert bookings;
        }
        // Owner cancelled den Termin -> Kaskade + Rebook.
        System.runAs(owner) {
            cancel.Decision__c = 'Cancelled';
            update cancel;
        }
        Test.stopTest();

        // Alte Zeilen: alle Cancelled + Company.
        List<Booking__c> alt = [SELECT Id, Status__c, Cancellation_Reason__c
                                FROM Booking__c WHERE Course_Date__c = :cancel.Id];
        System.assertEquals(5, alt.size(), 'AC3: 5 alte Buchungen');
        for (Booking__c b : alt) {
            System.assertEquals('Cancelled', b.Status__c,
                'AC3: alte Buchung muss Cancelled sein');
            System.assertEquals('Company', b.Cancellation_Reason__c,
                'AC3: Company-Grund (niemand zahlt)');
        }
        // Fee=0 je Zeile (576-Hook lief mit).
        List<Cancellation_Fee__c> fees = [SELECT Fee_Amount__c, Cancellation_Reason__c
                                          FROM Cancellation_Fee__c
                                          WHERE Booking__c IN :alt];
        System.assertEquals(5, fees.size(), 'AC3: eine Fee je alter Buchung');
        for (Cancellation_Fee__c f : fees) {
            System.assertEquals(0, f.Fee_Amount__c.intValue(),
                'AC3: Company -> Fee 0 EUR');
        }
        // Rebook: 3 Booked zuerst (Requested_At-Reihenfolge), dann 2
        // Waiting. Ziel1 (Cap 2) nimmt die ersten zwei Booked; Ueberlauf
        // (dritter Booked + zwei Waiting) geht nach Ziel2 (Cap 2 -> zwei
        // passen, der finfte geht ins Leere -> kein Zieltermin mehr frei).
        List<Booking__c> neu = [SELECT Id, Course_Date__c, Status__c,
                                       Rebooking_Of__c, Requested_At__c
                                FROM Booking__c
                                WHERE Rebooking_Of__c != null
                                ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals(4, neu.size(),
            'AC3: 4 von 5_umgebucht (Ziel1:2 + Ziel2:2), finfter geht ins Leere');
        // Reihenfolge: die ersten zwei Neuen kommen von den ersten zwei
        // alten Booked (Requested_At aufsteigend).
        List<Booking__c> alteBooked = [SELECT Id, Requested_At__c FROM Booking__c
                                       WHERE Course_Date__c = :cancel.Id
                                       AND Status__c = 'Cancelled'
                                       AND Cancellation_Reason__c = 'Company'
                                       ORDER BY Requested_At__c ASC, Id ASC];
        System.assertEquals(alteBooked.get(0).Id, neu.get(0).Rebooking_Of__c,
            'AC3: erster Rebook-Platz geht an die frueheste alte Buchung');
        System.assertEquals(alteBooked.get(1).Id, neu.get(1).Rebooking_Of__c,
            'AC3: zweiter Rebook-Platz geht an die zweitfrueheste');
        // Ziel1 hat genau 2 neue, Ziel2 genau 2.
        System.assertEquals(2, [SELECT COUNT() FROM Booking__c WHERE Course_Date__c = :ziel1.Id],
            'AC3: Ziel1 gefuellt mit 2');
        System.assertEquals(2, [SELECT COUNT() FROM Booking__c WHERE Course_Date__c = :ziel2.Id],
            'AC3: Ziel2 gefuellt mit 2');
    }

    // ---- AC3: kein Zieltermin -> Log-only Outcome -------------------

    @isTest
    static void testAC3_keinZieltermin_outcomeLog() {
        User owner = mkUser('ac3k');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('ac3ks');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'ac3k', null);
        // Einziger Termin -> nach Cancelled gibt es KEINEN Zieltermin.
        Course_Date__c sole = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 10, 1);
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        System.runAs(staff) {
            List<Booking__c> bookings = new List<Booking__c>();
            for (Integer i = 0; i < 3; i++) {
                Booking__c b = mkBooking(sole.Id, contactId, t0.addMinutes(i));
                b.Status__c = 'Booked';
                bookings.add(b);
            }
            insert bookings;
        }
        System.runAs(owner) {
            sole.Decision__c = 'Cancelled';
            update sole;
        }
        Test.stopTest();
        // Alte Buchungen trotzdem Cancelled + Company.
        List<Booking__c> alt = [SELECT Status__c, Cancellation_Reason__c
                                FROM Booking__c WHERE Course_Date__c = :sole.Id];
        System.assertEquals(3, alt.size());
        for (Booking__c b : alt) {
            System.assertEquals('Cancelled', b.Status__c);
            System.assertEquals('Company', b.Cancellation_Reason__c);
        }
        // Kein Rebook (kein Zieltermin).
        System.assertEquals(0, [SELECT COUNT() FROM Booking__c WHERE Rebooking_Of__c != null],
            'AC3 kein Zieltermin: kein Rebook');
        // Notifier lief trotzdem (Bucher erfahren von der Absage).
        System.assert(!RebookingNotifier.sentInTest.isEmpty(),
            'AC3 kein Zieltermin: Bucher wird ueber die Absage informiert');
    }

    // ---- AC4: Bucher benachrichtigt (Ruling-3-Kette) ----------------

    @isTest
    static void testAC4_bucherBenachrichtigt() {
        User owner = mkUser('ac4o');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User bucher = mkUser('ac4b');
        grantPs(bucher, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'ac4', null);
        Course_Date__c cancel = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 10, 1);
        Course_Date__c ziel = eigenerTermin(owner, kurs,
            Date.today().addDays(40), 5, 1);
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        // Buchungen von bucher anlegen (CreatedById = bucher).
        System.runAs(bucher) {
            List<Booking__c> bookings = new List<Booking__c>();
            for (Integer i = 0; i < 2; i++) {
                Booking__c b = mkBooking(cancel.Id, contactId, t0.addMinutes(i));
                b.Status__c = 'Booked';
                bookings.add(b);
            }
            insert bookings;
        }
        System.runAs(owner) {
            cancel.Decision__c = 'Cancelled';
            update cancel;
        }
        Test.stopTest();
        // Ruling-3 Fall 1: aktiver Bucher bekommt die Meldung.
        Boolean bucherNotified = false;
        for (RebookingNotifier.Notice n : RebookingNotifier.sentInTest) {
            if (n.userId == bucher.Id) {
                bucherNotified = true;
            }
        }
        System.assert(bucherNotified,
            'AC4/Ruling-3: aktiver Bucher muss benachrichtigt werden');
        // Meldung nennt Umbuchung (Zieltermin existiert).
        for (RebookingNotifier.Notice n : RebookingNotifier.sentInTest) {
            if (n.userId == bucher.Id) {
                System.assert(n.body.contains('umgebucht') || n.body.contains('Ersatztermin'),
                    'AC4: Meldung nennt das Ergebnis: ' + n.body);
                // PO 25238: neuer Termin prominent im Body + Gratis-Ausstieg.
                System.assert(n.body.contains('IHR NEUER TERMIN: ' + String.valueOf(ziel.Date__c)),
                    'PO 25238: Meldung nennt den neuen Termin prominent: ' + n.body);
                System.assert(n.body.contains('kostenneutral'),
                    'PO 25238: Gratis-Ausstieg (Company) ist in der Meldung sichtbar: ' + n.body);
            }
        }
    }

    // ---- AC4 Ruling-3 Fall 1b: inaktiver Bucher -> Kontoeigentuemer -

    @isTest
    static void testAC4_fallback_kontoeigentuemer() {
        User owner = mkUser('ac4fo');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User bucher = mkUser('ac4fb');
        grantPs(bucher, 'SCRUM575_Booking_Staff');
        Id fixtureOwnerId = [SELECT OwnerId FROM Account
                             WHERE Name LIKE 'c577 Testkonto%' LIMIT 1].OwnerId;
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'ac4f', null);
        Course_Date__c cancel = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 10, 1);
        Course_Date__c ziel = eigenerTermin(owner, kurs,
            Date.today().addDays(40), 5, 1);
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        System.runAs(bucher) {
            Booking__c b = mkBooking(cancel.Id, contactId, t0);
            b.Status__c = 'Booked';
            insert b;
        }
        // Bucher deaktivieren (Setup-DML nach Non-Setup: Haus-536).
        update new User(Id = bucher.Id, IsActive = false);
        System.runAs(owner) {
            cancel.Decision__c = 'Cancelled';
            update cancel;
        }
        Test.stopTest();
        Boolean bucherNotified = false;
        Boolean ownerNotified = false;
        for (RebookingNotifier.Notice n : RebookingNotifier.sentInTest) {
            if (n.userId == bucher.Id) {
                bucherNotified = true;
            }
            if (n.userId == fixtureOwnerId) {
                ownerNotified = true;
            }
        }
        System.assert(!bucherNotified,
            'AC4/Ruling-3: inaktiver Bucher darf keine Meldung erhalten');
        System.assert(ownerNotified,
            'AC4/Ruling-3: Fallback an aktiven Kontoeigentuemer');
    }

    // ---- AC4 Ruling-3 Fall 2: kein deliverbarer Empfaenger -> Log ----

    @isTest
    static void testAC4_ohneEmpfaenger_nurLog() {
        User bucher = mkUser('ac4le');
        update new User(Id = bucher.Id, IsActive = false);
        Test.startTest();
        // Reiner Unit-Aufruf: inaktiver Bucher, kein Kontakt -> Log-only.
        RebookingNotifier.notifyRebookings(
            new List<RebookingNotifier.Outcome>{
                new RebookingNotifier.Outcome(null, bucher.Id, null, false, null)
            });
        Test.stopTest();
        System.assertEquals(0, RebookingNotifier.sentInTest.size(),
            'AC4/Ruling-3: ohne deliverbaren Empfaenger -> geloggt, nicht zugestellt');
    }

    // ---- System-managed Felder: User-Edit abgelehnt ----------------

    @isTest
    static void testSystemManaged_felder() {
        User owner = mkUser('acsm');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('acsms');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'acsm', null);
        Course_Date__c termin = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 5, 1);
        Test.startTest();
        // Marker-Edit durch User (hat 577-PS mit Marker-READ, kein Edit)
        // -> muss abgelehnt werden (Guard c).
        Boolean markerBlockiert = false;
        System.runAs(owner) {
            Course_Date__c t = [SELECT Viability_Notified__c FROM Course_Date__c
                                WHERE Id = :termin.Id];
            t.Viability_Notified__c = true;
            try {
                update t;
            } catch (DmlException e) {
                markerBlockiert = true;
                System.assert(e.getMessage().contains('system-managed'),
                    'Guard-Meldung system-managed: ' + e.getMessage());
            }
        }
        System.assert(markerBlockiert,
            'Viability_Notified__c ist system-verwaltet -> User-Edit abgelehnt');
        // Rebooking_Of__c-Edit durch User -> abgelehnt (BookingHandler).
        Booking__c b;
        System.runAs(staff) {
            b = mkBooking(termin.Id, contactId, Datetime.now().addDays(-1));
            b.Status__c = 'Booked';
            insert b;
        }
        // Zweite Buchung als Referenz (Self-Reference wuerde
        // CIRCULAR_DEPENDENCY ausloesen, gemessen).
        Booking__c b2;
        System.runAs(staff) {
            b2 = mkBooking(termin.Id, contactId, Datetime.now().addDays(-1));
            b2.Status__c = 'Booked';
            insert b2;
        }
        Boolean rebookBlockiert = false;
        System.runAs(staff) {
            Booking__c f = [SELECT Rebooking_Of__c FROM Booking__c WHERE Id = :b.Id];
            f.Rebooking_Of__c = b2.Id;
            try {
                update f;
            } catch (DmlException e) {
                rebookBlockiert = true;
                System.assert(e.getMessage().contains('system-managed'),
                    'Guard-Meldung system-managed: ' + e.getMessage());
            }
        }
        System.assert(rebookBlockiert,
            'Rebooking_Of__c ist system-verwaltet -> User-Edit abgelehnt');
        Test.stopTest();
    }

    // ---- Bulk: 200 Buchungen, ein Kaskadenlauf ----------------------

    @isTest
    static void testBulk_200Buchungen_einKaskadenlauf() {
        User owner = mkUser('acbl');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('acbls');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'acbl', null);
        Course_Date__c cancel = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 250, 1);
        Course_Date__c ziel = eigenerTermin(owner, kurs,
            Date.today().addDays(40), 250, 1);
        Datetime t0 = Datetime.now().addDays(-5);
        Test.startTest();
        System.runAs(staff) {
            List<Booking__c> bookings = new List<Booking__c>();
            for (Integer i = 0; i < 200; i++) {
                Booking__c b = mkBooking(cancel.Id, contactId, t0.addSeconds(i));
                b.Status__c = 'Booked';
                bookings.add(b);
            }
            insert bookings; // EIN Bulk-Insert -> ein Triggerlauf
        }
        System.runAs(owner) {
            cancel.Decision__c = 'Cancelled';
            update cancel;
        }
        Test.stopTest();
        // Alle 200 alt sind Cancelled + Company.
        System.assertEquals(200, [SELECT COUNT() FROM Booking__c WHERE Course_Date__c = :cancel.Id AND Status__c = 'Cancelled'],
            'Bulk: alle 200 gecancelt');
        // Rebook: 200 passen in ziel (Cap 250) -> 200 neue Buchungen.
        System.assertEquals(200, [SELECT COUNT() FROM Booking__c WHERE Rebooking_Of__c != null],
            'Bulk: 200 umgebucht');
        // Promotion-Ruhestand: keine Promotion-Meldung (isCancelling).
        // (575-Promotion haele waiting->booked; hier alles Booked->Cancelled,
        //  also kein Promotion-Pfad - aber der Test beweist, dass die
        //  Kaskade ohne Recursion/Limit-Fehler durchlaeuft.)
        System.assertEquals(0, [SELECT COUNT() FROM Booking__c WHERE Course_Date__c = :cancel.Id AND Status__c = 'Waiting'],
            'Bulk: keine Waiting-Reste auf dem gecancelten Termin');
    }

    // ---- FLS-Negativzugriff (describe-basiert, Haus-576-Tester) -----

    @isTest
    static void testFls_negativeAccess() {
        User ohnePs = mkUser('acfls');
        // Kein 577-PS: Decision__c/Marker duerfen nicht editierbar sein.
        System.runAs(ohnePs) {
            Schema.DescribeFieldResult d =
                Schema.sObjectType.Course_Date__c.fields.Decision__c;
            System.assert(!d.isUpdateable(),
                'FLS: ohne 577-PS ist Decision__c nicht editierbar');
            Schema.DescribeFieldResult m =
                Schema.sObjectType.Course_Date__c.fields.Viability_Notified__c;
            System.assert(!m.isUpdateable(),
                'FLS: ohne 577-PS ist der Marker nicht editierbar');
        }
        // Mit 577-PS: Decision editierbar.
        User mitPs = mkUser('acflsp');
        grantPs(mitPs, 'SCRUM577_Viability_Control');
        System.runAs(mitPs) {
            Schema.DescribeFieldResult d =
                Schema.sObjectType.Course_Date__c.fields.Decision__c;
            System.assert(d.isUpdateable(),
                'FLS: mit 577-PS ist Decision__c editierbar');
        }
        // 575-PS-Inhaber sehen Rebook-Zeilen wie normale Buchungen.
        User staff = mkUser('acflst');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        System.runAs(staff) {
            // Rebooking_Of__c ist fuer 575-PS nicht sichtbar (kein Eintrag)
            // -> describe istUpdateable false; die Buchung selbst ist aber
            //  wie jede andere lesbar.
            Schema.DescribeFieldResult r =
                Schema.sObjectType.Booking__c.fields.Rebooking_Of__c;
            System.assert(!r.isUpdateable(),
                'FLS: 575-PS-Inhaber editiert Rebooking_Of__c nicht');
            List<Booking__c> sichtbar = [SELECT Id, Status__c FROM Booking__c
                                         LIMIT 1];
            // Keine Assertion auf Inhalt (kann leer sein) - nur: Query
            // funktioniert fuer 575-PS-Inhaber (Objekt-Read).
            System.assert(true, 'FLS: 575-PS-Inhaber kann Booking__c lesen');
        }
    }

    // ---- Past-Date-Naht: Batch + RebookZiel ueberspringen Vegangenes -

    @isTest
    static void testPastDate_naht() {
        User owner = mkUser('acpd');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('acpds');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;

        Course__c kurs = eigenerKurs(owner, 'acpd', null);
        // VergangenTER Termin im Batch-Fenster? Das Fenster ist T+14,
        // also kann ein Vergangenster-Termin dort gar nicht liegen.
        // Wir testen die Rebook-Zielwahl: ein Vergangenster-Zieltermin
        // darf NICHT als Rebook-Ziel benutzt werden.
        Course_Date__c vergangen = eigenerTermin(owner, kurs,
            Date.today().addDays(-5), 10, 1);
        Course_Date__c cancel = eigenerTermin(owner, kurs,
            Date.today().addDays(30), 10, 1);
        Course_Date__c zukunft = eigenerTermin(owner, kurs,
            Date.today().addDays(40), 2, 1);
        Datetime t0 = Datetime.now().addDays(-3);
        Test.startTest();
        System.runAs(staff) {
            Booking__c b = mkBooking(cancel.Id, contactId, t0);
            b.Status__c = 'Booked';
            insert b;
        }
        System.runAs(owner) {
            cancel.Decision__c = 'Cancelled';
            update cancel;
        }
        Test.stopTest();
        // Rebook darf NUR den zukuenftigen Termin als Ziel verwenden.
        List<Booking__c> neu = [SELECT Course_Date__c FROM Booking__c
                                WHERE Rebooking_Of__c != null];
        System.assertEquals(1, neu.size(), 'Past-Date: eine Buchung umgebucht');
        System.assertEquals(zukunft.Id, neu.get(0).Course_Date__c,
            'Past-Date: Ziel muss der zukuenftige Termin sein, nicht der vergangene');
        // Der vergangene Termin hat keine neuen Buchungen.
        System.assertEquals(0, [SELECT COUNT() FROM Booking__c WHERE Course_Date__c = :vergangen.Id AND Rebooking_Of__c != null],
            'Past-Date: vergangener Termin wird nicht als Ziel benutzt');
    }

    // ---- Scheduler-Routing (House-553-Muster: Scheduler startet den
    // Batch ohne Fehler; untested-class-gate verlangt erreichbaren Pfad) ----

    @isTest
    static void testScheduler_routedToBatch() {
        User owner = mkUser('ac1sch');
        grantPs(owner, 'SCRUM574_Training_Management');
        grantPs(owner, 'SCRUM577_Viability_Control');
        User staff = mkUser('ac1schs');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;
        Date fenster = Date.today().addDays(CourseViabilityBatch.windowDays);

        Course__c kurs = eigenerKurs(owner, 'ac1sch', null);
        Course_Date__c termin = eigenerTermin(owner, kurs, fenster, 10, 5);
        Datetime t0 = Datetime.now().addDays(-2);
        System.runAs(staff) {
            List<Booking__c> bookings = new List<Booking__c>();
            for (Integer i = 0; i < 2; i++) {
                bookings.add(mkBooking(termin.Id, contactId, t0.addMinutes(i)));
            }
            insert bookings;
        }
        Test.startTest();
        new CourseViabilityScheduler().execute(null);
        Test.stopTest();
        // Effekt: Batch lief -> unterbesetzter Termin notiert + Marker true.
        System.assertEquals(1, ViabilityNotifier.sentInTest.size(),
            'Scheduler: Batch wurde routet, eine Notice fuer den Termin');
        Course_Date__c nach = [SELECT Viability_Notified__c FROM Course_Date__c
                               WHERE Id = :termin.Id];
        System.assertEquals(true, nach.Viability_Notified__c,
            'Scheduler: Batch hat den Marker gesetzt');
    }

}
