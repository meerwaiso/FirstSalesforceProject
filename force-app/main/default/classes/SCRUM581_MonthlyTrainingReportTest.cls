/**
 * [SCRUM-581] Testsuite fuer TrainingReportController (AC-gemappt,
 * Design-Test-Liste). Haus-Muster 578/580: Setup-DML (User + PSA)
 * zuerst, Nicht-Setup-DML in einem runAs(RunningUser)-Savepoint,
 * GENAU EIN Test.startTest/stopTest-Paar pro Methode, ASCII only.
 *
 * GEMESSE Compiler-/Org-Fakten, die hier einhalten (Notizen 581):
 * Capacity__c ist double; PermissionSet.Name statt DeveloperName;
 * GROUP-BY-Query laeuft dynamic; SUM/COUNT-Typing ueber expr0.
 */
@isTest
private class SCRUM581_MonthlyTrainingReportTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        seq++;
        User u = new User(
            Alias = 's581' + (seq < 10 ? '0' : '') + seq,
            Username = 'scr581.' + tag + '.' + seq + '@example.com',
            Email = 'scr581.' + tag + '.' + seq + '@example.com',
            FirstName = 'S581',
            LastName = tag,
            ProfileId = [SELECT Id FROM Profile
                         WHERE Name = 'Standard User' LIMIT 1].Id,
            LocaleSidKey = 'de_DE',
            TimeZoneSidKey = 'Europe/Berlin',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'de');
        return u;
    }

    private static void grantPs(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    /** Letzter abgeschlossener Monat als YYYY-MM (LWC-Default). */
    private static String lastClosedMonth() {
        Date now = Date.today();
        Date first = Date.newInstance(now.year(), now.month(), 1);
        Date prev = first.addDays(-1);
        return String.valueOf(prev.year()) + '-'
            + (prev.month() < 10 ? '0' : '') + prev.month();
    }

    /** Monatsfenster [start, end] fuer ein YYYY-MM (Apex Dates
     *  sind Werte - Rueckgabe als Liste, nicht per Referenz). */
    private static List<Date> monthWindow(String ym) {
        String[] p = ym.split('-');
        Date start = Date.newInstance(Integer.valueOf(p[0]),
            Integer.valueOf(p[1]), 1);
        Date endD = start.addMonths(1).addDays(-1);
        return new List<Date>{start, endD};
    }

    private static Course__c mkKurs(User u, String tag,
                                    Decimal price) {
        Course__c k = new Course__c(Title__c = 'c581 ' + tag,
            Price__c = price, Qualification_Valid_Months__c = 12);
        insert k;
        return k;
    }

    private static Course_Date__c mkTermin(Id kursId, Date d,
                                           Integer cap) {
        Course_Date__c t = new Course_Date__c(
            Course__c = kursId, Date__c = d,
            Location_Type__c = 'Premises', Capacity__c = cap,
            Min_Participants__c = 1);
        insert t;
        return t;
    }

    private static Account mkAccount(User u, String tag) {
        Account a = new Account(Name = 'c581 ' + tag + ' AG');
        insert a;
        return a;
    }

    private static Contact mkContact(Id accId, String tag) {
        Contact c = new Contact(LastName = 'c581 ' + tag,
            AccountId = accId);
        insert c;
        return c;
    }

    private static Booking__c mkBooking(Id contactId, Id terminId,
                                        String status) {
        Booking__c b = new Booking__c(Contact__c = contactId,
            Course_Date__c = terminId, Status__c = status);
        insert b;
        return b;
    }

    private static Course_Attendance__c mkAttendance(
            Id contactId, Id terminId, Boolean attended) {
        Course_Attendance__c a = new Course_Attendance__c(
            Contact__c = contactId, Course_Date__c = terminId,
            Attended__c = attended);
        insert a;
        return a;
    }

    private static Cancellation_Fee__c mkFee(Id bookingId,
                                             Id terminId,
                                             Decimal amount,
                                             Boolean waived,
                                             String reason) {
        Cancellation_Fee__c f = new Cancellation_Fee__c(
            Booking__c = bookingId,
            Course_Date__c = terminId, Fee_Amount__c = amount,
            Waived__c = waived, Waiver_Reason__c = reason);
        insert f;
        return f;
    }

    private static Qualification__c mkQual(Id contactId,
                                           Id modelId, Id accId,
                                           Date fromD, Date untilD,
                                           Boolean migrated) {
        return new Qualification__c(
            Contact__c = contactId, Course__c = null,
            Device_Model__c = modelId, Employer_Account__c = accId,
            Valid_From__c = fromD, Valid_Until__c = untilD,
            Is_Migrated__c = migrated);
    }

    private static Product2 mkModel(User u, String tag) {
        Product2 p = new Product2(Name = 'c581 Modell ' + tag,
            IsActive = true);
        insert p;
        return p;
    }

    // ---- AC1: Fill Rate pro Termin + Kurs-Rollup -------------------

    @isTest
    static void testAC1_fillRatePerDateAndCourse() {
        User running = mkUser('r1');
        insert running;
        User mgmt = mkUser('r1m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        List<User> setupUsers = new List<User>{running, mgmt};
        System.runAs(running) {
            List<Course__c> kurs = new List<Course__c>{
                mkKurs(running, 'ac1', 100),
                mkKurs(running, 'ac1b', 200)};
            // Termin 1: Kapazitaet 10, 7 gebucht -> 70 %
            Course_Date__c t1 = mkTermin(kurs[0].Id,
                Date.newInstance(ms.year(), ms.month(), 10), 10);
            // Termin 2 (gleicher Kurs): Kapazitaet 5, 5 gebucht -> 100 %
            Course_Date__c t2 = mkTermin(kurs[0].Id,
                Date.newInstance(ms.year(), ms.month(), 15), 5);
            // Termin ausserhalb des Monats: excluded
            Course_Date__c tOut = mkTermin(kurs[1].Id,
                me.addDays(3), 10);
            Contact c1 = mkContact(null, 'ac1');
            mkBooking(c1.Id, t1.Id, 'Booked');
            for (Integer i = 0; i < 6; i++) {
                mkBooking(mkContact(null, 'ac1b' + i).Id, t1.Id,
                    'Booked');
            }
            mkBooking(mkContact(null, 'ac1c').Id, t2.Id, 'Booked');
            for (Integer i = 0; i < 4; i++) {
                mkBooking(mkContact(null, 'ac1d' + i).Id, t2.Id,
                    'Booked');
            }
            // Waiting zaehlt NICHT als gebucht.
            mkBooking(mkContact(null, 'ac1w').Id, t1.Id, 'Waiting');
            // Ausserhalb: 3 Buchungen auf tOut - duerfen nowhere
            // auftauchen.
            for (Integer i = 0; i < 3; i++) {
                mkBooking(mkContact(null, 'ac1out' + i).Id,
                    tOut.Id, 'Booked');
            }
        }
        System.runAs(mgmt) {
            Test.startTest();
            TrainingReportController.ReportData rep =
                TrainingReportController.getReport(ym);
            Test.stopTest();
            System.assertEquals('OK', rep.status);
            System.assertEquals(2, rep.fillByDate.size(),
                'AC1: nur Termine des Monats');
            // Sortierung nicht garantiert - per Label suchen.
            Decimal rate1 = null;
            Decimal rate2 = null;
            Integer capOut = 0;
            for (TrainingReportController.DateFillRow r
                    : rep.fillByDate) {
                if (r.capacity == 10) {
                    rate1 = r.fillRate;
                    System.assertEquals(7, r.booked);
                } else if (r.capacity == 5) {
                    rate2 = r.fillRate;
                    System.assertEquals(5, r.booked);
                }
            }
            System.assertEquals(70.0, rate1,
                'AC1: 7/10 = 70 %');
            System.assertEquals(100.0, rate2,
                'AC1: 5/5 = 100 %');
            // Kurs-Rollup: Kurs ac1 = (7+5)/(10+5) = 80 %
            System.assertEquals(1, rep.fillByCourse.size(),
                'AC1: nur ein Kurs im Monat (zweiter excluded)');
            System.assertEquals(80.0, rep.fillByCourse[0].fillRate,
                'AC1: Rollup (7+5)/(10+5) = 80 %');
            System.assertEquals(15, rep.fillByCourse[0].capacityTotal);
            System.assertEquals(12, rep.fillByCourse[0].bookedTotal);
        }
    }

    // ---- AC2: No-Show-Zaehler (Teilnahmeflag) ----------------------

    @isTest
    static void testAC2_noShowCount() {
        User running = mkUser('r2');
        insert running;
        User mgmt = mkUser('r2m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        System.runAs(running) {
            Course__c kurs = mkKurs(running, 'ac2', 100);
            Course_Date__c t = mkTermin(kurs.Id,
                Date.newInstance(ms.year(), ms.month(), 10), 10);
            Course_Date__c tOut = mkTermin(kurs.Id,
                me.addDays(5), 10);
            // 2x No-Show (Attended=false)
            mkAttendance(mkContact(null, 'ac2a').Id, t.Id, false);
            mkAttendance(mkContact(null, 'ac2b').Id, t.Id, false);
            // 1x teilgenommen (zaehlt nicht)
            mkAttendance(mkContact(null, 'ac2c').Id, t.Id, true);
            // 1x auerhalb des Monats (zaehlt nicht)
            mkAttendance(mkContact(null, 'ac2d').Id, tOut.Id,
                false);
        }
        System.runAs(mgmt) {
            Test.startTest();
            TrainingReportController.ReportData rep =
                TrainingReportController.getReport(ym);
            Test.stopTest();
            System.assertEquals('OK', rep.status);
            System.assertEquals(2, rep.noShowCount,
                'AC2: nur Attended=false im Monatsfenster');
        }
    }

    // ---- AC3: Umsaetze getrennt ------------------------------------

    @isTest
    static void testAC3_revenueSeparate() {
        User running = mkUser('r3');
        insert running;
        User mgmt = mkUser('r3m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        System.runAs(running) {
            Course__c kurs = mkKurs(running, 'ac3', 250);
            Course_Date__c t = mkTermin(kurs.Id,
                Date.newInstance(ms.year(), ms.month(), 10), 10);
            // 4 gebuchte Plaetze x 250 = 1000 Trainings-Umsatz
            for (Integer i = 0; i < 4; i++) {
                mkBooking(mkContact(null, 'ac3b' + i).Id, t.Id,
                    'Booked');
            }
            // Gebuehr 300 (Waived=false) zaehlt als Umsatz
            Booking__c feeBook = mkBooking(
                mkContact(null, 'ac3fee').Id, t.Id, 'Cancelled');
            mkFee(feeBook.Id, t.Id, 300, false, null);
            // Gebuehr 150 (Waived=true) zaehlt NICHT
            Booking__c feeBook2 = mkBooking(
                mkContact(null, 'ac3fee2').Id, t.Id, 'Cancelled');
            mkFee(feeBook2.Id, t.Id, 150, true, 'Grund');
        }
        System.runAs(mgmt) {
            Test.startTest();
            TrainingReportController.ReportData rep =
                TrainingReportController.getReport(ym);
            Test.stopTest();
            System.assertEquals('OK', rep.status);
            System.assertEquals(1000.00, rep.trainingRevenue,
                'AC3: 4 x 250 = 1000 (platzbasiert)');
            System.assertEquals(300.00, rep.feeRevenue,
                'AC3: nur Waived=false zaehlt (300, nicht 450)');
        }
    }

    // ---- AC4: Gap-Liste as of Monatsende + PII ---------------------

    @isTest
    static void testAC4_gapListAsOfMonthEnd() {
        User mgmt = mkUser('r4m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        TrainingReportController.ReportData rep;
        // Fixture UNTER runAs(mgmt) - 580-Haus-Form (gleicher User
        // wie der Controller-Call; Private-OWD-Test-Kontext-Befund
        // in docs/SCRUM-581-notizen.md).
        System.runAs(mgmt) {
            Product2 m1 = mkModel(mgmt, 'gap1');
            Product2 m2 = mkModel(mgmt, 'gap2');
            Product2 m3 = mkModel(mgmt, 'gap3');
            // Account A: Historie auf m1, zum Monatsende noch aktiv
            // -> NICHT in der Liste.
            Account accA = mkAccount(mgmt, 'gapA');
            Contact cA = mkContact(accA.Id, 'gapA1');
            insert mkQual(cA.Id, m1.Id, accA.Id,
                ms.addDays(-30), me, false);
            // Account B: Historie auf m2, Valid_Until < monthEnd
            // -> aktive Zahl faellt auf 0 -> IN der Liste.
            Account accB = mkAccount(mgmt, 'gapB');
            Contact cB = mkContact(accB.Id, 'gapB1');
            insert mkQual(cB.Id, m2.Id, accB.Id,
                ms.addDays(-30), me.addDays(-5), false);
            // Account C: nur Zeile ohne Historie zum Monatsende
            // -> nicht in der Liste (25265(b)).
            Account accC = mkAccount(mgmt, 'gapC');
            Contact cC = mkContact(accC.Id, 'gapC1');
            insert mkQual(cC.Id, m3.Id, accC.Id,
                me.addDays(5), null, false);
            Test.startTest();
            rep = TrainingReportController.getReport(ym);
            Test.stopTest();
        }
        System.assertEquals('OK', rep.status);
        System.assertEquals(1, rep.gapList.size(),
            'AC4: nur Account B (Historie + 0 aktive zum '
                + 'Monatsende)');
        System.assertEquals('c581 gapB AG',
            rep.gapList[0].accountName,
            'AC4: Account-Name');
        System.assertEquals('c581 Modell gap2',
            rep.gapList[0].modelName,
            'AC4: Modell-Name');
        // PII-Check (25214): Payload traegt keine Kontaktnamen.
        for (TrainingReportController.GapRow g : rep.gapList) {
            System.assertNotEquals('c581 gapB1', g.accountName,
                'AC4/25214: keine individuelle PII');
        }
    }

    // ---- AC5: management-only --------------------------------------

    @isTest
    static void testAC5_mgmtOnly() {
        User running = mkUser('r5');
        insert running;
        User mgmt = mkUser('r5m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        User Vertrieb = mkUser('r5v');   // traegt die PS nicht
        insert Vertrieb;
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        System.runAs(running) {
            Course__c kurs = mkKurs(running, 'ac5', 100);
            Course_Date__c t = mkTermin(kurs.Id,
                Date.newInstance(ms.year(), ms.month(), 10), 10);
            mkBooking(mkContact(null, 'ac5a').Id, t.Id, 'Booked');
        }
        TrainingReportController.ReportData ok;
        TrainingReportController.ReportData denied;
        System.runAs(mgmt) {
            Test.startTest();
            ok = TrainingReportController.getReport(ym);
            Test.stopTest();
        }
        System.runAs(Vertrieb) {
            denied = TrainingReportController.getReport(ym);
        }
        System.assertEquals('OK', ok.status,
            'AC5: PS-Inhaber sieht Daten');
        System.assertEquals('NO_ACCESS', denied.status,
            'AC5/25214: Nicht-Inhaber (Vertrieb) verweigert');
    }

    // ---- Monatsgrenze + Zuordnung nach Kursdatum -------------------

    @isTest
    static void testMonthBoundaryAndAttribution() {
        User running = mkUser('r6');
        insert running;
        User mgmt = mkUser('r6m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        System.runAs(running) {
            Course__c kurs = mkKurs(running, 'ac6', 100);
            // Termin am ERSTEN und am LETZTEN Tag des Monats: beide
            // zaehlen (Grenzefall einschliesslich).
            Course_Date__c tFirst = mkTermin(kurs.Id, ms, 10);
            Course_Date__c tLast = mkTermin(kurs.Id, me, 10);
            mkBooking(mkContact(null, 'ac6a').Id, tFirst.Id,
                'Booked');
            mkBooking(mkContact(null, 'ac6b').Id, tLast.Id,
                'Booked');
            // No-Show + Gebuehr am letzten Tag zaehlen ebenfalls im
            // Monatsreport (Zuordnung nach Kursdatum-Monat).
            mkAttendance(mkContact(null, 'ac6c').Id, tLast.Id,
                false);
            Booking__c mbBook = mkBooking(
                mkContact(null, 'ac6fee').Id, tLast.Id,
                'Cancelled');
            mkFee(mbBook.Id, tLast.Id, 50, false, null);
        }
        System.runAs(mgmt) {
            Test.startTest();
            TrainingReportController.ReportData rep =
                TrainingReportController.getReport(ym);
            Test.stopTest();
            System.assertEquals('OK', rep.status);
            System.assertEquals(2, rep.fillByDate.size(),
                'Grenze: erster + letzter Tag zaehlen');
            System.assertEquals(1, rep.noShowCount,
                'Zuordnung: No-Show am Monatsletzten zaehlt');
            System.assertEquals(50.00, rep.feeRevenue,
                'Zuordnung: Gebuehr am Monatsletzten zaehlt');
        }
    }

    // ---- 582-Naht: migrierte Zeilen werden EINbezogen --------------

    @isTest
    static void testSeam_migrated() {
        User mgmt = mkUser('r7m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        TrainingReportController.ReportData rep;
        System.runAs(mgmt) {
            Product2 m1 = mkModel(mgmt, 'seam1');
            Account acc = mkAccount(mgmt, 'seamA');
            Contact c = mkContact(acc.Id, 'seam1');
            insert mkQual(c.Id, m1.Id, acc.Id, ms.addDays(-30),
                me.addDays(-5), true);
            Test.startTest();
            rep = TrainingReportController.getReport(ym);
            Test.stopTest();
        }
        System.assertEquals('OK', rep.status);
        System.assertEquals(1, rep.gapList.size(),
            '582-Naht: migrierte Zeilen werden in Aggregationen '
                + 'einbezogen (reale Historie)');
    }

    // ---- Bulk: 200+ Zeilen, ein Call -------------------------------

    @isTest
    static void testBulk_200Rows_einCall() {
        User mgmt = mkUser('r8m');
        insert mgmt;
        grantPs(mgmt, 'SCRUM581_Management_Report');
        String ym = lastClosedMonth();
        List<Date> win = monthWindow(ym);
        Date ms = win[0], me = win[1];
        TrainingReportController.ReportData rep;
        System.runAs(mgmt) {
            Product2 m1 = mkModel(mgmt, 'bulk1');
            Course__c kurs = mkKurs(mgmt, 'bulk', 100);
            Course_Date__c t = mkTermin(kurs.Id,
                Date.newInstance(ms.year(), ms.month(), 10), 500);
            List<Contact> contacts = new List<Contact>();
            for (Integer i = 0; i < 110; i++) {
                contacts.add(new Contact(
                    LastName = 'c581 Bulk' + i));
            }
            insert contacts;
            Account bulkAcc = mkAccount(mgmt, 'bulkA');
            for (Contact c : contacts) {
                c.AccountId = bulkAcc.Id;
            }
            update contacts;
            List<Booking__c> bookings = new List<Booking__c>();
            List<Course_Attendance__c> atts =
                new List<Course_Attendance__c>();
            List<Qualification__c> quals =
                new List<Qualification__c>();
            for (Contact c : contacts) {
                bookings.add(new Booking__c(
                    Contact__c = c.Id, Course_Date__c = t.Id,
                    Status__c = 'Booked'));
                atts.add(new Course_Attendance__c(
                    Contact__c = c.Id, Course_Date__c = t.Id,
                    Attended__c = false));
                quals.add(mkQual(c.Id, m1.Id, bulkAcc.Id,
                    ms.addDays(-30), me.addDays(-5), false));
            }
            insert bookings;
            insert atts;
            insert quals;
            Test.startTest();
            rep = TrainingReportController.getReport(ym);
            Test.stopTest();
        }
        System.assertEquals('OK', rep.status);
        System.assertEquals(110, rep.fillByDate[0].booked,
            'Bulk: 110 Buchungen gezaehlt');
        System.assertEquals(110, rep.noShowCount,
            'Bulk: 110 No-Shows gezaehlt');
        System.assertEquals(11000.00, rep.trainingRevenue,
            'Bulk: 110 x 100 = 11000');
        System.assertEquals(1, rep.gapList.size(),
            'Bulk: Gap-Liste bei Volumen (ein Account, ein '
                + 'Modell, 0 aktive)');
    }
}
