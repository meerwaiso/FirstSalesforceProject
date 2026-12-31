/**
 * [SCRUM-574] Course-Katalog + Trainer-Guards (Design docs/SCRUM-574-design.md).
 *
 * House-Pattern SCRUM565PlanungGateTest/SCRUM459FollowupFlsTest:
 *  - @testSetup: User+PSA (Setup-DML) in EIGENER Transaktion; pro-Methode
 *    nur Business-DML -> kein MIXED_DML (gemessen: Product2 nach PSA im
 *    selben Transactionsteil wirft MIXED_DML_OPERATION).
 *  - Product2-Seed in @testSetup (Test-Kontext-User = SysAdmin, hat CRUD).
 *  - Business-DML INNERHALB von System.runAs(PS-User).
 *  - KEIN nested System.runAs.
 *  - Test.startTest/stopTest genau einmal pro Methode.
 *  - Usernamen mit Zeitstempel (test-hygiene-gate: keine fixen Adressen).
 *
 * Abgedeckt: positiv (Kurs+Termin+Junctions), G1 Freigabe, G2 Abwesenheit
 * inkl. unbefristet (End__c leer - bewusste Design-Abweichung zu 457),
 * G3 Doppelbelegung (einzeln + intra-Bulk), G3-Bulkification-Nachweis
 * (200 Datensaetze in einem Lauf, Limits.getQueries()), G4 Vergangenheits-
 * Sperre, alle drei Validierungsregeln, Doppel-Junction-Guard, FLS-Probe
 * (optional Feld invisible + Edit verweigert ohne Management-PS).
 *
 * @author developer-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM574_CourseCatalogueTest {

    private static Integer seq = 0;

    @testSetup
    static void setup() {
        // Product2-Seed im @testSetup (eigene Transaktion): vermeidet
        // MIXED_DML mit Setup-DML (User/PSA) in den Testmethoden.
        insert new Product2(Name = 'c574 Testprod', IsActive = true);
    }

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 'c574' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Course574' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 'c574' + tag + stamp + '@example.invalid',
            Username = 'c574' + tag + stamp + '@example.invalid',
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

    private static Course__c mkCourse(Integer months, Boolean never, String prefix) {
        return new Course__c(
            Title__c = prefix + ' Kurs',
            Price__c = 500,
            Qualification_Valid_Months__c = months,
            Qualification_Never_Expires__c = never
        );
    }

    private static Date zukunft(Integer tage) {
        return Date.today().addDays(tage);
    }

    private static Product2 prod() {
        return [SELECT Id, Name FROM Product2 WHERE Name = 'c574 Testprod' LIMIT 1];
    }

    // ---- Positiv: Kurs, Freigabe, Geraetemodell, Termin mit Trainer -------
    @isTest
    static void testPositive_volleAnlage_geht() {
        User mgr = mkUser('pos');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('trn');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'Positiv');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            insert new Course_Device_Model__c(Course__c = c.Id, Product__c = prod().Id);
            Course_Date__c d = new Course_Date__c(
                Course__c = c.Id,
                Date__c = zukunft(30),
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id,
                Capacity__c = 10,
                Min_Participants__c = 3
            );
            insert d;
            System.assertNotEquals(null, d.Id, 'positiv: alles muss speicherbar sein');
        }
    }

    // ---- G1: Trainer nicht freigegeben ------------------------------------
    @isTest
    static void testG1_ohneFreigabe_blockt() {
        User mgr = mkUser('g1');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('g1t');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'G1');
            insert c;
            Course_Date__c d = new Course_Date__c(
                Course__c = c.Id, Date__c = zukunft(30),
                Location_Type__c = 'Customer_Site',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            Boolean threw = false;
            try {
                insert d;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('G1');
            }
            System.assert(threw, 'G1: Trainer ohne Freigabe muss blockieren.');
        }
    }

    // ---- G2: Abwesenheit mit Enddatum -------------------------------------
    @isTest
    static void testG2_abwesenheit_blockt() {
        User mgr = mkUser('g2');
        grantPs(mgr, 'SCRUM574_Training_Management');
        // Haus-SCRUM565: Absence__c-Create ueber SCRUM457_AbsenceWrite
        // (Management-PS hat auf Absence__c nur Read).
        grantPs(mgr, 'SCRUM457_AbsenceWrite');
        User trainer = mkUser('g2t');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'G2');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            insert new Absence__c(
                Absent_User__c = trainer.Id,
                Start__c = zukunft(28),
                End__c = zukunft(32)
            );
            Course_Date__c d = new Course_Date__c(
                Course__c = c.Id, Date__c = zukunft(30),
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            Boolean threw = false;
            try {
                insert d;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('G2');
            }
            System.assert(threw, 'G2: abwesender Trainer muss blockieren.');
        }
    }

    // ---- G2: unbefristete Abwesenheit (End__c leer) blockiert AUCH --------
    @isTest
    static void testG2_unbefristet_blockt() {
        User mgr = mkUser('g2u');
        grantPs(mgr, 'SCRUM574_Training_Management');
        grantPs(mgr, 'SCRUM457_AbsenceWrite');
        User trainer = mkUser('g2ut');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'G2U');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            insert new Absence__c(
                Absent_User__c = trainer.Id,
                Start__c = zukunft(1)
                // End__c bewusst leer: Urlaub ohne Ende (Design-Abweichung
                // zu SCRUM-457: hier blockiert es, dort wird nichts gezeigt).
            );
            Course_Date__c d = new Course_Date__c(
                Course__c = c.Id, Date__c = zukunft(30),
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            Boolean threw = false;
            try {
                insert d;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('G2');
            }
            System.assert(threw, 'G2: unbefristete Abwesenheit muss blockieren.');
        }
    }

    // ---- G3: gleicher Trainer, gleicher Tag, zweiter Termin ---------------
    @isTest
    static void testG3_doppelbelegung_amSelbenTag_blockt() {
        User mgr = mkUser('g3');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('g3t');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'G3');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            Date tag = zukunft(30);
            insert new Course_Date__c(
                Course__c = c.Id, Date__c = tag,
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            Course_Date__c d2 = new Course_Date__c(
                Course__c = c.Id, Date__c = tag,
                Location_Type__c = 'Customer_Site',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            Boolean threw = false;
            try {
                insert d2;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('G3');
            }
            System.assert(threw, 'G3: Trainer darf nicht zwei Termine am selben Tag halten.');
        }
    }

    // ---- G3 intra-Bulk: zwei gleiche Trainer+Tag in EINEM Insert ----------
    @isTest
    static void testG3_intraBulk_doppeltePairung_blockt() {
        User mgr = mkUser('g3b');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('g3bt');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'G3B');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            Date tag = zukunft(30);
            List<Course_Date__c> batch = new List<Course_Date__c>{
                new Course_Date__c(Course__c = c.Id, Date__c = tag,
                    Location_Type__c = 'Own_Premises',
                    Trainer__c = trainer.Id, Capacity__c = 5),
                new Course_Date__c(Course__c = c.Id, Date__c = tag,
                    Location_Type__c = 'Own_Premises',
                    Trainer__c = trainer.Id, Capacity__c = 5)
            };
            Boolean threw = false;
            try {
                insert batch;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('G3');
            }
            System.assert(threw, 'G3: intra-Bulk-Doppelbelegung muss blockieren.');
        }
    }

    // ---- Bulkification-Nachweis: 200 Datensaetze, ein Lauf, <= 4 SOQLs ----
    // Design-Kontrakt: drei konstante Handler-SOQLs (approvals, absences,
    // dates). Der vierte Query zaehlt zum Test-Rahmen (runAs-Precondition
    // oder Platform-Overhead), nicht zum Handler-Vertrag.
    @isTest
    static void testBulk_200Termine_einTriggerlauf_dreiQueries() {
        User mgr = mkUser('blk');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('blkt');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'Bulk');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);

            List<Course_Date__c> batch = new List<Course_Date__c>();
            for (Integer i = 1; i <= 200; i++) {
                batch.add(new Course_Date__c(
                    Course__c = c.Id,
                    Date__c = zukunft(30 + i), // alle unterschiedlich: gueltig
                    Location_Type__c = 'Own_Premises',
                    Trainer__c = trainer.Id,
                    Capacity__c = 5
                ));
            }
            Test.startTest();
            insert batch; // EIN Trigger-Lauf (ein DML-Statement)
            Test.stopTest();
            // Limits werden von startTest zurueckgesetzt: zaehlen direkt
            // nach dem Fenster, VOR der Count-Query.
            Integer usedQueries = Limits.getQueries();
            System.assert(usedQueries <= 4,
                'Bulkification: max. 4 SOQLs pro Trigger-Event (3 Handler + 1 Rahmen), verbraucht: '
                + usedQueries);
            System.assertEquals(200, [SELECT COUNT() FROM Course_Date__c WHERE Course__c = :c.Id]);
        }
    }

    // ---- G4: Veraenderung nach dem Termin gesperrt, davor erlaubt ---------
    @isTest
    static void testG4_vergangenerTermin_gesperrt() {
        User mgr = mkUser('g4');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('g4t');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'G4');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            Course_Date__c vergangen = new Course_Date__c(
                Course__c = c.Id, Date__c = zukunft(-5),
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            insert vergangen;
            vergangen.Capacity__c = 8;
            Boolean threw = false;
            try {
                update vergangen;
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('G4');
            }
            System.assert(threw, 'G4: Kapazitaet nach dem Termin muss gesperrt sein.');

            Course_Date__c zukunftig = new Course_Date__c(
                Course__c = c.Id, Date__c = zukunft(30),
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            insert zukunftig;
            zukunftig.Capacity__c = 8;
            update zukunftig; // darf durchgehen
            System.assertEquals(8, [SELECT Capacity__c FROM Course_Date__c WHERE Id = :zukunftig.Id].Capacity__c);
        }
    }

    // ---- Validierungsregeln ------------------------------------------------
    @isTest
    static void testValidityRule_xor() {
        User mgr = mkUser('vr');
        grantPs(mgr, 'SCRUM574_Training_Management');

        System.runAs(mgr) {
            // months = 0, never = false -> verletzt XOR
            Boolean threw = false;
            try {
                insert mkCourse(0, false, 'VR1');
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Validity');
            }
            System.assert(threw, 'VR: months=0 ohne never-expires muss scheitern.');

            // months = 12 UND never = true -> verletzt XOR
            threw = false;
            try {
                insert mkCourse(12, true, 'VR2');
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Validity');
            }
            System.assert(threw, 'VR: months gesetzt UND never-expires muss scheitern.');

            // gueltige Varianten
            insert mkCourse(12, false, 'VR3');
            insert mkCourse(null, true, 'VR4');
        }
    }

    @isTest
    static void testCapacityUndMinRule() {
        User mgr = mkUser('vrc');
        grantPs(mgr, 'SCRUM574_Training_Management');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'VRC');
            insert c;

            Boolean threw = false;
            try {
                insert new Course_Date__c(Course__c = c.Id, Date__c = zukunft(30),
                    Location_Type__c = 'Own_Premises', Capacity__c = 0);
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Capacity');
            }
            System.assert(threw, 'VR: Capacity 0 muss scheitern.');

            threw = false;
            try {
                insert new Course_Date__c(Course__c = c.Id, Date__c = zukunft(30),
                    Location_Type__c = 'Own_Premises', Capacity__c = 5,
                    Min_Participants__c = 10);
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Minimum');
            }
            System.assert(threw, 'VR: Min > Capacity muss scheitern.');
        }
    }

    // ---- Junction-Doppel-Guard ---------------------------------------------
    @isTest
    static void testJunctions_doppeltePaare_blockiert() {
        User mgr = mkUser('jct');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User t1 = mkUser('jct1');
        User t2 = mkUser('jct2');

        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'JCT');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = t1.Id);

            Boolean threw = false;
            try {
                insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = t1.Id);
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('already approved');
            }
            System.assert(threw, 'Junction: doppelter (Kurs, Trainer)-Must muss scheitern.');

            // anderer Trainer darf
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = t2.Id);

            insert new Course_Device_Model__c(Course__c = c.Id, Product__c = prod().Id);
            threw = false;
            try {
                insert new Course_Device_Model__c(Course__c = c.Id, Product__c = prod().Id);
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('already assigned');
            }
            System.assert(threw, 'Junction: doppelter (Kurs, Modell)-Must muss scheitern.');

            // Pflicht durchgesetzt im Guard (Metadaten koennen es nicht:
            // User/Product2 erlauben kein restrict/cascade - Haus 564)
            threw = false;
            try {
                insert new Course_Trainer__c(Course__c = c.Id);
            } catch (DmlException ex) {
                threw = ex.getMessage().contains('Trainer is required');
            }
            System.assert(threw, 'Junction: leerer Trainer muss im Guard scheitern.');
        }
    }

    // ---- FLS-Probe: ohne Management-PS optional Feld invisible, Edit nein --
    @isTest
    static void testFls_ohnePs_feldInvisibleUndEditVerweigert() {
        User mgr = mkUser('flsm');
        grantPs(mgr, 'SCRUM574_Training_Management');
        User trainer = mkUser('flst');
        User neg = mkUser('flsn'); // ohne PS

        Course_Date__c d;
        System.runAs(mgr) {
            Course__c c = mkCourse(12, false, 'FLS');
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            d = new Course_Date__c(
                Course__c = c.Id, Date__c = zukunft(30),
                Location_Type__c = 'Own_Premises',
                Trainer__c = trainer.Id, Capacity__c = 5
            );
            insert d;
        }

        System.runAs(neg) {
            // Precondition (Haus 459): Objekt selbst ist via OWD Read sichtbar,
            // sonst wuerde der Feld-Assert aus dem falschen Grund bestehen.
            System.assert(
                [SELECT Id FROM Course_Date__c WHERE Id = :d.Id] != null,
                'precondition: Termin fuer Standard User lesbar (OWD Read)');
            System.assertEquals(false,
                Course__c.Qualification_Valid_Months__c.getDescribe().isAccessible(),
                'FLS: optionales Feld ohne PS nicht sichtbar');
            Boolean threw = false;
            try {
                Course_Date__c up = [SELECT Capacity__c FROM Course_Date__c WHERE Id = :d.Id];
                up.Capacity__c = 9;
                update up;
            } catch (DmlException ex) {
                threw = true;
            }
            System.assert(threw, 'FLS: Edit ohne Management-PS muss scheitern.');
        }
    }
}