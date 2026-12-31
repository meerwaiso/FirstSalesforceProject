/**
 * [SCRUM-576] Testklasse fuer Stornogebuehren: Werktag-Stufen (AC1),
 * Policy-Snapshot (AC2), Waiver (AC3), Substitution (AC4), Company
 * (AC5), System-managed/Singleton-Guards, Bulk, FLS-negativ.
 * Haus-Pattern SCRUM-574/575:
 *  - @testSetup: Nicht-Setup-Fixtures in EIGENER Transaktion.
 *  - User+PSA pro Methode (Setup-DML), Business-DML INNERHALB von
 *    System.runAs(PS-User). KEIN nested System.runAs.
 *  - Usernamen mit Zeitstempel, Alias <= 8 (STRING_TOO_LONG gemessen).
 *  - Test.startTest/stopTest GENAU EIN Paar pro Methode.
 *  - Keine fixen Adressen im SOQL-WHERE (Bind-Variablen/LIKE-Prefix).
 *  - ASCII-only (CJK/Latin-1-Artefakte wurde 3x gemessen).
 */
@isTest
private class SCRUM576_CancellationFeeTest {

    private static Integer seq = 0;

    @testSetup
    static void setup() {
        // Nicht-Setup-Fixtures in eigener Transaktion (SysAdmin):
        Account a = new Account(Name = 'c576 Testkonto');
        insert a;
        insert new Contact(LastName = 'c576 Tester', AccountId = a.Id);
        // Policy-Singleton (Default-Stufen: 10/3, 50/100). Kurse/Termine
        // legt jede Methode beim schreibenden User selbst an (Haus-574:
        // Owner => Full Control; fremde MD-Parente give
        // INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE, gemessen 575 AC3).
        insert new Training_Fee_Policy__c();
    }

