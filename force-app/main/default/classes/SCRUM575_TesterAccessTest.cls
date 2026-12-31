/**
 * [SCRUM-575] Tester-Ergaenzung zur Developer-Suite (SCRUM575_BookingWaitlistTest).
 *
 * Prueffrahmen Architect (Jira 25219) — zwei Luecken aus der Analyse:
 *  1. Contact__c FIELD-FLS (das PII-Gate aus PO 25196): die Developer-Suite
 *     prueft nur Object-Permission (describe). Hier die Feldebene: ohne PS
 *     unsichtbar, Viewer liest den Namen (PO: Trainer/Kontoteam sehen wer
 *     gebucht ist), Staff lesen+schreiben.
 *  2. Ruling-1-Guard unter FREMDEM PS-Satz (Architects optionaler Probe-Fall):
 *     nur-574-Management-Nutzer senkt die Kapazitaet unter die Booked-Zahl —
 *     erwartet wird die saubere Guard-Meldung 'SCRUM-575: Capacity', nicht
 *     ein Access-Fehler. EHRliche Grenze: im Test-Kontext enforcet runAs()
 *     keine Object-Permissions fuer SOQL (Developer-Messung Diag
 *     707WU00001e0frg) — die Live-Dimension "insufficient-access statt
 *     Block-Meldung" ist hier nicht beweisbar; gemessen wird der Guard-Pfad.
 *
 * Struktur: Setup-DML (User/PSA) zuerst, ALLE Business-DML in runAs-Blocks
 * (Haus-Muster 574/575; MIXED_DML-Regeln gemessen in docs/SCRUM-575-notizen.md).
 *
 * @author tester-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM575_TesterAccessTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 't575' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Booking575T' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 't575' + tag + stamp + '@example.invalid',
            Username = 't575' + tag + stamp + '@example.invalid',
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

    @testSetup
    static void setupFixtures() {
        // Kontakt-Fixtures in EIGENER Transaktion (@testSetup, Haus-Muster
        // 575-Fallback-Test): Non-Setup-DML in der Testmethode wuerde mit
        // dem folgenden Setup-DML (User/PSA) als MIXED_DML fliegen —
        // gemessen an dieser Klasse (Run 15:2x, grantPs-Zeile 50).
        Account acc = new Account(Name = 'Tester Ruling1 Account');
        insert acc;
        insert new List<Contact>{
            new Contact(LastName = 'Ruling1A', AccountId = acc.Id),
            new Contact(LastName = 'Ruling1B', AccountId = acc.Id)
        };
    }

    // ---- 1. PII-Gate auf Feldebene (Contact__c) --------------------------
    @isTest
    static void testContactPiiGate_feldFls_staffViewerOhnePs() {
        User neg = mkUser('neg');          // ohne 575-PS
        User viewer = mkUser('view');      // nur Viewer
        User staff = mkUser('staff');      // nur Staff
        grantPs(viewer, 'SCRUM575_Booking_Viewer');
        grantPs(staff, 'SCRUM575_Booking_Staff');

        System.runAs(neg) {
            System.assertEquals(false, Booking__c.Contact__c.getDescribe().isAccessible(),
                'PII-Gate: Kontaktname ohne PS unsichtbar (Feld-FLS)');
            System.assertEquals(false, Booking__c.sObjectType.getDescribe().isAccessible(),
                'Precondition: Objekt selbst ohne PS unsichtbar');
        }
        System.runAs(viewer) {
            System.assertEquals(true, Booking__c.sObjectType.getDescribe().isAccessible(),
                'Viewer: Objekt lesbar');
            System.assertEquals(true, Booking__c.Contact__c.getDescribe().isAccessible(),
                'Viewer: Kontaktname sichtbar (PO: Trainer/Kontoteam sehen wer gebucht ist)');
            System.assertEquals(false, Booking__c.sObjectType.getDescribe().isCreateable(),
                'Viewer: darf nicht buchen');
        }
        System.runAs(staff) {
            System.assertEquals(true, Booking__c.sObjectType.getDescribe().isCreateable(),
                'Staff: darf buchen');
            System.assertEquals(true, Booking__c.sObjectType.getDescribe().isUpdateable(),
                'Staff: darf stornieren (Status-Update)');
            System.assertEquals(true, Booking__c.Contact__c.getDescribe().isAccessible(),
                'Staff: Kontaktname sichtbar');
            System.assertEquals(true, Booking__c.Contact__c.getDescribe().isUpdateable(),
                'Staff: Kontakt editierbar');
        }
    }

    // ---- 2. Ruling-1-Guard unter fremdem PS-Satz --------------------------
    @isTest
    static void testKapazitaetSenkung_blockiertFuerNur574Manager() {
        // Setup-DML zuerst (Haus-Muster 574/575: Setup ausserhalb runAs,
        // Business-DML in runAs). Kontakt-Fixtures come from @testSetup
        // (eigene Transaktion) — ein Account-Insert ausserhalb wuerde mit
        // dem folgenden Setup-DML als MIXED_DML_operation fliegen
        // (gemessen: Run testKapazitaetSenkung, grantPs-Zeile 50).
        User fix = mkUser('fix');   // 574 Management + 575 Staff: darf Fixtures anlegen
        User mgr = mkUser('mgr');   // NUR 574 Management: Probe-User
        grantPs(fix, 'SCRUM574_Training_Management');
        grantPs(fix, 'SCRUM575_Booking_Staff');
        grantPs(mgr, 'SCRUM574_Training_Management');

        List<Contact> kontakten = [SELECT Id FROM Contact WHERE LastName IN ('Ruling1A', 'Ruling1B') ORDER BY LastName];
        System.assertEquals(2, kontakten.size(), '@testSetup-Kontakt-Fixtures erwartet');

        // GEMESSENE KONSEQUENZ: Course_Date__c ist ControlledByParent — ein
        // fremder Nutzer ohne Schreibzugriff auf das Parent-Course-Record
        // bekommt INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY (Run 15:3x,
        // Fehler id a1BWU00001GdL65...). Haus-574-Pattern: DER PROBE-USER
        // legt seine eigenen Records an (wie im Developer-Test
        // testKapazitaetSenkung_unterBooked_blockiert).
        Id dateId;
        System.runAs(mgr) {
            Course__c c = new Course__c(Title__c = 'Tester Ruling1 Kurs', Price__c = 100,
                                        Qualification_Valid_Months__c = 3);
            insert c;
            Course_Date__c d = new Course_Date__c(Course__c = c.Id,
                                                  Date__c = Date.today().addDays(20),
                                                  Location_Type__c = 'Own_Premises',
                                                  Capacity__c = 2);
            insert d; // ohne Trainer: G1-G3 greifen nur bei gesetztem Trainer
            dateId = d.Id;
        }
        // Buchungen füllt der Staff-User (Booking__c OWD ReadWrite + 575 Staff;
        // Developer-Pattern: fremder Bucher auf fremdem Termin funktioniert).
        System.runAs(fix) {
            insert new Booking__c(Course_Date__c = dateId, Contact__c = kontakten[0].Id);
            insert new Booking__c(Course_Date__c = dateId, Contact__c = kontakten[1].Id);
        }

        // Probe: nur-574-Manager senkt Kapazitaet 2 auf 1 unter 2 Booked.
        System.runAs(mgr) {
            Course_Date__c d = [SELECT Id, Capacity__c FROM Course_Date__c WHERE Id = :dateId];
            d.Capacity__c = 1;
            Boolean threw = false;
            String msg = '';
            try {
                update d;
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assert(threw, 'Ruling 1: Senkung unter Booked-Zahl muss blockiert sein');
            System.assert(msg.contains('SCRUM-575: Capacity'),
                'Ruling 1: erwartete Guard-Meldung, bekommen: ' + msg);
        }
    }
}