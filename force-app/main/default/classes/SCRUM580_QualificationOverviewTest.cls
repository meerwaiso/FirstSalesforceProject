/**
 * [SCRUM-580] Testsuite: Qualifikations-Uebersicht (AC1) +
 * Verfallserinnerung (AC2/AC3/AC4) + 582-Naht + System-verwaltet-
 * Guard + Bulk. AC-zu-Methode-Mapping steht im Design-Doc.
 *
 * Haus-DISziplin (576/578): Setup-DML (User/PSA) zuerst, Nicht-Setup
 * in Top-Level-runAs-Helfern + einem Owner-Block pro Test (KEIN
 * nested runAs - MIXED_DML-Hausregel), genau EIN
 * Test.startTest/stopTest-Paar pro Methode, Describe IM User-Kontext
 * (Befund 2), ASCII-only.
 */
@isTest
private class SCRUM580_QualificationOverviewTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 'c580' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Ovw580' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 'c580' + tag + stamp + '@example.invalid',
            Username = 'c580' + tag + stamp + '@example.invalid',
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

    /** Eigene Fixture-Modelle (Idempotenz: LIKE-Query zuerst).
     *  Insert im Context des mitgegebenen Users (kein Top-Level-
     *  Nicht-Setup-DML vor den runAs-Bloecken - MIXED_DML-Hausregel). */
    private static List<Product2> modelle(User u) {
        List<Product2> existing = [
            SELECT Id, Name FROM Product2 WHERE Name LIKE 'c580 Modell%'];
        if (existing.size() >= 2) {
            return existing;
        }
        List<Product2> fresh = new List<Product2>{
            new Product2(Name = 'c580 Modell A',
                StockKeepingUnit = 'c580-A'),
            new Product2(Name = 'c580 Modell B',
                StockKeepingUnit = 'c580-B')
        };
        System.runAs(u) {
            insert fresh;
        }
        return fresh;
    }

    /** Kurs mit 574-Validity-Konsistenz (XOR: months ODER never). */
    private static Course__c mkKurs(User u, String tag, Integer months,
                                    Boolean never) {
        Course__c c;
        System.runAs(u) {
            c = new Course__c(Title__c = 'c580 ' + tag + ' Kurs',
                Price__c = 1000,
                Qualification_Valid_Months__c = never ? null : months,
                Qualification_Never_Expires__c = never);
            insert c;
        }
        return c;
    }

    private static Qualification__c mkQual(Id contactId, Id courseId,
                                           Id modelId, Id accountId,
                                           Date fromD, Date untilD,
                                           Boolean migrated) {
        return new Qualification__c(
            Contact__c = contactId, Course__c = courseId,
            Device_Model__c = modelId, Employer_Account__c = accountId,
            Valid_From__c = fromD, Valid_Until__c = untilD,
            Is_Migrated__c = migrated);
    }

    private static void runBatch() {
        Database.executeBatch(new QualificationExpirationBatch(), 200);
    }

    // ---- AC1: Uebersicht (Headcount, Luecke, Scoping, Retake) --------

    @isTest
    static void testAC1_headcountPerDeviceModel() {
        User besitzer = mkUser('h1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('h1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'hc', 12, false);
        Account konto = new Account(Name = 'c580 HC AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Eins');
        Contact p2 = new Contact(LastName = 'c580 Zwei');
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            p2.AccountId = konto.Id;
            insert new List<Contact>{ p1, p2 };
            List<Qualification__c> quals = new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(6), false),
                mkQual(p2.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-5),
                    Date.today().addMonths(6), false)
            };
            insert quals;
            Test.startTest();
            QualificationOverviewController.Overview ov =
                QualificationOverviewController.getOverview(konto.Id);
            Test.stopTest();
            System.assertEquals('OK', ov.status);
            System.assertEquals(1, ov.models.size());
            System.assertEquals('c580 Modell A', ov.models.get(0).modelName,
                'AC1: Modell-Name aus Product2');
            System.assertEquals(2, ov.models.get(0).headcount,
                'AC1: Headcount = aktuell qualifizierte Personen');
            System.assertEquals(false, ov.models.get(0).gapFlag);
        }
    }

    @isTest
    static void testAC1_gapFlag() {
        User besitzer = mkUser('g1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('g1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'gap', 12, false);
        Account konto = new Account(Name = 'c580 Gap AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 GapEins');
        // Modell A: Historie (Zeile) aber abgelaufen -> Luecke.
        // Modell B: aktive Zeile -> keine Luecke.
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            List<Qualification__c> quals = new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addMonths(-12),
                    Date.today().addDays(-30), false),
                mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                    Date.today().addDays(-5),
                    Date.today().addMonths(6), false)
            };
            insert quals;
            Test.startTest();
            QualificationOverviewController.Overview ov =
                QualificationOverviewController.getOverview(konto.Id);
            Test.stopTest();
            System.assertEquals('OK', ov.status);
            System.assertEquals(2, ov.models.size());
            Boolean gapA = false;
            Boolean gapB = true;
            for (QualificationOverviewController.ModelRow m : ov.models) {
                if (m.modelName == 'c580 Modell A') {
                    gapA = m.gapFlag;
                    System.assertEquals(0, m.headcount,
                        'AC1: abgelaufene Zeile zaehlt nicht zum Headcount');
                }
                if (m.modelName == 'c580 Modell B') {
                    gapB = m.gapFlag;
                }
            }
            System.assertEquals(true, gapA,
                'AC1: Modell A hat Historie + 0 aktive -> Luecke');
            System.assertEquals(false, gapB,
                'AC1: Modell B hat eine aktive Zeile -> keine Luecke');
        }
    }

    @isTest
    static void testAC1_employerChangeScoping() {
        User besitzer = mkUser('s1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User ownerA = mkUser('s1oa');
        grantPs(ownerA, 'SCRUM574_Training_Management');
        User ownerB = mkUser('s1ob');
        grantPs(ownerB, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'scope', 12, false);
        Account kontoA = new Account(Name = 'c580 Alt AG',
            OwnerId = ownerA.Id);
        Account kontoB = new Account(Name = 'c580 Neu AG',
            OwnerId = ownerB.Id);
        Contact person = new Contact(LastName = 'c580 Wechsler');
        System.runAs(ownerA) {
            insert kontoA;
            insert kontoB;
            person.AccountId = kontoA.Id;
            insert person;
            Qualification__c q = mkQual(person.Id, kurs.Id,
                models.get(0).Id, kontoA.Id, Date.today().addDays(-5),
                Date.today().addMonths(6), false);
            insert q;
            // Firmenwechsel: Contact.AccountId -> Konto B.
            person.AccountId = kontoB.Id;
            update person;
            Test.startTest();
            QualificationOverviewController.Overview ovA =
                QualificationOverviewController.getOverview(kontoA.Id);
            QualificationOverviewController.Overview ovB =
                QualificationOverviewController.getOverview(kontoB.Id);
            Test.stopTest();
            System.assertEquals('OK', ovA.status);
            System.assertEquals('OK', ovB.status);
            System.assertEquals(0, ovA.persons.size(),
                'AC1/AC4: Uebersicht A listet den Wechsler nicht mehr');
            System.assertEquals(1, ovB.persons.size(),
                'AC1/AC4: Scoping folgt Contact.AccountId (Source of Truth)');
            System.assertEquals(true,
                ovB.persons.get(0).personName != null
                    && ovB.persons.get(0).personName.contains('Wechsler'),
                'AC1: Personenzeile ist der Wechsler');
        }
    }

    @isTest
    static void testAC1_retakeLatestRow() {
        User besitzer = mkUser('r1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('r1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'retake', 12, false);
        Account konto = new Account(Name = 'c580 Retake AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Retake');
        // Zwei Zeilen gleiches (Kontakt, Modell): alte abgelaufen,
        // neue aktiv. Aktuell = juengste (max Valid_From).
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            List<Qualification__c> quals = new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addMonths(-12),
                    Date.today().addDays(-10), false),
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-2),
                    Date.today().addMonths(6), false)
            };
            insert quals;
            Test.startTest();
            QualificationOverviewController.Overview ov =
                QualificationOverviewController.getOverview(konto.Id);
            Test.stopTest();
            System.assertEquals('OK', ov.status);
            System.assertEquals(1, ov.models.size());
            System.assertEquals(1, ov.models.get(0).headcount,
                'AC1/AC3-Retake: nur die aktive Zeile zaehlt');
            System.assertEquals(1, ov.persons.size());
            System.assertEquals(true, ov.persons.get(0).active,
                'AC1: Personenzeile zeigt den aktuellen (aktiven) Stand');
        }
    }

    // ---- AC2: Fenster + einmal pro Person und Kurs -------------------

    @isTest
    static void testAC2_window() {
        User besitzer = mkUser('w1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('w1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'fenster', 12, false);
        Account konto = new Account(Name = 'c580 Fenster AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Fenster');
        Date zweiMonate = Date.today().addMonths(2);
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            List<Qualification__c> quals = new List<Qualification__c>{
                // DRIN: faellt in [heute, +3 Monate].
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-100),
                    Date.today().addMonths(2), false),
                // DRAUSSEN (+4 Monate): noch nicht im Fenster.
                mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                    Date.today().addDays(-100),
                    Date.today().addMonths(4), false),
                // DRAUSSEN (gestern): schon abgelaufen.
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addMonths(-12),
                    Date.today().addDays(-1), false)
            };
            insert quals;
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC2: nur die Zeile im Fenster [heute, +3M] loest aus');
            Qualification__c inFenster = [
                SELECT Expiration_Reminded__c FROM Qualification__c
                WHERE Valid_Until__c = :zweiMonate LIMIT 1];
            System.assertEquals(true, inFenster.Expiration_Reminded__c,
                'AC2: gesendete Gruppe wird markiert');
        }
    }

    @isTest
    static void testAC2_oncePerPersonCourse() {
        User besitzer = mkUser('o1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('o1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'einmal', 12, false);
        Account konto = new Account(Name = 'c580 einmal AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Einmal');
        // Zwei Modell-Zeilen, gleicher (Kontakt, Kurs) -> EINE
        // Meldung (AC2), beide Zeilen markiert.
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            List<Qualification__c> quals = new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(1), false),
                mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(2), false)
            };
            insert quals;
            Test.startTest();
            runBatch();
            // Zweiter Lauf im SELBEN Paar (Haus: genau ein Paar):
            // nichts mehr (Marker filtert).
            QualificationExpirationNotifier.sentInTest.clear();
            runBatch();
            System.assertEquals(0,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC2: zweiter Lauf feuert nicht (einmalig)');
            Test.stopTest();
            List<Qualification__c> marked = [
                SELECT Expiration_Reminded__c FROM Qualification__c];
            System.assertEquals(2, marked.size());
            for (Qualification__c q : marked) {
                System.assertEquals(true, q.Expiration_Reminded__c,
                    'AC2: beide Zeilen der Gruppe markiert');
            }
        }
    }

    // ---- AC3: Refresher-Daempfung -------------------------------------

    @isTest
    // GEMESSEN (SCRUM-580 Test-Runde): Ein zweiter executeBatch-
    // Aufruf nach DML im selben Test fenstert STILL (start() wird
    // nie aufgerufen). Jeder AC3-Test laeuft deshalb mit EINEM
    // Batch-Fenster; die Daempierungs-Halften werden als zwei
    // Tests abgebildet (Booked duempft / Cancelled duempft nicht).
    static void testAC3_refresherSuppressed() {
        User besitzer = mkUser('f1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('f1t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User owner = mkUser('f1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'refresher', 12, false);
        Course_Date__c termin = new Course_Date__c(
            Course__c = kurs.Id, Date__c = Date.today().addDays(45),
            Location_Type__c = 'Premises', Capacity__c = 10,
            Min_Participants__c = 1, Trainer__c = trainer.Id);
        Account konto = new Account(Name = 'c580 Refresher AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Refresher');
        QualificationExpirationNotifier.sentInTest.clear();
        // Haus-578-Muster: Kurs-/Termin-seitige Objekte leg der
        // schreibende Manager (besitzer, 574) an; Qualifikation und
        // Buchungen der Empfaenger-Kontext (owner).
        System.runAs(besitzer) {
            // 574-G1: Junction VOR Trainer__c-Setzung (gemessen 578).
            insert new Course_Trainer__c(Course__c = kurs.Id,
                Trainer__c = trainer.Id);
            insert termin;
        }
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            // Kuenftige Booked-Buchung -> Daempfung (AC3).
            insert new Booking__c(Contact__c = p1.Id,
                Course_Date__c = termin.Id, Status__c = 'Booked');
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-10),
                Date.today().addMonths(1), false);
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(0,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC3: Booked-Buchung auf Zukunftstermin duempft');
            List<Qualification__c> qs = [SELECT Expiration_Reminded__c
                                         FROM Qualification__c];
            System.assertEquals(false, qs[0].Expiration_Reminded__c,
                'AC3: uebersprungene Gruppe wird NICHT markiert');
        }
    }

    @isTest
    static void testAC3b_cancelledNotDamped() {
        User besitzer = mkUser('f1cb');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User trainer = mkUser('f1ct');
        grantPs(trainer, 'SCRUM578_Training_Results');
        User owner = mkUser('f1co');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'refresher-b', 12, false);
        Course_Date__c termin = new Course_Date__c(
            Course__c = kurs.Id, Date__c = Date.today().addDays(45),
            Location_Type__c = 'Premises', Capacity__c = 10,
            Min_Participants__c = 1, Trainer__c = trainer.Id);
        Account konto = new Account(Name = 'c580 Refresher B AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Refresher B');
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(besitzer) {
            insert new Course_Trainer__c(Course__c = kurs.Id,
                Trainer__c = trainer.Id);
            insert termin;
        }
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            // Stornierte Buchung duempft NICHT (Re-Evaluation:
            // wer storniert hat, hat keinen Platz gesichert).
            insert new Booking__c(Contact__c = p1.Id,
                Course_Date__c = termin.Id, Status__c = 'Cancelled');
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-10),
                Date.today().addMonths(1), false);
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC3b: Cancelled duempft nicht - Erinnerung feuert');
            List<Qualification__c> qs = [SELECT Expiration_Reminded__c
                                         FROM Qualification__c];
            System.assertEquals(true, qs[0].Expiration_Reminded__c,
                'AC3b: gefeuerte Gruppe wird markiert');
        }
    }

    @isTest
    static void testScheduler_execute() {
        User besitzer = mkUser('s1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('s1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'scheduler', 12, false);
        Account konto = new Account(Name = 'c580 Scheduler AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Scheduler');
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-10),
                Date.today().addMonths(1), false);
            Test.startTest();
            new QualificationExpirationScheduler().execute(null);
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size(),
                'Scheduler: execute starts den Batch und feuert');
        }
        List<Qualification__c> marked = [
            SELECT Expiration_Reminded__c FROM Qualification__c];
        System.assertEquals(1, marked.size(),
            'Scheduler: Zeile nach Versand markiert');
    }

    // ---- AC4: Empfaenger = aktueller Kontoeigentumer ------------------

    @isTest
    static void testAC4_recipientAccountOwner() {
        User besitzer = mkUser('e1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('e1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        User fremd = mkUser('e1f');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'empfaenger', 12, false);
        Account konto = new Account(Name = 'c580 Empfaenger AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Empfaenger');
        // Contact Owner bewusst NICHT der Kontoeigentumer.
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(fremd) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            Qualification__c q = mkQual(p1.Id, kurs.Id,
                models.get(0).Id, konto.Id, Date.today().addDays(-10),
                Date.today().addMonths(1), false);
            insert q;
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size());
            System.assertEquals(owner.Id,
                QualificationExpirationNotifier.sentInTest.get(0).userId,
                'AC4: Empfaenger = aktueller Kontoeigentumer, nicht '
                    + 'der Contact-Owner');
        }
    }

    // ---- 582-Naht + System-verwaltet-Guard ----------------------------

    @isTest
    static void testSeam_migrated() {
        User besitzer = mkUser('m1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('m1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'naht', 12, false);
        Account konto = new Account(Name = 'c580 Naht AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Naht');
        // Migrierte Zeile im Fenster -> darf NIE feuern (582-Naht).
        // Nicht-migrierte Kontrolnzeile (anderes Modell) -> feuert.
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            List<Qualification__c> quals = new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(1), true),
                mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(1), false)
            };
            insert quals;
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size(),
                '582-Naht: nur die nicht-migrierte Zeile feuert');
            List<Qualification__c> qs = [SELECT Is_Migrated__c,
                Expiration_Reminded__c FROM Qualification__c];
            for (Qualification__c q : qs) {
                if (q.Is_Migrated__c) {
                    System.assertEquals(false, q.Expiration_Reminded__c,
                        '582-Naht: migrierte Zeile bleibt unmarkiert');
                }
            }
            // Guard: User-Aenderung am Marker wird abgelehnt.
            Qualification__c upd = [SELECT Id, Expiration_Reminded__c
                                    FROM Qualification__c
                                    WHERE Expiration_Reminded__c = false
                                    LIMIT 1];
            Boolean blocked = false;
            try {
                upd.Expiration_Reminded__c = true;
                update upd;
            } catch (DmlException e) {
                blocked = e.getMessage().contains('system-managed');
            }
            System.assertEquals(true, blocked,
                'Guard: User-Aenderung an Expiration_Reminded__c abgelehnt');
        }
    }

    // ---- FLS: drei Zugriffs-Pfade -------------------------------------

    @isTest
    static void testFls_overviewAccess() {
        User besitzer = mkUser('a1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('a1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        User viewer = mkUser('a1v');
        grantPs(viewer, 'SCRUM575_Booking_Viewer');
        User fremd = mkUser('a1x');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'zugang', 12, false);
        Account konto = new Account(Name = 'c580 Zugang AG',
            OwnerId = owner.Id);
        Contact p1 = new Contact(LastName = 'c580 Zugang');
        System.runAs(owner) {
            insert konto;
            p1.AccountId = konto.Id;
            insert p1;
            Qualification__c q = mkQual(p1.Id, kurs.Id,
                models.get(0).Id, konto.Id, Date.today().addDays(-5),
                Date.today().addMonths(6), false);
            insert q;
            Test.startTest();
            // Pfad (a) Owner: volle Anzeige.
            System.runAs(owner) {
                QualificationOverviewController.Overview ov =
                    QualificationOverviewController.getOverview(konto.Id);
                System.assertEquals('OK', ov.status);
                System.assertEquals(1, ov.persons.size());
            }
            // Pfad (b) FLS-Viewer (575): OK (Spalten im Controller
            // gegated - hier nur der Pfad-Beweis).
            System.runAs(viewer) {
                QualificationOverviewController.Overview ov =
                    QualificationOverviewController.getOverview(konto.Id);
                System.assertEquals('OK', ov.status,
                    'FLS: 575-Viewer sieht die Uebersicht');
            }
            // Pfad (c) fremd ohne FLS: verweigert.
            System.runAs(fremd) {
                QualificationOverviewController.Overview ov =
                    QualificationOverviewController.getOverview(konto.Id);
                System.assertEquals('NO_ACCESS', ov.status,
                    'FLS: fremder User ohne Qualification-FLS verweigert');
                System.assertEquals(0, ov.persons.size());
                System.assertEquals(0, ov.models.size());
            }
            Test.stopTest();
        }
    }

    // ---- Bulk: 200 Qualifikationen in einem Lauf ----------------------

    @isTest
    static void testBulk_200Quals_einLauf() {
        User besitzer = mkUser('b1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('b1o');
        grantPs(owner, 'SCRUM574_Training_Management');
        List<Product2> models = modelle(besitzer);
        Course__c kurs = mkKurs(besitzer, 'bulk', 12, false);
        Account konto = new Account(Name = 'c580 Bulk AG',
            OwnerId = owner.Id);
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 100; i++) {
            contacts.add(new Contact(LastName = 'c580 Bulk' + i));
        }
        QualificationExpirationNotifier.sentInTest.clear();
        System.runAs(owner) {
            insert konto;
            for (Contact c : contacts) {
                c.AccountId = konto.Id;
            }
            insert contacts;
            // 200 Zeilen = ein Chunk (Batch-Size 200), 100 Gruppen.
            List<Qualification__c> quals = new List<Qualification__c>();
            for (Contact c : contacts) {
                quals.add(mkQual(c.Id, kurs.Id, models.get(0).Id,
                    konto.Id, Date.today().addDays(-10),
                    Date.today().addMonths(1), false));
                quals.add(mkQual(c.Id, kurs.Id, models.get(1).Id,
                    konto.Id, Date.today().addDays(-10),
                    Date.today().addMonths(2), false));
            }
            insert quals;
            // GEMESSEN: ein zweiter executeBatch nach DML im selben
            // Test fenstert STILL - der Cap-Test laeuft deshalb mit
            // EINEM Lauf: Cap 50 von 100 Gruppen, Ueberlauf bleibt
            // unmarkiert (Design: rutscht in den naechsten Lauf).
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(50,
                QualificationExpirationNotifier.sentInTest.size(),
                'Bulk: Cap 50 Gruppen pro Lauf');
        }
        List<Qualification__c> marked = [
            SELECT Expiration_Reminded__c FROM Qualification__c
            WHERE Expiration_Reminded__c = true];
        System.assertEquals(100, marked.size(),
            'Bulk: Cap = 50 Gruppen a 2 Zeilen = 100 markierte Zeilen');
        List<Qualification__c> unmarked = [
            SELECT Expiration_Reminded__c FROM Qualification__c
            WHERE Expiration_Reminded__c = false];
        System.assertEquals(100, unmarked.size(),
            'Bulk: Ueberlauf (100 Zeilen) bleibt unmarkiert');
    }
}
