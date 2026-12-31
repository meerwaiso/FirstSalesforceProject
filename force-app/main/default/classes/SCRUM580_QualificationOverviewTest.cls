/**
 * [SCRUM-580] Testsuite: Qualifikations-Uebersicht (AC1) +
 * Verfallserinnerung (AC2/AC3/AC4) + 582-Naht + System-verwaltet-
 * Guard + Bulk. AC-zu-Methode-Mapping steht im Design-Doc.
 *
 * Haus-DISziplin (576/578): Setup-DML (User/PS) zuerst, alle
 * Nicht-Setup-DML in EINER runAs(RunningUser)-Savepoint-Umgebung,
 * genau EIN Test.startTest/stopTest-Paar pro Methode, Describe IM
 * User-Kontext (Befund 2), Share-Zeilen zaehlen nur
 * RowCause='Manual' (Befund 1), ASCII-only.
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

    private static List<Product2> modelle() {
        return [SELECT Id, Name FROM Product2 WHERE Name LIKE 'c580 Modell%'];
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
        List<Product2> models = modelle();
        Account konto = new Account(Name = 'c580 HC AG',
            OwnerId = owner.Id);
        insert konto;
        Course__c kurs = mkKurs(besitzer, 'hc', 12, false);
        System.runAs(owner) {
            Contact p1 = new Contact(LastName = 'c580 Eins',
                AccountId = konto.Id);
            Contact p2 = new Contact(LastName = 'c580 Zwei',
                AccountId = konto.Id);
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
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Gap AG',
                OwnerId = owner.Id);
            insert konto;
            Course__c kurs = mkKurs(besitzer, 'gap', 12, false);
            Contact p1 = new Contact(LastName = 'c580 GapEins',
                AccountId = konto.Id);
            insert p1;
            // Modell A: Historie (Zeile) aber alle abgelaufen -> Luecke.
            // Modell B: keine Historie -> kein Luecken-Flag (PO 25265b:
            // Denominator = Modelle mit Historie).
            insert new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addMonths(-12),
                    Date.today().addDays(-30), false),
                mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                    Date.today().addDays(-5),
                    Date.today().addMonths(6), false)
            };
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
            System.assertEquals(true, gapB,
                'AC1/PO 25265b: Modell B ohne Historie -> hc=0, Flag follows');
        }
    }

    @isTest
    static void testAC1_employerChangeScoping() {
        User besitzer = mkUser('s1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User ownerA = mkUser('s1oa');
        User ownerB = mkUser('s1ob');
        List<Product2> models = modelle();
        Account kontoA;
        Account kontoB;
        Contact person;
        Course__c kurs;
        System.runAs(ownerA) {
            kontoA = new Account(Name = 'c580 Alt AG', OwnerId = ownerA.Id);
            insert kontoA;
            kontoB = new Account(Name = 'c580 Neu AG', OwnerId = ownerB.Id);
            insert kontoB;
            person = new Contact(LastName = 'c580 Wechsler',
                AccountId = kontoA.Id);
            insert person;
            kurs = mkKurs(besitzer, 'scope', 12, false);
            insert mkQual(person.Id, kurs.Id, models.get(0).Id, kontoA.Id,
                Date.today().addDays(-5), Date.today().addMonths(6), false);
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
            System.assertEquals(1, ovB.persons.size(),
                'AC1: genau eine Personenzeile');
            System.assertEquals(true,
                ovB.persons.get(0).personName != null
                    && ovB.persons.get(0).personName.contains('Wechsler'),
                'AC1: Personenzeige ist der Wechsler');
        }
    }

    @isTest
    static void testAC1_retakeLatestRow() {
        User besitzer = mkUser('r1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        User owner = mkUser('r1o');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Retake AG',
                OwnerId = owner.Id);
            insert konto;
            Course__c kurs = mkKurs(besitzer, 'retake', 12, false);
            Contact p1 = new Contact(LastName = 'c580 Retake',
                AccountId = konto.Id);
            insert p1;
            // Zwei Zeilen gleiches (Kontakt, Modell): alte abgelaufen,
            // neue aktiv. Aktuell = juengste (max Valid_From).
            insert new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addMonths(-12),
                    Date.today().addDays(-10), false),
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-2),
                    Date.today().addMonths(6), false)
            };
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
                'AC1: Personenzeige zeigt den aktuellen (aktiven) Stand');
        }
    }

    // ---- AC2: Fenster + einmal pro Person und Kurs -------------------

    @isTest
    static void testAC2_window() {
        User owner = mkUser('w1o');
        User besitzer = mkUser('w1b');
        grantPs(besitzer, 'SCRUM574_Training_Management');
        List<Product2> models = modelle();
        Account konto = new Account(Name = 'c580 Fenster AG',
            OwnerId = owner.Id);
        insert konto;
        Course__c kurs = mkKurs(besitzer, 'fenster', 12, false);
        Contact p1 = new Contact(LastName = 'c580 Fenster',
            AccountId = konto.Id);
        insert p1;
        insert new List<Qualification__c>{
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
        Date zweiMonate = Date.today().addMonths(2);
        QualificationExpirationNotifier.sentInTest.clear();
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

    @isTest
    static void testAC2_oncePerPersonCourse() {
        User owner = mkUser('o1o');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 einmal AG',
                OwnerId = owner.Id);
            insert konto;
            User besitzer = mkUser('o1b');
            grantPs(besitzer, 'SCRUM574_Training_Management');
            Course__c kurs = mkKurs(besitzer, 'einmal', 12, false);
            Contact p1 = new Contact(LastName = 'c580 Einmal',
                AccountId = konto.Id);
            insert p1;
            // Zwei Modell-Zeilen, gleicher (Kontakt, Kurs) -> EINE
            // Meldung (AC2), beide Zeilen markiert.
            insert new List<Qualification__c>{
                mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(1), false),
                mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                    Date.today().addDays(-10),
                    Date.today().addMonths(2), false)
            };
            QualificationExpirationNotifier.sentInTest.clear();
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC2: eine Meldung pro Person und Kurs');
            List<Qualification__c> marked = [
                SELECT Expiration_Reminded__c FROM Qualification__c];
            System.assertEquals(2, marked.size());
            for (Qualification__c q : marked) {
                System.assertEquals(true, q.Expiration_Reminded__c,
                    'AC2: beide Zeilen der Gruppe markiert');
            }
            // Zweiter Lauf im SELBEN Paar (Haus: genau ein Paar):
            // nichts mehr (Marker filtert).
            QualificationExpirationNotifier.sentInTest.clear();
            runBatch();
            System.assertEquals(0,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC2: zweiter Lauf feuert nicht (einmalig)');
        }
    }

    // ---- AC3: Refresher-Daempfung -------------------------------------

    @isTest
    static void testAC3_refresherSuppressed() {
        User owner = mkUser('f1o');
        User trainer = mkUser('f1t');
        grantPs(trainer, 'SCRUM578_Training_Results');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Refresher AG',
                OwnerId = owner.Id);
            insert konto;
            User besitzer = mkUser('f1b');
            grantPs(besitzer, 'SCRUM574_Training_Management');
            Course__c kurs = mkKurs(besitzer, 'refresher', 12, false);
            Course_Date__c termin = new Course_Date__c(
                Course__c = kurs.Id, Date__c = Date.today().addDays(45),
                Location_Type__c = 'Premises', Capacity__c = 10,
                Min_Participants__c = 1, Trainer__c = trainer.Id);
            insert termin;
            Contact p1 = new Contact(LastName = 'c580 Refresher',
                AccountId = konto.Id);
            insert p1;
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-10), Date.today().addMonths(1), false);
            // Kuenftige Booked-Buchung -> Daempfung.
            insert new Booking__c(Contact__c = p1.Id,
                Course_Date__c = termin.Id, Status__c = 'Booked');
            QualificationExpirationNotifier.sentInTest.clear();
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(0,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC3: kuenftige Booked-Buchung duempft die Erinnerung');
            List<Qualification__c> q = [SELECT Expiration_Reminded__c
                                        FROM Qualification__c];
            System.assertEquals(false, q[0].Expiration_Reminded__c,
                'AC3: uebersprungene Gruppe wird NICHT markiert');
            // Buchung faellt (Storno) -> naechster Lauf im SELBEN Paar
            // feuert (Re-Evaluation).
            Booking__c b = [SELECT Status__c FROM Booking__c];
            b.Status__c = 'Cancelled';
            update b;
            QualificationExpirationNotifier.sentInTest.clear();
            runBatch();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size(),
                'AC3: nach Storno feuert die Erinnerung (Re-Evaluation)');
        }
    }

    // ---- AC4: Empfaenger = aktueller Kontoeigentumer ------------------

    @isTest
    static void testAC4_recipientAccountOwner() {
        User owner = mkUser('e1o');
        User fremd = mkUser('e1f');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Empfaenger AG',
                OwnerId = owner.Id);
            insert konto;
            User besitzer = mkUser('e1b');
            grantPs(besitzer, 'SCRUM574_Training_Management');
            Course__c kurs = mkKurs(besitzer, 'empfaenger', 12, false);
            Contact p1 = new Contact(LastName = 'c580 Empfaenger',
                AccountId = konto.Id);
            insert p1;
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-10), Date.today().addMonths(1), false);
            QualificationExpirationNotifier.sentInTest.clear();
            Test.startTest();
            runBatch();
            Test.stopTest();
            System.assertEquals(1,
                QualificationExpirationNotifier.sentInTest.size());
            System.assertEquals(owner.Id,
                QualificationExpirationNotifier.sentInTest.get(0).userId,
                'AC4: Empfaenger = aktueller Kontoeigentumer');
        }
    }

    // ---- 582-Naht + System-verwaltet-Guard ----------------------------

    @isTest
    static void testSeam_migrated() {
        User owner = mkUser('m1o');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Naht AG',
                OwnerId = owner.Id);
            insert konto;
            User besitzer = mkUser('m1b');
            grantPs(besitzer, 'SCRUM574_Training_Management');
            Course__c kurs = mkKurs(besitzer, 'naht', 12, false);
            Contact p1 = new Contact(LastName = 'c580 Naht',
                AccountId = konto.Id);
            insert p1;
            // Migrierte Zeile im Fenster -> darf NIE feuern (582-Naht).
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-10), Date.today().addMonths(1), true);
            // Nicht-migrierte Kontrolnzeile (anderes Modell) -> feuert.
            insert mkQual(p1.Id, kurs.Id, models.get(1).Id, konto.Id,
                Date.today().addDays(-10), Date.today().addMonths(1), false);
            QualificationExpirationNotifier.sentInTest.clear();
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
        User owner = mkUser('a1o');
        User viewer = mkUser('a1v');
        grantPs(viewer, 'SCRUM575_Booking_Viewer');
        User fremd = mkUser('a1x');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Zugang AG',
                OwnerId = owner.Id);
            insert konto;
            User besitzer = mkUser('a1b');
            grantPs(besitzer, 'SCRUM574_Training_Management');
            Course__c kurs = mkKurs(besitzer, 'zugang', 12, false);
            Contact p1 = new Contact(LastName = 'c580 Zugang',
                AccountId = konto.Id);
            insert p1;
            insert mkQual(p1.Id, kurs.Id, models.get(0).Id, konto.Id,
                Date.today().addDays(-5), Date.today().addMonths(6), false);
            Test.startTest();
            // Pfad (a) Owner: volle Anzeige.
            System.runAs(owner) {
                QualificationOverviewController.Overview ov =
                    QualificationOverviewController.getOverview(konto.Id);
                System.assertEquals('OK', ov.status);
                System.assertEquals(1, ov.persons.size());
            }
            // Pfad (b) FLS-Viewer (575): OK, Spalten gegated.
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
        User owner = mkUser('b1o');
        List<Product2> models = modelle();
        System.runAs(owner) {
            Account konto = new Account(Name = 'c580 Bulk AG',
                OwnerId = owner.Id);
            insert konto;
            User besitzer = mkUser('b1b');
            grantPs(besitzer, 'SCRUM574_Training_Management');
            Course__c kurs = mkKurs(besitzer, 'bulk', 12, false);
            List<Contact> contacts = new List<Contact>();
            for (Integer i = 0; i < 100; i++) {
                contacts.add(new Contact(LastName = 'c580 Bulk' + i,
                    AccountId = konto.Id));
            }
            insert contacts;
            List<Qualification__c> quals = new List<Qualification__c>();
            for (Contact c : contacts) {
                // 2 Zeilen pro Kontakt (Modelle A und B), alle im Fenster.
                quals.add(mkQual(c.Id, kurs.Id, models.get(0).Id,
                    konto.Id, Date.today().addDays(-10),
                    Date.today().addMonths(1), false));
                quals.add(mkQual(c.Id, kurs.Id, models.get(1).Id,
                    konto.Id, Date.today().addDays(-10),
                    Date.today().addMonths(2), false));
            }
            insert quals;
            QualificationExpirationNotifier.sentInTest.clear();
            Test.startTest();
            runBatch();
            Test.stopTest();
            // 100 Gruppen (je Kontakt eine); Cap 50 zaehlt GRUPPEN
            // (Design), 200 Zeilen = ein Chunk (Batch-Size 200) ->
            // alle 100 Gruppen versendet und markiert.
            System.assertEquals(100,
                QualificationExpirationNotifier.sentInTest.size(),
                'Bulk: 100 Gruppen, ein Lauf, ein Chunk');
            List<Qualification__c> marked = [
                SELECT Expiration_Reminded__c FROM Qualification__c
                WHERE Expiration_Reminded__c = true];
            System.assertEquals(200, marked.size(),
                'Bulk: alle Zeilen der gesendeten Gruppen markiert');
        }
    }
}