    // ---- Helpers ----------------------------------------------------

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 'c576' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fee576' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 'c576' + tag + stamp + '@example.invalid',
            Username = 'c576' + tag + stamp + '@example.invalid',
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
        return [SELECT Id FROM Contact WHERE LastName LIKE 'c576 Tester%'];
    }

    /**
     * Kurstermin mit EXACT n Werktagen strikt zwischen heute und Termin
     * (Service rechnet ab Date.today()). Rueckgabewert: der (n+1)-te
     * Werktag nach heute; fuer n=0 -> heute (N=0), fuer negatives n -> gestern.
     * Feiertage: Fixtur hat KEINE -> reine Wochenwerterueckung.
     */
    private static Date terminDatumFuerWerkstage(Integer n) {
        if (n <= 0) {
            return n == 0 ? Date.today() : Date.today().addDays(-1);
        }
        Date d = Date.today();
        Integer counted = 0;
        while (counted < n + 1) {
            d = d.addDays(1);
            if (!CancellationFeeService.isWeekend(d)) {
                counted++;
            }
        }
        return d;
    }

    private static Booking__c mkBooking(Id dateId, Id contactId) {
        return new Booking__c(
            Course_Date__c = dateId,
            Contact__c = contactId,
            Requested_At__c = Datetime.now().addDays(-1));
    }

    /** Haus-574-Pattern: Der schreibende User legt seine eigenen Objekte
     *  an (Owner => Full Control; fremde MD-Parente give
     *  INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE, gemessen 575 AC3). */
    private static Course__c eigenerKurs(User u, String tag) {
        Course__c c;
        System.runAs(u) {
            c = new Course__c(Title__c = 'c576 ' + tag + ' Kurs', Price__c = 1000,
                Qualification_Valid_Months__c = 12,
                Qualification_Never_Expires__c = false);
            insert c;
        }
        return c;
    }

    /** Termin unter eigenem Kurs (User owned) - inside runAs. */
    private static Course_Date__c eigenerTermin(User u, Course__c c, Integer n) {
        Course_Date__c t;
        System.runAs(u) {
            t = new Course_Date__c(
                Course__c = c.Id,
                Date__c = terminDatumFuerWerkstage(n),
                Location_Type__c = 'Premises',
                Capacity__c = 5, Min_Participants__c = 1);
            insert t;
        }
        return t;
    }

    /** Buchen + Stornieren (Staff). Der Termin muss vom staff-User selbst
     *  owned sein (Haus-574) - Uebergabe fertig angelegt (inside runAs). */
    private static Cancellation_Fee__c storniere(User staff, Course_Date__c t, String reason) {
        Id contactId = kontakt().get(0).Id;
        Booking__c b;
        System.runAs(staff) {
            b = mkBooking(t.Id, contactId);
            insert b;
            b.Status__c = 'Cancelled';
            b.Cancellation_Reason__c = reason;
            update b;
        }
        List<Cancellation_Fee__c> fees = [
                SELECT Id, Fee_Amount__c, Base_Price__c, Remaining_Working_Days__c,
                       Waived__c, Waiver_Manager__c, Cancellation_Reason__c, Booking__c
                FROM Cancellation_Fee__c
                WHERE Booking__c = :b.Id];
        System.assertEquals(1, fees.size(), 'Genau eine Fee pro Storno');
        return fees[0];
    }

    /** Komfort: eigener Kurs + Termin fuer n Werktage, dann Storno. */
    private static Cancellation_Fee__c storniereSelbst(User staff, Integer n, String reason) {
        Course__c c = eigenerKurs(staff, 's' + n + reason);
        Course_Date__c t = eigenerTermin(staff, c, n);
        return storniere(staff, t, reason);
    }

    // ---- AC1: Werktag-Stufen ----------------------------------------

    @isTest
    static void testAC1_stufen_grenzen() {
        User staff = mkUser('ac1');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Test.startTest();
        // Price 1000, Policy-Default 10/3 bei 50/100. Jeder Termin
        // unter einem vom staff-User eigenen Kurs (Haus-574 +
        // MIXED_DML-Befund: Non-Setup nach Setup nur inside runAs).
        Cancellation_Fee__c f10 = storniereSelbst(staff, 10, 'Customer');
        Cancellation_Fee__c f9 = storniereSelbst(staff, 9, 'Customer');
        Cancellation_Fee__c f4 = storniereSelbst(staff, 4, 'Customer');
        Cancellation_Fee__c f3 = storniereSelbst(staff, 3, 'Customer');
        Cancellation_Fee__c f0 = storniereSelbst(staff, 0, 'Customer');
        Cancellation_Fee__c fpast = storniereSelbst(staff, -1, 'Customer');
        Test.stopTest();
        System.assertEquals(0, f10.Fee_Amount__c, 'N=10 -> frei');
        System.assertEquals(10, f10.Remaining_Working_Days__c.intValue());
        System.assertEquals(500, f9.Fee_Amount__c, 'N=9 -> haelfte');
        System.assertEquals(500, f4.Fee_Amount__c, 'N=4 -> haelfte');
        System.assertEquals(1000, f3.Fee_Amount__c, 'N=3 -> voll');
        System.assertEquals(1000, f0.Fee_Amount__c, 'N=0 (Tag der Kur) -> voll');
        System.assertEquals(1000, fpast.Fee_Amount__c, 'Storno nach Termin -> voll');
        System.assertEquals(0, fpast.Remaining_Working_Days__c.intValue());
    }

    @isTest
    static void testAC1_feriennahm_reduziertWerkstageUmEins() {
        User staff = mkUser('fei');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Test.startTest();
        // Fenster fuer N=10 OHNE Feiertag, dann EINEN Werktag im Fenster
        // als Feiertag setzen -> N=9. ALLE Non-Setup-DML inside runAs
        // (MIXED_DML-Befund); Kurs/Termin vom staff-User owned (Haus-574).
        Booking__c b;
        System.runAs(staff) {
            Date termin = terminDatumFuerWerkstage(10);
            Date feiertag = null;
            Date d = Date.today();
            while (d < termin) {
                d = d.addDays(1);
                if (!CancellationFeeService.isWeekend(d)) {
                    feiertag = d;
                    break;
                }
            }
            System.assertNotEquals(null, feiertag);
            insert new Feiertag__c(Bezeichnung__c = 'c576 Testfeiertag',
                                   Datum__c = feiertag);
            Course__c c = new Course__c(Title__c = 'c576 Fei Kurs', Price__c = 1000,
                Qualification_Valid_Months__c = 12,
                Qualification_Never_Expires__c = false);
            insert c;
            Course_Date__c t = new Course_Date__c(
                Course__c = c.Id, Date__c = termin,
                Location_Type__c = 'Premises', Capacity__c = 5,
                Min_Participants__c = 1);
            insert t;
            b = mkBooking(t.Id, kontakt().get(0).Id);
            insert b;
            b.Status__c = 'Cancelled';
            b.Cancellation_Reason__c = 'Customer';
            update b;
        }
        Test.stopTest();
        Cancellation_Fee__c f = [
                SELECT Fee_Amount__c, Remaining_Working_Days__c
                FROM Cancellation_Fee__c WHERE Booking__c = :b.Id];
        System.assertEquals(9, f.Remaining_Working_Days__c.intValue(),
            'Feiertag im Fenster reduziert N um genau 1');
        System.assertEquals(500, f.Fee_Amount__c, 'N=9 -> haelfte (Stufenwechsel)');
    }

    // ---- AC2: Policy-Snapshot ----------------------------------------

    @isTest
    static void testAC2_snapshot_unchangedAfterPolicyAndPriceChange() {
        User mgr = mkUser('ac2m');
        grantPs(mgr, 'SCRUM576_Fee_Management');
        User staff = mkUser('ac2');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Test.startTest();
        // Fee 1 auf einem vom staff eigenen Kurs (Haus-574 + MIXED_DML).
        Cancellation_Fee__c fee1 = storniereSelbst(staff, 4, 'Customer'); // 500
        // Haus-574-Pattern: der schreibende User legt seine Objekte selbst
        // an (Owner => Full Control). mgr legt eigenen Kurs (Preis 1000)
        // + Termin an; staff bucht und storniert darauf -> Fee 2.
        Course__c mgrCourse;
        Course_Date__c mgrDate;
        System.runAs(mgr) {
            mgrCourse = new Course__c(Title__c = 'c576 AC2 mgr Kurs',
                Price__c = 1000, Qualification_Valid_Months__c = 12,
                Qualification_Never_Expires__c = false);
            insert mgrCourse;
            mgrDate = new Course_Date__c(
                Course__c = mgrCourse.Id,
                Date__c = terminDatumFuerWerkstage(4),
                Location_Type__c = 'Premises',
                Capacity__c = 5, Min_Participants__c = 1);
            insert mgrDate;
        }
        // Fee 2 auf dem mgr-owned Termin: Booking-Insert inside runAs
        // (Non-Setup nach Setup nur inside runAs).
        Cancellation_Fee__c fee2;
        System.runAs(staff) {
            Booking__c b2 = mkBooking(mgrDate.Id, kontakt().get(0).Id);
            insert b2;
            b2.Status__c = 'Cancelled';
            b2.Cancellation_Reason__c = 'Customer';
            update b2;
            fee2 = [SELECT Id, Fee_Amount__c, Base_Price__c,
                           Policy_Free_Threshold__c, Policy_Half_Percent__c,
                           Booking__c
                    FROM Cancellation_Fee__c WHERE Booking__c = :b2.Id][0];
        }
        // Aenderungen NACH den Fees: Policy (10->15, 50->60) und
        // Kurspreis (1000->2000). Policy-Fixtur ist admin-owned + OWD
        // Private: mgr sieht sie nur mit viewAllRecords (in der PS
        // gesetzt). Preis-Fixtur ist mgr-owned -> Owner hat Full Control.
        // Alles in runAs(mgr): Non-Setup-DML nach Setup-DML nur inside
        // runAs (gemischte Reihenfolge ausserhalb wirft MIXED_DML).
        System.runAs(mgr) {
            Training_Fee_Policy__c p = [
                    SELECT Id, Free_Threshold_Working_Days__c, Half_Percent__c
                    FROM Training_Fee_Policy__c];
            p.Free_Threshold_Working_Days__c = 15;
            p.Half_Percent__c = 60;
            update p;
            Course__c c = [SELECT Id, Price__c FROM Course__c
                           WHERE Id = :mgrCourse.Id];
            c.Price__c = 2000;
            update c;
        }
        Test.stopTest();
        // Beide Fees UNVERAENDERT (AC2):
        List<Cancellation_Fee__c> rr = [
                SELECT Id, Fee_Amount__c, Base_Price__c,
                       Policy_Free_Threshold__c, Policy_Half_Percent__c
                FROM Cancellation_Fee__c
                WHERE Booking__c IN :new List<Id>{ fee1.Booking__c, fee2.Booking__c }];
        System.assertEquals(2, rr.size());
        for (Cancellation_Fee__c f : rr) {
            System.assertEquals(500, f.Fee_Amount__c,
                'Fee-Betrag unchanged nach Policy-/Preis-Aenderung');
            System.assertEquals(1000, f.Base_Price__c,
                'Base-Price-Snapshot unchanged');
            System.assertEquals(10, f.Policy_Free_Threshold__c.intValue(),
                'Snapshot-Schwelle unchanged');
            System.assertEquals(50, f.Policy_Half_Percent__c.doubleValue(),
                'Snapshot-Prozent unchanged');
        }
    }

    // ---- AC3: Waiver --------------------------------------------------

    @isTest
    static void testAC3_waiver_ohneGrund_abgelehnt() {
        User staff = mkUser('ac3');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        User mgr = mkUser('ac3m');
        grantPs(mgr, 'SCRUM576_Fee_Management');
        Test.startTest();
        Cancellation_Fee__c fee = storniereSelbst(staff, 4, 'Customer');
        DmlException caught = null;
        System.runAs(mgr) {
            Cancellation_Fee__c f = [SELECT Waived__c FROM Cancellation_Fee__c
                                     WHERE Id = :fee.Id];
            f.Waived__c = true; // Grund fehlt -> VR SCRUM576_Waiver_Reason_Rule
            try {
                update f;
            } catch (DmlException e) {
                caught = e;
            }
        }
        Test.stopTest();
        System.assertNotEquals(null, caught, 'Waiver ohne Grund muss abgelehnt werden');
        System.assert(caught.getMessage().contains('SCRUM576_Waiver_Reason_Rule')
                || caught.getMessage().contains('reason'),
            'Fehlermeldung nennt den VR-Grund: ' + caught.getMessage());
    }

    @isTest
    static void testAC3_waiver_mitGrund_gespeichert_managerAutoset() {
        User staff = mkUser('ac3b');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        User mgr = mkUser('ac3bm');
        grantPs(mgr, 'SCRUM576_Fee_Management');
        Test.startTest();
        Cancellation_Fee__c fee = storniereSelbst(staff, 4, 'Customer'); // 500
        System.runAs(mgr) {
            Cancellation_Fee__c f = [SELECT Waived__c FROM Cancellation_Fee__c
                                     WHERE Id = :fee.Id];
            f.Waived__c = true;
            f.Waiver_Reason__c = 'Kulanz, Ersatztermin verpasst';
            update f;
        }
        Test.stopTest();
        Cancellation_Fee__c reread = [
                SELECT Waived__c, Waiver_Reason__c, Waiver_Manager__c, Fee_Amount__c
                FROM Cancellation_Fee__c WHERE Id = :fee.Id];
        System.assertEquals(true, reread.Waived__c);
        System.assertEquals('Kulanz, Ersatztermin verpasst', reread.Waiver_Reason__c);
        System.assertEquals(mgr.Id, reread.Waiver_Manager__c,
            'Waiver-Manager Auto-Set auf den bearbeitenden User (AC3)');
        System.assertEquals(500, reread.Fee_Amount__c,
            'Betrag wird durch Waiver NIEMALS genullt (Audit-Trail fuer 581)');
    }

    // ---- AC4: Substitution -------------------------------------------

    @isTest
    static void testAC4_substitution_frei_auch_beiN0() {
        User staff = mkUser('ac4');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Test.startTest();
        // Grund Substitution -> Fee 0 (AUCH bei N=0).
        Cancellation_Fee__c fee = storniereSelbst(staff, 0, 'Substitution');
        Test.stopTest();
        System.assertEquals(0, fee.Fee_Amount__c, 'Substitution -> frei');
        System.assertEquals('Substitution', fee.Cancellation_Reason__c);
    }

    @isTest
    static void testAC4_substitutionLink_gleicherTermin_gueltig_anderer_abgelehnt() {
        User staff = mkUser('ac4l');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        User mgr = mkUser('ac4lm');
        grantPs(mgr, 'SCRUM576_Fee_Management');
        Test.startTest();
        Cancellation_Fee__c fee = storniereSelbst(staff, 4, 'Substitution');
        Id feeId = fee.Id;
        Id feeDateId = [SELECT Course_Date__c FROM Cancellation_Fee__c
                        WHERE Id = :feeId].Course_Date__c;
        Id bookingId = [SELECT Booking__c FROM Cancellation_Fee__c
                        WHERE Id = :feeId].Booking__c;
        // Zweite Buchung auf demselben Termin (gueltiger Ersatz) -
        // Business-DML in runAs (nach Setup-DML).
        Booking__c same;
        System.runAs(staff) {
            same = mkBooking(feeDateId, kontakt().get(0).Id);
            insert same;
        }
        // Zweite Buchung auf einem ANDEREN Termin (ungueltiger Ersatz).
        // tother-Termin inside runAs (MIXED_DML-Befund).
        Booking__c diff;
        Course__c staffKurs = eigenerKurs(staff, 'ac4l');
        System.runAs(staff) {
            Course_Date__c tother = new Course_Date__c(
                Course__c = staffKurs.Id,
                Date__c = terminDatumFuerWerkstage(4),
                Location_Type__c = 'Premises', Capacity__c = 5,
                Min_Participants__c = 1);
            insert tother;
            diff = mkBooking(tother.Id, kontakt().get(0).Id);
            insert diff;
        }
        System.runAs(mgr) {
            Cancellation_Fee__c f = [SELECT Substitute_Booking__c
                                     FROM Cancellation_Fee__c WHERE Id = :feeId];
            f.Substitute_Booking__c = diff.Id;
            DmlException caught = null;
            try {
                update f;
            } catch (DmlException e) {
                caught = e;
            }
            System.assertNotEquals(null, caught,
                'Ersatz auf anderem Termin muss abgelehnt werden');
            System.assert(caught.getMessage().contains('same course date'),
                'Guard-Meldung nennt den Grund: ' + caught.getMessage());
            Cancellation_Fee__c g = [SELECT Substitute_Booking__c
                                     FROM Cancellation_Fee__c WHERE Id = :feeId];
            g.Substitute_Booking__c = same.Id;
            update g; // muss durchlaufen
        }
        Test.stopTest();
        Cancellation_Fee__c reread = [SELECT Substitute_Booking__c
                                      FROM Cancellation_Fee__c WHERE Id = :feeId];
        System.assertEquals(same.Id, reread.Substitute_Booking__c,
            'Gueltiger Ersatz-Link gespeichert');
    }

    // ---- AC5: Company --------------------------------------------------

    @isTest
    static void testAC5_company_frei_auch_beiN0() {
        User staff = mkUser('ac5');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Test.startTest();
        Cancellation_Fee__c f0 = storniereSelbst(staff, 0, 'Company');
        Cancellation_Fee__c f9 = storniereSelbst(staff, 9, 'Company');
        Test.stopTest();
        System.assertEquals(0, f0.Fee_Amount__c, 'Company bei N=0 -> frei');
        System.assertEquals(0, f9.Fee_Amount__c, 'Company bei N=9 -> frei');
        System.assertEquals('Company', f0.Cancellation_Reason__c);
    }

    // ---- Guards: system-managed Felder ---------------------------------

    @isTest
    static void testGuard_systemManaged_feldEdit_abgelehnt() {
        User staff = mkUser('gsm');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        User mgr = mkUser('gsmd');
        grantPs(mgr, 'SCRUM576_Fee_Management');
        Test.startTest();
        Cancellation_Fee__c fee = storniereSelbst(staff, 4, 'Customer'); // 500
        System.runAs(mgr) {
            Cancellation_Fee__c f = [SELECT Fee_Amount__c FROM Cancellation_Fee__c
                                     WHERE Id = :fee.Id];
            f.Fee_Amount__c = 1;
            DmlException caught = null;
            try {
                update f;
            } catch (DmlException e) {
                caught = e;
            }
            System.assertNotEquals(null, caught,
                'Fee_Amount__c ist system-verwaltet -> Edit muss abgelehnt werden');
            System.assert(caught.getMessage().contains('system-managed'),
                'Guard-Meldung: ' + caught.getMessage());
        }
        Test.stopTest();
    }

    // ---- Singleton-Guard (Policy) --------------------------------------

    @isTest
    static void testSingleton_zweiterInsertUndDelete_abgelehnt() {
        // Admin-Kontext: gemessen sieht ein runAs-User die Private-OWD-
        // Fixtur im Test-Kontext nicht; der Guard zaehlt jetzt mit
        // SYSTEM_MODE, ist hier aber ohne runAs am einfachsten zu testen.
        Test.startTest();
        DmlException insertCaught = null;
        DmlException deleteCaught = null;
        try {
            insert new Training_Fee_Policy__c();
        } catch (DmlException e) {
            insertCaught = e;
        }
        List<Training_Fee_Policy__c> pl = [SELECT Id FROM Training_Fee_Policy__c];
        System.assertEquals(1, pl.size(), 'Fixture-Policy muss existieren');
        try {
            delete pl[0];
        } catch (DmlException e) {
            deleteCaught = e;
        }
        Test.stopTest();
        System.assertNotEquals(null, insertCaught,
            'Zweiter Policy-Insert muss abgelehnt werden (Singleton)');
        System.assert(insertCaught.getMessage().contains('singleton'),
            'Insert-Meldung: ' + insertCaught.getMessage());
        System.assertNotEquals(null, deleteCaught,
            'Policy-Delete muss abgelehnt werden');
        System.assert(deleteCaught.getMessage().contains('must exist'),
            'Delete-Meldung: ' + deleteCaught.getMessage());
    }


    // ---- Bulk: 200 Stornos in EINEM Trigger-Lauf ------------------------

    @isTest
    static void testBulk_200Stornos_einTriggerlauf() {
        User staff = mkUser('blk');
        grantPs(staff, 'SCRUM575_Booking_Staff');
        Id contactId = kontakt().get(0).Id;
        Id dateId;
        List<Booking__c> toCancel;
        Course__c bulkKurs = eigenerKurs(staff, 'bulk');
        System.runAs(staff) {
            // Termin+Kapazitaet inside runAs, unter staff-eigenem Kurs
            // (MIXED_DML- + Haus-574-Befund).
            Course_Date__c t = new Course_Date__c(
                Course__c = bulkKurs.Id,
                Date__c = terminDatumFuerWerkstage(9),
                Location_Type__c = 'Premises', Capacity__c = 5,
                Min_Participants__c = 1);
            insert t;
            t.Capacity__c = 250; // alle 200 faehig -> alle Booked
            update t;
            dateId = t.Id;
            List<Booking__c> batch = new List<Booking__c>();
            Datetime t0 = Datetime.now().addDays(-3);
            for (Integer i = 0; i < 200; i++) {
                batch.add(mkBooking(t.Id, contactId));
            }
            insert batch;
            toCancel = [SELECT Id, Status__c, Cancellation_Reason__c
                        FROM Booking__c WHERE Course_Date__c = :t.Id];
        }
        Test.startTest();
        Integer qBefore = Limits.getQueries();
        System.runAs(staff) {
            for (Booking__c b : toCancel) {
                b.Status__c = 'Cancelled';
                b.Cancellation_Reason__c = 'Customer';
            }
            update toCancel; // EIN DML -> EIN after-update-Event
        }
        Integer used = Limits.getQueries() - qBefore;
        Test.stopTest();
        // Konstant pro Event (nicht pro Record): Fee-Service 3 Queries
        // + Promotion-Guards/575-Pfad + Test-Rahmen (Haus-574-Lektion).
        System.assert(used <= 12, 'Bulk: zu viele Queries pro Trigger-Event: ' + used);
        List<Cancellation_Fee__c> fees = [SELECT Id FROM Cancellation_Fee__c
                                          WHERE Course_Date__c = :dateId];
        System.assertEquals(200, fees.size(), 'Bulk: 200 Fee-Datensaetzecreated');
    }

    // ---- FLS negativ (describe-basiert, 575-Messung) --------------------

    @isTest
    static void testFls_viewerBetraege_undNegativUser() {
        User viewer = mkUser('flsv');
        grantPs(viewer, 'SCRUM576_Fee_Viewer');
        User neg = mkUser('flsn');
        Test.startTest();
        // Ruling 25224: Viewer sieht BETRAEGE (Read-Flip), aber keine
        // Policy-Snapshot-/Waiver-Felder. Describe-basiert, weil runAs
        // im Test-Kontext Object-Permissions fuer SOQL/DML NICHT
        // enforced (575-Diag 707WU00001e0frg); die echte Gate-Wirkung
        // misst der Tester ausserhalb des Test-Kontexts in der Org.
        System.runAs(viewer) {
            DescribeSObjectResult d = Cancellation_Fee__c.sObjectType.getDescribe();
            System.assert(d.isAccessible(), 'Viewer: Fee-Objekt zugraeglich');
            Map<String, Schema.SObjectField> flds = d.fields.getMap();
            System.assert(flds.get('Fee_Amount__c').getDescribe().isAccessible(),
                'Ruling 25224: Fee_Amount__c fuer Viewer ZUGRAEGlich');
            System.assert(flds.get('Base_Price__c').getDescribe().isAccessible(),
                'Ruling 25224: Base_Price__c fuer Viewer ZUGRAEGlich');
            System.assert(!flds.get('Policy_Free_Threshold__c').getDescribe().isAccessible(),
                'Policy-Snapshot bleibt Management-only');
            System.assert(!flds.get('Waiver_Reason__c').getDescribe().isAccessible(),
                'Waiver_Reason bleibt Management-only');
            System.assert(!flds.get('Waiver_Manager__c').getDescribe().isAccessible(),
                'Waiver_Manager bleibt Management-only');
        }
        System.runAs(neg) {
            DescribeSObjectResult d = Cancellation_Fee__c.sObjectType.getDescribe();
            System.assert(!d.isAccessible() && !d.isCreateable() && !d.isUpdateable(),
                'User ohne Fee-PS hat keinen Object-Zugriff');
        }
        Test.stopTest();
    }
}